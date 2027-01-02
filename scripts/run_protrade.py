#!/usr/bin/env python3
"""
ProTrade 6-in-1 Self-Evolving Quant System Runner
v4.17.1: vendor_assets.py kept both latin and latin-ext text fonts; stable icon font files
v4.17.0: parts of a run that fail are recorded (heartbeat/meta "warnings"), alerted and shown; fonts and icons served by the site
v4.16.0: dashboard code split from index.html into js/; paper portfolio no longer stops when held positions sit above both caps
v4.15.0: dashboard CSS built once, browser test of every tab in CI, installable on phones (no pipeline change)
v4.14.0: valuation uses one 9% discount rate (backtest: the bond-yield-linked rate made verdicts follow rates)
v4.13.0: scripts/value_backtest.py tests the value method on SEC filings 2010-2025 (dashboard only, run by hand)
v4.12.1: valuation.json carries a per-stock breakdown for the Thai step-by-step card on the Value tab
v4.12.0: Value-investor valuation re-priced with each day's close (DCF on owner earnings, reverse DCF, EPV, Graham)
         from the weekly fundamentals in data/fundamentals.json; not shown to the AI
v4.11.0: The AI sees the desk view: the open paper book (net, beta-adjusted net, VaR, independent bets), which
         names move together, and how much of its return came from market direction vs stock selection
v4.10.0: Paper portfolio follows every call (3 daily tranches, pro-rata caps instead of alphabetical order),
         5 bps trading cost per side and a risk table (Sharpe, Sortino, beta, net exposure, profit factor).
v4.9.0: Hourly schedule behind a fast gate (scripts/schedule_gate.py; GitHub started runs 8-16h late), skip writes
        nothing; calibrated confidence (what calls at that level actually hit); rules with n_eff below min_n_eff
        kept out of the prompts; per-ticker record carries a 95% interval; no earnings lookup for ETFs/indexes
v4.8.2: Time limits on outside calls (Gemini per request, Yahoo events, universe download) + timestamped phase log
v4.8.0: Long-history research (S&P 500 since 1928, Fama-French factors since 1926, sector ETFs) with a 2005 holdout,
        fed to the macro/critic prompt as market-level context (scripts/long_research.py, monthly workflow)
v4.7.0: Backtest on a fixed large-cap universe (less hand-picked), 95% intervals, earnings-window scoring,
        12-month track record, archive of files older than 24 months, data/data_index.json for the dashboard
v4.6.0: Rules backtest (2y daily, 3d horizon) fed to the prompts + paper portfolios (live AI/rules/always-bull and backtest) vs SPY
v4.5.0: Known events instead of AI web search: next earnings date (caps confidence when inside the horizon) + recent headlines
v4.4.1: NYSE holidays/early closes computed from exchange rules (data/market_calendar.json)
v4.4.0: Fair scoring vs SPY (return size + excess), Gemini structured JSON output with free-text fallback
v4.3.0: Multi-timeframe features, rules baseline, track-record feedback + confidence cap
v4.2.12: Removed DY (13 Tickers total), Added Retry Logic for Individual Tickers
"""

import os
import sys
import json
import math
import threading
import time
import traceback
from datetime import datetime, date, timedelta
from zoneinfo import ZoneInfo

import numpy as np
import pandas as pd
import yfinance as yf
from google import genai
from google.genai import types

from quant_features import (compute_features, quant_signal, compute_track_record, confidence_cap, score_call,
                            calibrated_confidence, ticker_record, LONG_RUN, BEAR_CONF_CAP, BEAR_GUARD_CHECK, apply_bear_cap, bear_guard,
                            state_base_rate, vix_snapshot, ticker_recent, read_prob_up, base_prob_up,
                            atr_share_1y, month_range, cited_evidence)
from market_calendar import build_calendar
from schedule_gate import expected_asof as gate_expected_asof, decide as gate_decide, next_attempt
from events import fetch_events, earnings_reactions, usual_report_move, earnings_in_window, report_after_window, apply_event_cap, EARNINGS_CONF_CAP
from forward_test import ETF_SYMBOLS as FORWARD_ETFS, update as forward_update
from dca_plans import FX_SYMBOL, update as dca_update
from screener import build as build_screener, ai_adds as screener_ai_adds
from backtest import backtest_rules, all_days_long_trades
from portfolio import simulate, thin, DEFAULTS as PORTFOLIO_DEFAULTS
from valuation import build_valuation
from desk import (daily_returns as desk_returns, book as desk_book, concentration, moves_with,
                  beta as desk_beta, open_calls, attribution)

ET = ZoneInfo("America/New_York")
BKK = ZoneInfo("Asia/Bangkok")
DATA_DIR = "data"
PROMPT_VERSION = "v4.24"
SYSTEM_VERSION = "v4.84.0-Evidence"
# v4.71: the AI named the Santa rally as a catalyst for SPY, QQQ and VGT; neither idea held up when tested
# (scripts/season_study.py; the pre-report drift was tried on 2,574 reports of 44 stocks, 2012-2020 vs 2021-2026)
SEASON_RULE = (
    "Santa Rally และฤดูกาลไม่ใช่เหตุผลเรื่องทิศ: ตั้งแต่ปี 2006 ช่วง 5 วันทำการท้ายปีถึง 2 วันแรกของปีใหม่ S&P 500 ขึ้นใน 3 วัน 52% "
    "เทียบกับวันธรรมดา 57% ผลของช่วงเปลี่ยนเดือนก็หายไปหลังปี 2005 และหุ้นในช่วง 3 วันก่อนวันงบไม่ได้ขึ้นมากกว่าวันปกติของตัวเอง (ปี 2021-2026)"
)
# v4.74: on 2026-12-22 all 18 calls were neutral, so nothing could be learned about direction. The AI now also gives a chance
# for every ticker every day; it is scored with the Brier score against base_prob_up (js/stats.js probStats), never traded on.
PROB_RULE = (
    "prob_up = โอกาสเป็น % (จำนวนเต็ม 0-100) ที่ราคาปิดอีก 3 วันทำการจะสูงกว่าราคาปิดวันนี้ ต้องตอบทุกตัว แม้ bias เป็น neutral "
    "เริ่มจากค่าเฉลี่ยของ state_base_rate.p_up_3d (กองทุน ETF เริ่มที่ 58) แล้วขยับเฉพาะเมื่อมีหลักฐานเฉพาะตัว หลักฐานอ่อนให้ขยับน้อย "
    "ใช้เลขละเอียดได้ เช่น 53 ไม่ต้องปัดเป็น 50 หรือ 55 ระบบวัดความแม่นของเลขนี้เทียบกับฐานสถิติ "
    "prob_up ไม่ใช่ confidence และไม่ต้องเปลี่ยน bias ตามเลขนี้"
)
# v4.84 (scripts/evidence_study.py, tries #29 and #30): most bull calls cited these, and none of them tells the next 3 days.
# WDC was called bull six times in two weeks, each time citing that the rules had been right 69% on it; such stocks are then right 50-54%.
EVIDENCE_RULE = (
    "หลักฐานราคาต่อไปนี้ทดสอบกับหุ้น 164 ตัว (2012-2026) แล้วไม่เพิ่มโอกาสขึ้นใน 3 วัน: trend_regime up, ราคาเหนือ SMA200, "
    "rs_20d_vs_spy บวก, ret_20d หรือ ret_60d บวก, RSI14 45-65, macd_hist_atr บวก, ราคาใกล้แนวรับ "
    "หุ้นที่มีหลักฐานเหล่านี้ขึ้นใน 3 วันราว 52-56% เท่ากับหุ้นทั่วไป (53-55%) ใช้บรรยายสภาพหุ้นได้ แต่มีหลายข้อพร้อมกันก็ไม่ได้ทำให้มั่นใจขึ้น "
    "ถ้าเหตุผลของ bull มีแต่หลักฐานพวกนี้ ให้ confidence ไม่เกิน 55"
)
EVIDENCE_PATH = os.path.join(DATA_DIR, "evidence.json")
PRICE_HISTORY_PERIOD = "2y"  # SMA200 + 52-week range, and ~1.7 years of rules backtest after warm-up

TRACK_WINDOW_MONTHS = 12   # track record / confidence cap look back this far
ARCHIVE_AFTER_MONTHS = 24  # history/prices files older than this move to data/archive/
MAX_MACRO_CALLS = 1
MAX_MICRO_CALLS = 4
SLEEP_SECONDS = 15
# Seconds to wait before each retry of a model that answered 503 (overloaded), before moving down the chain.
OVERLOAD_RETRY_WAITS = [int(x) for x in os.getenv("OVERLOAD_RETRY_WAITS", "30,60").split(",") if x.strip().isdigit()]

# A hung network call once ran a scheduled job into its 45-minute limit (2026-12-08). Every slow outside call now
# has a limit: Gemini per request (then the next model in the chain), Yahoo events and the universe download overall.
GEMINI_TIMEOUT_MS = int(os.getenv("GEMINI_TIMEOUT_SECONDS", "180")) * 1000
EVENTS_BUDGET_SECONDS = int(os.getenv("EVENTS_BUDGET_SECONDS", "240"))
UNIVERSE_BUDGET_SECONDS = int(os.getenv("UNIVERSE_BUDGET_SECONDS", "300"))
SCREENER_BUDGET_SECONDS = int(os.getenv("SCREENER_BUDGET_SECONDS", "240"))
SCREEN_ADDS = int(os.getenv("SCREEN_ADDS", "5"))  # v4.67: screener names the AI also analyses each day
_T0 = time.monotonic()

unusable_models = {}


def log_phase(msg):
    """Timestamped progress line with seconds since start, so a stuck run shows where it stopped."""
    print(f"[{datetime.now(BKK).strftime('%H:%M:%S')} +{time.monotonic() - _T0:.0f}s] {msg}", flush=True)


def run_with_budget(fn, seconds, label):
    """Run fn() in a daemon thread and stop waiting after `seconds`. -> (finished, result).
    A daemon thread cannot block the process from exiting if the call never returns."""
    box = {}

    def target():
        try:
            box["result"] = fn()
        except Exception as e:  # reported by the caller like any other failure
            box["error"] = e

    th = threading.Thread(target=target, daemon=True, name=label)
    th.start()
    th.join(seconds)
    if th.is_alive():
        log_phase(f"[Timeout] {label} still running after {seconds}s: continuing without waiting")
        return False, None
    if "error" in box:
        raise box["error"]
    return True, box.get("result")

def load_json(path, default=None):
    if not os.path.exists(path):
        return default
    with open(path, "r", encoding="utf-8") as f:
        return json.load(f)

def save_json(path, obj):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp_path = f"{path}.tmp"
    with open(tmp_path, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=2)
    os.replace(tmp_path, path)

RESEARCH_PATH = "data/research.json"  # written monthly by scripts/long_research.py


def research_context(report):
    """Compact market-level summary of the long-history research for the macro prompt (None if not run yet)."""
    if not isinstance(report, dict) or not isinstance(report.get("for_prompt"), dict):
        return None
    return {"asof": report.get("asof"), "holdout_from": report.get("split"),
            "tests": report.get("tests_count"), **report["for_prompt"]}


def get_expected_asof(holidays):
    return gate_expected_asof(holidays, datetime.now(ET))

def add_trading_days(start_str, n_days, holidays):
    cur = date.fromisoformat(start_str)
    added = 0
    while added < n_days:
        cur += timedelta(days=1)
        if cur.weekday() < 5 and cur.isoformat() not in holidays:
            added += 1
    return cur.isoformat()

def count_trading_days_between(start_str, end_str, holidays):
    if not start_str or not end_str or start_str >= end_str:
        return 0
    cur = date.fromisoformat(start_str)
    end = date.fromisoformat(end_str)
    cnt = 0
    while cur < end and cnt < 120:
        cur += timedelta(days=1)
        if cur.weekday() < 5 and cur.isoformat() not in holidays:
            cnt += 1
    return cnt

def compute_wilder_rsi(close_series, period=14):
    delta = close_series.diff()
    gain = delta.clip(lower=0)
    loss = -delta.clip(upper=0)
    avg_gain = gain.ewm(alpha=1 / period, min_periods=period, adjust=False).mean()
    avg_loss = loss.ewm(alpha=1 / period, min_periods=period, adjust=False).mean()
    rs = avg_gain / avg_loss.replace(0, np.nan)
    rsi = 100 - (100 / (1 + rs))
    return float(rsi.iloc[-1]) if pd.notna(rsi.iloc[-1]) else None

def compute_wilder_atr(df, period=14):
    high = df["High"]
    low = df["Low"]
    prev_close = df["Close"].shift(1)
    tr = pd.concat([
        (high - low),
        (high - prev_close).abs(),
        (low - prev_close).abs()
    ], axis=1).max(axis=1)
    atr = tr.ewm(alpha=1 / period, min_periods=period, adjust=False).mean()
    return float(atr.iloc[-1]) if pd.notna(atr.iloc[-1]) else None

def evaluate_decision_rule_j(item, prices_all, trading_days_sorted, neutral_band_mult):
    d_str = item["date"]
    t_str = item["target_date"]
    ticker = item["ticker"]
    bias = item["bias"]
    entry_close = float(item["entry_close"])
    inv = item.get("invalidation")
    atr14 = float(item.get("atr14") or 0)
    h = int(str(item.get("horizon", "3d")).replace("d", ""))

    window_days = [d for d in trading_days_sorted if d_str < d <= t_str]
    if not window_days:
        return None

    for s in window_days:
        day_prices = prices_all.get(s, {}).get(ticker)
        if not day_prices or len(day_prices) < 2:
            return {"outcome": "n/a", "outcome_close": None, "outcome_date": s}
        o_px, c_px = float(day_prices[0]), float(day_prices[1])

        if bias == "bull" and inv is not None:
            if o_px < float(inv):
                return {"outcome": "miss", "outcome_close": round(o_px, 4), "outcome_date": s}
            if c_px < float(inv):
                return {"outcome": "miss", "outcome_close": round(c_px, 4), "outcome_date": s}
        elif bias == "bear" and inv is not None:
            if o_px > float(inv):
                return {"outcome": "miss", "outcome_close": round(o_px, 4), "outcome_date": s}
            if c_px > float(inv):
                return {"outcome": "miss", "outcome_close": round(c_px, 4), "outcome_date": s}

    target_px = prices_all.get(t_str, {}).get(ticker)
    if not target_px or len(target_px) < 2:
        return {"outcome": "n/a", "outcome_close": None, "outcome_date": t_str}

    final_close = float(target_px[1])
    if bias == "bull":
        res = "hit" if final_close > entry_close else "miss"
    elif bias == "bear":
        res = "hit" if final_close < entry_close else "miss"
    else:
        pct_move = abs(final_close / entry_close - 1.0) * 100.0
        band = neutral_band_mult * ((atr14 / entry_close) * 100.0) * math.sqrt(h)
        res = "hit" if pct_move <= band else "miss"

    return {"outcome": res, "outcome_close": round(final_close, 4), "outcome_date": t_str}

def record_failure(lessons, phase, reason):
    now_iso = datetime.now(BKK).isoformat(timespec="seconds")
    failed = lessons.setdefault("failed_runs", [])
    failed.append({"date": now_iso, "phase": phase, "reason": str(reason)[:300]})
    lessons["failed_runs"] = failed[-20:]
    save_json(f"{DATA_DIR}/lessons.json", lessons)

def parse_json_response(resp_text):
    txt = (resp_text or "").strip()
    if "{" in txt and "}" in txt:
        start_idx = txt.find("{")
        end_idx = txt.rfind("}") + 1
        txt = txt[start_idx:end_idx]
    return json.loads(txt)

MACRO_SCHEMA = {
    "type": "object",
    "properties": {k: {"type": "string"} for k in ("macro_md", "analyst_md", "critic_md", "risk_md")},
    "required": ["macro_md", "analyst_md", "critic_md", "risk_md"],
}

MICRO_ITEM_SCHEMA = {
    "type": "object",
    "properties": {
        "bias": {"type": "string", "enum": ["bull", "bear", "neutral"]},
        "confidence": {"type": "integer", "minimum": 0, "maximum": 100},
        "horizon": {"type": "string", "enum": ["1d", "3d", "5d"]},
        "reasons": {"type": "array", "items": {"type": "string"}},
        "risks": {"type": "array", "items": {"type": "string"}},
        "catalyst": {"type": "string"},
        "long_term": {
            "type": "object",
            "properties": {"view": {"type": "string"}, "zone": {"type": "string"}},
            "required": ["view", "zone"],
        },
        "prob_up": {"type": "integer", "minimum": 0, "maximum": 100},
    },
    "required": ["bias", "confidence", "horizon", "reasons", "risks", "catalyst", "long_term", "prob_up"],
}


def micro_schema(symbols):
    return {"type": "object", "properties": {s: MICRO_ITEM_SCHEMA for s in symbols}, "required": list(symbols)}


def call_gemini_with_fallback(client, models_chain, contents, sys_instruction, allow_search=True, json_schema=None):
    """json_schema: ask for structured JSON output. Not combinable with search grounding, so it is only
    sent when search is off; if a model rejects it (400), the same model is retried without it."""
    last_err = None
    global unusable_models

    for idx, mdl in enumerate(models_chain):
        if mdl in unusable_models:
            print(f"    [Skip] Model '{mdl}' is marked unusable for this run: {unusable_models[mdl]}")
            continue

        current_allow_search = allow_search
        structured = json_schema is not None
        overload_waits = list(OVERLOAD_RETRY_WAITS)

        while True:
            use_schema = False
            try:
                tools = [{"google_search": {}}] if current_allow_search else None
                use_schema = structured and not tools
                cfg = {"system_instruction": sys_instruction, "tools": tools, "temperature": 0.2}
                if use_schema:
                    cfg.update(response_mime_type="application/json", response_json_schema=json_schema)
                resp = client.models.generate_content(
                    model=mdl,
                    contents=contents,
                    config=types.GenerateContentConfig(**cfg),
                )
                parsed = parse_json_response(resp.text)
                return parsed, mdl, current_allow_search

            except Exception as e:
                err_str = str(e)
                print(f"    [Error] Model '{mdl}' (search={current_allow_search}, json_schema={use_schema}) failed: {err_str[:120]}")

                if use_schema and ("400" in err_str or "INVALID_ARGUMENT" in err_str):
                    print(f"    [Fallback] Retrying '{mdl}' without JSON schema (free-text JSON parsing)...")
                    structured = False
                    continue

                if "429" in err_str:
                    if current_allow_search:
                        print(f"    [Fallback] Retrying '{mdl}' without search grounding...")
                        current_allow_search = False
                        continue
                    else:
                        print(f"    [Fallback] Model '{mdl}' hit 429 even without search. Marking unusable.")
                        unusable_models[mdl] = "429_exhausted"
                        last_err = e
                        time.sleep(3)
                        break
                        
                elif "404" in err_str or "400" in err_str or "403" in err_str:
                    print(f"    [Fallback] Model '{mdl}' invalid or access denied. Marking unusable.")
                    unusable_models[mdl] = "invalid_or_denied"
                    last_err = e
                    break
                    
                elif "503" in err_str or "UNAVAILABLE" in err_str or "overloaded" in err_str.lower():
                    # Demand spikes usually pass within a minute: wait and retry the same (better) model
                    # before dropping to a smaller fallback model.
                    if overload_waits:
                        wait = overload_waits.pop(0)
                        print(f"    [Retry] Model '{mdl}' overloaded (503). Waiting {wait}s, then retrying the same model...")
                        time.sleep(wait)
                        continue
                    print(f"    [Fallback] Model '{mdl}' still overloaded after retries. Not blocking model, trying next.")
                    last_err = e
                    time.sleep(3)
                    break
                    
                else:
                    last_err = e
                    break
                    
    raise last_err

def chunk_list(items, n_chunks):
    if not items:
        return []
    n_chunks = max(1, min(n_chunks, len(items)))
    k, m = divmod(len(items), n_chunks)
    return [items[i * k + min(i, m):(i + 1) * k + min(i + 1, m)] for i in range(n_chunks)]

def _load_all(pattern_dir):
    out = []
    if os.path.isdir(pattern_dir):
        for name in sorted(os.listdir(pattern_dir)):
            if name.endswith(".json"):
                out.append(load_json(os.path.join(pattern_dir, name)))
    return out

def _months_back(ym, n):
    y, m = int(ym[:4]), int(ym[5:7])
    m -= n
    while m <= 0:
        m += 12
        y -= 1
    return f"{y:04d}-{m:02d}"

def _month_files(sub, prefix):
    d = f"{DATA_DIR}/{sub}"
    if not os.path.isdir(d):
        return []
    return sorted(n[len(prefix):-5] for n in os.listdir(d) if n.startswith(prefix) and n.endswith(".json"))

def load_track_window(asof, months=TRACK_WINDOW_MONTHS):
    """History records from the last `months` months and every stored price month they need (read-only)."""
    first = _months_back(asof[:7], months - 1)
    records = []
    for ym in _month_files("history", "history_"):
        if ym >= first:
            recs = load_json(f"{DATA_DIR}/history/history_{ym}.json", [])
            records.extend(r for r in recs if isinstance(r, dict))
    prices = {}
    for ym in _month_files("prices", "prices_"):
        if ym >= _months_back(first, 1):
            for d, m in (load_json(f"{DATA_DIR}/prices/prices_{ym}.json", {}) or {}).items():
                prices.setdefault(d, {}).update(m)
    return records, prices

def archive_old_months(asof, keep_months=ARCHIVE_AFTER_MONTHS):
    """Move history/prices files older than keep_months into data/archive/ so the live folders (and what
    the dashboard and track record read) stay small. Nothing is deleted. Returns the moved file names."""
    cutoff = _months_back(asof[:7], keep_months - 1)  # keep exactly keep_months, this month included
    moved = []
    for sub, prefix in (("history", "history_"), ("prices", "prices_")):
        for ym in _month_files(sub, prefix):
            if ym < cutoff:
                os.makedirs(f"{DATA_DIR}/archive/{sub}", exist_ok=True)
                os.replace(f"{DATA_DIR}/{sub}/{prefix}{ym}.json", f"{DATA_DIR}/archive/{sub}/{prefix}{ym}.json")
                moved.append(f"{sub}/{prefix}{ym}.json")
    return moved

def write_data_index(asof):
    """data/data_index.json: which month files exist, so the dashboard loads exactly those."""
    idx = {"asof": asof, "history": _month_files("history", "history_"), "prices": _month_files("prices", "prices_"),
           "track_window_months": TRACK_WINDOW_MONTHS, "archive_after_months": ARCHIVE_AFTER_MONTHS}
    save_json(f"{DATA_DIR}/data_index.json", idx)
    return idx

YF_RETRY_WAIT_SECONDS = 20
# v4.67.1: twice (2026-12-18 01:35 and 2026-12-22 02:14 UTC, ~4.5-5 h after the close) a run failed 0/13 within
# seconds while the next run of the same code was fine: Yahoo had no full bar yet for the close the run expected.
# A run now checks one probe symbol first and waits a little; if the bar is still missing it ends "waiting"
# without using up one of the gate's MAX_ATTEMPTS (three such early runs could otherwise give the day up).
READY_PROBE = "SPY"
READY_TRIES = int(os.getenv("READY_TRIES", "3"))
READY_WAIT_SECONDS = int(os.getenv("READY_WAIT_SECONDS", "600"))


def _split_batch(data, symbols):
    """{sym: DataFrame} from one yf.download(group_by="ticker"); symbols with no rows are left out."""
    out = {}
    if data is None or getattr(data, "empty", True):
        return out
    multi = isinstance(data.columns, pd.MultiIndex)
    for s in symbols:
        try:
            df = data[s] if multi else (data if len(symbols) == 1 else None)
        except KeyError:
            df = None
        if df is not None:
            df = df.dropna(how="all")
            if len(df):
                out[s] = df
    return out


def close_published(asof, symbol=READY_PROBE):
    """True when Yahoo already has a full daily bar (OHLC + volume, the rows Phase 1 keeps) for `asof`."""
    try:
        df = yf.download(symbol, period="10d", interval="1d", auto_adjust=False, progress=False,
                         threads=False, multi_level_index=False, timeout=10)
    except Exception as e:
        print(f"  [Ready] {symbol} probe failed ({str(e)[:60]})")
        return False
    if df is None or df.empty:
        return False
    if isinstance(df.columns, pd.MultiIndex):
        df.columns = df.columns.get_level_values(0)
    cols = [c for c in ("Open", "High", "Low", "Close", "Volume") if c in df.columns]
    df = df.dropna(subset=cols)
    return asof in set(pd.to_datetime(df.index).strftime("%Y-%m-%d"))


def wait_for_close(asof, tries=None, wait=None, log=print):
    """Probe up to `tries` times, `wait` seconds apart; -> True once the close is published."""
    tries = READY_TRIES if tries is None else tries
    wait = READY_WAIT_SECONDS if wait is None else wait
    for i in range(max(1, tries)):
        if i:
            log(f"  [Ready] no full {READY_PROBE} bar for {asof} yet; check {i + 1}/{tries} in {wait}s")
            time.sleep(wait)
        if close_published(asof):
            return True
    return False


def yf_batch(symbols, log=print, **kw):
    """yf.download for many symbols as {sym: DataFrame}. Yahoo throttling shows up as empty symbols
    ("possibly delisted"), so the missing ones are asked for once more after a pause (v4.60).
    A batch that raises counts as all missing; never raises."""
    symbols = list(symbols)
    args = dict(period=PRICE_HISTORY_PERIOD, interval="1d", progress=False, group_by="ticker", threads=False, timeout=15)
    args.update(kw)
    out = {}
    for attempt in range(2):
        missing = [s for s in symbols if s not in out]
        if not missing:
            break
        if attempt:
            log(f"  [Retry] {len(missing)} symbol(s) came back empty, retrying in {YF_RETRY_WAIT_SECONDS}s: {', '.join(missing[:8])}")
            time.sleep(YF_RETRY_WAIT_SECONDS)
        try:
            out.update(_split_batch(yf.download(missing, **args), missing))
        except Exception as e:
            log(f"  [Retry] batch download failed ({str(e)[:80]})")
    return out


def download_adjusted_closes(symbols):
    """{sym: Series of dividend-adjusted closes, index ISO date} for the forward test (v4.19)."""
    frames = yf_batch(symbols, auto_adjust=True)
    out = {}
    for s, df in frames.items():
        try:
            ser = df["Close"].dropna()
        except (KeyError, TypeError):
            continue
        if len(ser):
            ser.index = [d.strftime("%Y-%m-%d") for d in pd.to_datetime(ser.index)]
            out[s] = ser.astype(float)
    return out


def download_frames(symbols, asof, log=print):
    """Daily OHLC up to asof for a list of symbols, in one batch. Best effort: a symbol that fails is left out,
    and a failed batch returns {} (the universe backtest is optional, the daily run must not depend on it)."""
    if not symbols:
        return {}
    frames = yf_batch(symbols, log=log, auto_adjust=False)
    out = {}
    for s, df in frames.items():
        try:
            df = df.dropna(subset=["Open", "High", "Low", "Close"])
            df.index = pd.to_datetime(df.index).strftime("%Y-%m-%d")
            df = df[df.index <= asof]
            if len(df) > 80:
                out[s] = df[["Open", "High", "Low", "Close"]].astype(float)
        except Exception:
            continue
    return out

def _pack(sim):
    if not sim:
        return None
    sim = dict(sim)
    sim["curve"] = thin(sim["curve"])
    sim["benchmark_curve"] = thin(sim["benchmark_curve"])
    return sim

def _backtest_section(frames, summary, trades, sectors, pf_params):
    sec = {"summary": summary, "rules": None, "always_bull": None}
    if trades:
        closes = {}
        for s, df in frames.items():
            for d, c in df["Close"].items():
                closes.setdefault(d, {})[s] = float(c)
        sec["rules"] = _pack(simulate(trades, closes, sectors, params=pf_params))
        sec["always_bull"] = _pack(simulate(all_days_long_trades(frames, 3), closes, sectors, params=pf_params))
    return sec

def build_portfolio_doc(asof, frames_bt, bt_summary, bt_trades, sectors, params, universe=None):
    """Paper portfolios: live (from every stored call) and rules backtest, all vs holding SPY."""
    pf_params = {
        "risk_pct": float(params.get("risk_per_trade_pct", PORTFOLIO_DEFAULTS["risk_pct"])),
        "max_position_pct": float(params.get("max_position_pct", PORTFOLIO_DEFAULTS["max_position_pct"])),
        "sector_cap_pct": float(params.get("sector_concentration_pct", PORTFOLIO_DEFAULTS["sector_cap_pct"])),
        # commission + spread + slippage per side on the traded value; 5 bps is a fair figure for liquid US names
        "cost_bps": float(params.get("cost_bps_per_side", 5.0)),
        # calls are held 3 trading days, so three daily tranches share the book
        "tranches": int(params.get("portfolio_tranches", 3)),
    }
    records = [r for recs in _load_all(f"{DATA_DIR}/history") if isinstance(recs, list) for r in recs]
    closes = {}
    for month in _load_all(f"{DATA_DIR}/prices"):
        for d, m in (month or {}).items():
            closes.setdefault(d, {}).update({k: v[1] for k, v in m.items() if v and len(v) >= 2})
    live_bull = [dict(r, bias="bull") for r in records if r.get("bias") in ("bull", "bear")]
    live = {
        "ai": _pack(simulate(records, closes, sectors, key="bias", params=pf_params)),
        "rules": _pack(simulate(records, closes, sectors, key="quant_bias", params=pf_params)),
        "always_bull": _pack(simulate(live_bull, closes, sectors, params=pf_params)),
        # v4.28: the AI book split by side, to see whether the long or the short calls lose the money
        "ai_long": _pack(simulate([dict(r, bias="bull") for r in records if r.get("bias") == "bull"], closes, sectors, params=pf_params)),
        "ai_short": _pack(simulate([dict(r, bias="bear") for r in records if r.get("bias") == "bear"], closes, sectors, params=pf_params)),
    }
    bt = _backtest_section(frames_bt, bt_summary, bt_trades, sectors, pf_params)
    bt_uni = None
    if universe and universe.get("summary"):
        bt_uni = _backtest_section(universe["frames"], universe["summary"], universe["trades"],
                                   universe.get("sectors") or {}, pf_params)
    return {
        "asof": asof,
        "params": {**PORTFOLIO_DEFAULTS, **pf_params},
        "method": "Enter at the signal-day close, exit at the target-date close; size = risk_pct of equity per 1 ATR, "
                  f"capped per ticker/sector/gross (pro rata when a cap binds); {pf_params['tranches']} daily tranches "
                  f"for the overlapping 3-day holds; bull long, bear short, neutral flat; no stops; "
                  f"{pf_params['cost_bps']:g} bps cost per side on traded value (no short borrow fee).",
        "live": live,
        "backtest": bt,
        "backtest_universe": bt_uni,
    }

def market_headlines(events_by_ticker, benchmarks, limit=8):
    """Benchmark (SPY/QQQ) headlines, newest first, de-duplicated: the macro desk's news context."""
    seen, out = set(), []
    pool = [h for b in benchmarks for h in (events_by_ticker.get(b) or {}).get("headlines", [])]
    for h in sorted(pool, key=lambda x: x["published"], reverse=True):
        if h["title"].lower() not in seen:
            seen.add(h["title"].lower())
            out.append(h)
    return out[:limit]

# v4.17: parts of a run that fail while the rest goes on. They used to be printed only, so the paper portfolio
# could stop for days while every run reported "ok". Now they go into heartbeat.json and analysis meta, the alert
# step opens an issue for them, and the dashboard says which part is behind.
STEP_WARNINGS = []


def step_warning(step, e):
    msg = f"{step} failed: {str(e)[:120]}"
    print(f"  [Warning] {msg}")
    STEP_WARNINGS.append(msg)


def main():
    STEP_WARNINGS.clear()
    print(f"[{datetime.now(BKK).isoformat(timespec='seconds')}] ProTrade Script Started ({SYSTEM_VERSION})")
    force_run = os.getenv("FORCE_RUN", "false").lower() == "true"
    api_key = os.getenv("GEMINI_API_KEY", "").strip()
    primary_model = os.getenv("GEMINI_MODEL", "gemini-3.8-flash").strip()
    use_search_env = os.getenv("USE_SEARCH", "false").lower() == "true"
    
    fallback_env = os.getenv("GEMINI_FALLBACK_MODELS", "").strip()
    if fallback_env:
        fallback_models = [m.strip() for m in fallback_env.split(",") if m.strip()]
    else:
        fallback_models = [
            "gemini-4-hydrogen",
            "gemini-3.5-flash-lite",
        ]
        
    models_chain = list(dict.fromkeys([primary_model] + fallback_models))

    # เอา DY ออก เหลือ 13 ตัว
    watchlist_cfg = load_json(f"{DATA_DIR}/watchlist.json", {
        "default": ["SPY", "QQQ", "DIA", "MSFT", "NVDA", "SKHY", "OKLO", "LLY", "SCHD", "VGT", "BSX", "WDC", "CCJ"],
        "benchmarks": ["SPY", "QQQ"],
        "sectors": {},
        "holidays": [],
        "half_days": []
    })
    config = load_json(f"{DATA_DIR}/config.json", {
        "config_version": 1,
        "params": {
            "analysis_trigger_atr": 1.0,
            "neutral_band_mult": 0.3,
            "invalidation_atr_mult": 0.5,
            "sr_days": 10,
            "min_n_eff": 30,
            "max_rules": 10,
            "max_new_rules_per_7d": 3,
            "max_searches_total": 100,
            "param_change_gap_pp": 5,
            "full_refresh_days": 5,
            "risk_per_trade_pct": 1.0,
            "max_position_pct": 15,
            "sector_concentration_pct": 40
        }
    })
    heartbeat = load_json(f"{DATA_DIR}/heartbeat.json", {})
    lessons = load_json(f"{DATA_DIR}/lessons.json", {"rules": [], "last_review": "2026-01-01", "failed_runs": []})
    prev_analysis = load_json(f"{DATA_DIR}/analysis.json", {"tickers": {}})

    # NYSE holidays from the exchange rules (last, this and next year) + any one-off closures listed by hand
    this_year = datetime.now(ET).year
    market_cal = build_calendar(
        [this_year - 1, this_year, this_year + 1],
        watchlist_cfg.get("holidays", []),
        watchlist_cfg.get("half_days", []),
    )
    if load_json(f"{DATA_DIR}/market_calendar.json") != market_cal:
        save_json(f"{DATA_DIR}/market_calendar.json", market_cal)
    holidays = market_cal["holidays"]
    expected_asof = get_expected_asof(holidays)
    now_bkk_iso = datetime.now(BKK).isoformat(timespec="seconds")
    
    # Same decision as the workflow's gate (scripts/schedule_gate.py). A skip writes nothing, so the
    # hourly scheduled runs that have nothing to do make no commit.
    due, why = gate_decide(heartbeat, expected_asof, force_run)
    if not due:
        print(f"[Phase 0] Skipped: {why}")
        return
    if not wait_for_close(expected_asof):
        same_day = heartbeat.get("expected_asof") == expected_asof
        heartbeat.update({"last_checked": now_bkk_iso, "expected_asof": expected_asof, "status": "waiting",
                          "attempts": int(heartbeat.get("attempts") or 0) if same_day else 0,
                          "note": f"Yahoo ยังไม่มีราคาปิด {expected_asof} ({READY_PROBE}, เช็ค {READY_TRIES} ครั้ง) รอรอบถัดไป"})
        save_json(f"{DATA_DIR}/heartbeat.json", heartbeat)
        print(f"[Phase 0] Waiting: Yahoo has no {expected_asof} close yet; the next scheduled run tries again")
        return
    # Record which day this attempt is for before doing anything, so a crash is counted too
    # (the gate stops hourly retries after MAX_ATTEMPTS runs that end failed/partial).
    heartbeat.update({"expected_asof": expected_asof, "attempts": next_attempt(heartbeat, expected_asof)})
    save_json(f"{DATA_DIR}/heartbeat.json", heartbeat)

    if not api_key:
        record_failure(lessons, "Phase 0", "Missing GEMINI_API_KEY secret")
        heartbeat.update({"last_checked": now_bkk_iso, "expected_asof": expected_asof, "status": "failed", "note": "Missing GEMINI_API_KEY"})
        save_json(f"{DATA_DIR}/heartbeat.json", heartbeat)
        sys.exit(1)

    tickers_core = list(watchlist_cfg.get("default", []))
    benchmarks = watchlist_cfg.get("benchmarks", ["SPY", "QQQ"])
    # v4.67 AI layer: the screener's top momentum names (not on the watchlist) are analysed too. They come from the
    # last screener run, so the choice uses only closes known before this analysis. Tagged from_screener so their
    # record reads apart; one that fails to download is dropped, never fatal.
    screen_adds = []
    try:
        screen_adds = screener_ai_adds(load_json(f"{DATA_DIR}/screener.json", None), tickers_core, expected_asof, n=SCREEN_ADDS)
    except Exception as e:
        step_warning("Screener picks", e)
    screen_by = {a["s"]: a for a in screen_adds}
    for a in screen_adds:
        watchlist_cfg.setdefault("sectors", {}).setdefault(a["s"], a.get("sector") or "Unknown")
    tickers_default = tickers_core + [a["s"] for a in screen_adds]
    # A name whose call still waits for its outcome keeps getting prices until it is scored (a screener pick may
    # leave the list the next day; without its closes the call could never be decided).
    _yms = {expected_asof[:7], (date.fromisoformat(expected_asof).replace(day=1) - timedelta(days=1)).strftime("%Y-%m")}
    price_carry = sorted({r.get("ticker") for ym in _yms for r in (load_json(f"{DATA_DIR}/history/history_{ym}.json", []) or [])
                          if r.get("outcome") is None and r.get("ticker")} - set(tickers_default) - set(benchmarks))
    if screen_adds or price_carry:
        print(f"[Screener] AI adds {[a['s'] for a in screen_adds]}; prices only for open calls {price_carry}")
    all_symbols = list(dict.fromkeys(tickers_default + benchmarks + price_carry))
    event_symbols = list(dict.fromkeys(tickers_default + benchmarks))
    params = config["params"]
    sr_days = int(params.get("sr_days", 10))
    inv_mult = float(params.get("invalidation_atr_mult", 0.5))
    trig_atr = float(params.get("analysis_trigger_atr", 1.0))
    full_refresh_days = int(params.get("full_refresh_days", 5))

    metrics_by_ticker = {}
    frames_bt = {}  # per-ticker OHLC up to expected_asof, for the rules backtest
    monthly_price_updates = {}
    missing_from_batch = []

    log_phase(f"Starting Phase 1: Downloading data for {len(all_symbols)} symbols (Batch Download Mode)...")

    try:
        # threads=False: yfinance's threaded batch mode intermittently fails tickers with
        # "database is locked" (its sqlite cache); sequential is slower but reliable.
        all_data = yf.download(all_symbols, period=PRICE_HISTORY_PERIOD, interval="1d", auto_adjust=False, progress=False, group_by='ticker', threads=False, timeout=15)
        print(f"  -> Batch download completed.")
    except Exception as e:
        print(f"  [Warning] Batch download failed ({e}). Proceeding to fetch individually...")
        all_data = None
        missing_from_batch = all_symbols.copy()

    for sym in all_symbols:
        print(f"  -> Processing {sym}...", end="", flush=True)
        df = None
        
        if all_data is not None:
            try:
                if len(all_symbols) == 1:
                    df = all_data.copy()
                else:
                    df = all_data[sym].copy()
                
                df = df.dropna(subset=["Open", "High", "Low", "Close", "Volume"])
                if df.empty:
                    df = None
            except KeyError:
                df = None

        if df is None:
            print(" Failed in batch. Retrying individually...", end="", flush=True)
            retry_err = None
            for attempt in range(3):
                try:
                    time.sleep(2 * (attempt + 1))
                    df = yf.download(sym, period=PRICE_HISTORY_PERIOD, interval="1d", auto_adjust=False,
                                     progress=False, threads=False, multi_level_index=False, timeout=10)
                    if isinstance(df.columns, pd.MultiIndex):  # older/newer yfinance may still nest (Price, Ticker)
                        df.columns = df.columns.get_level_values(0)
                    df = df.dropna(subset=["Open", "High", "Low", "Close", "Volume"])
                    if not df.empty:
                        retry_err = None
                        break
                    retry_err = "empty result"
                except Exception as e:
                    retry_err = e
                    df = None
            if retry_err is not None:
                print(f" Retry Failed ({str(retry_err)[:50]})")
                metrics_by_ticker[sym] = {"status": "ไม่มีข้อมูล", "reason": f"ข้อมูลว่างเปล่า (Database locked หรือไม่มีข้อมูลในระบบ)"}
                continue

        if df is None or df.empty:
            print(" Failed (No data/Holiday)")
            metrics_by_ticker[sym] = {"status": "ไม่มีข้อมูล", "reason": f"ไม่พบราคาปิด ณ {expected_asof} จาก Yahoo Finance"}
            continue
            
        try:
            df.index = pd.to_datetime(df.index).strftime("%Y-%m-%d")
            df = df[df.index <= expected_asof]

            if df.empty or expected_asof not in df.index:
                print(f" Failed (No data for expected date; last bar {df.index[-1] if len(df) else '-'})")
                metrics_by_ticker[sym] = {"status": "ไม่มีข้อมูล", "reason": f"ไม่พบราคาปิด ณ {expected_asof} จาก Yahoo Finance"}
                continue

            for d_idx, row in df.tail(45).iterrows():
                ym = d_idx[:7]
                monthly_price_updates.setdefault(ym, {}).setdefault(d_idx, {})[sym] = [
                    round(float(row["Open"]), 4),
                    round(float(row["Close"]), 4)
                ]

            close_now = float(df["Close"].iloc[-1])
            prev_close = float(df["Close"].iloc[-2]) if len(df) >= 2 else close_now
            pct_chg = ((close_now / prev_close) - 1.0) * 100.0 if prev_close else 0.0

            if abs(pct_chg) > 25.0:
                print(f" Failed (Abnormal move {pct_chg:.1f}%)")
                metrics_by_ticker[sym] = {"status": "ไม่มีข้อมูล", "reason": f"ราคาเปลี่ยนแปลงผิดปกติ {pct_chg:.1f}% เกิน 25% รอตรวจสอบ"}
                continue

            sma20 = float(df["Close"].rolling(20).mean().iloc[-1]) if len(df) >= 20 else None
            sma50 = float(df["Close"].rolling(50).mean().iloc[-1]) if len(df) >= 50 else None
            rsi14 = compute_wilder_rsi(df["Close"], 14) if len(df) >= 15 else None
            atr14 = compute_wilder_atr(df, 14) if len(df) >= 15 else None

            vol_now = float(df["Volume"].iloc[-1])
            vol_avg20 = float(df["Volume"].rolling(20).mean().iloc[-1]) if len(df) >= 20 else vol_now
            vol_ratio = round(vol_now / vol_avg20, 2) if vol_avg20 > 0 else 1.0

            recent_sr = df.tail(sr_days)
            support = round(float(recent_sr["Low"].min()), 2)
            resistance = round(float(recent_sr["High"].max()), 2)
            if support >= resistance:
                resistance = round(support + (atr14 or 1.0), 2)

            move_atr = round(abs(close_now - prev_close) / atr14, 2) if atr14 and atr14 > 0 else 0.0
            prev_entry = prev_analysis.get("tickers", {}).get(sym, {})
            last_full = prev_entry.get("last_full_date")
            days_since_full = count_trading_days_between(last_full, expected_asof, holidays) if last_full else 999

            mode = "full" if (move_atr >= trig_atr or days_since_full >= full_refresh_days or not last_full) else "short"

            features = compute_features(df, atr14)
            quant = quant_signal(features, rsi14)
            frames_bt[sym] = df[["Open", "High", "Low", "Close"]].astype(float)

            metrics_by_ticker[sym] = {
                "features": features,
                "quant": quant,
                "state_base": state_base_rate(features, rsi14),
                "status": "ok",
                "close": round(close_now, 2),
                "prev_close": round(prev_close, 2),
                "pct_change": round(pct_chg, 2),
                "sma20": round(sma20, 2) if sma20 else None,
                "sma50": round(sma50, 2) if sma50 else None,
                "rsi14": round(rsi14, 2) if rsi14 else None,
                "atr14": round(atr14, 2) if atr14 else None,
                "atr_share_1y": atr_share_1y(df),
                "move_atr": move_atr,
                "vol_ratio_20d": vol_ratio,
                "support": support,
                "resistance": resistance,
                "bull_invalidation": round(support - inv_mult * (atr14 or 0), 2),
                "bear_invalidation": round(resistance + inv_mult * (atr14 or 0), 2),
                "analysis_mode": mode,
                "last_full_date": expected_asof if mode == "full" else last_full,
                "prev_entry": prev_entry if mode == "short" else None,
                "source": f"Yahoo Finance ({expected_asof} close)"
            }
            print(" OK")
        except Exception as e:
            print(f" Failed ({str(e)[:50]})")
            metrics_by_ticker[sym] = {"status": "ไม่มีข้อมูล", "reason": f"ประมวลผลไม่สำเร็จ: {str(e)[:120]}"}

    # Relative strength vs SPY over 20 trading days (percentage points)
    spy_ret20 = (metrics_by_ticker.get("SPY", {}).get("features") or {}).get("ret_20d")
    for sym, m in metrics_by_ticker.items():
        f = m.get("features")
        if f and spy_ret20 is not None and f.get("ret_20d") is not None:
            f["rs_20d_vs_spy"] = round(f["ret_20d"] - spy_ret20, 2)

    valid_count = sum(1 for s in tickers_core if metrics_by_ticker.get(s, {}).get("status") == "ok")
    dropped_adds = [s for s in tickers_default if s not in tickers_core and metrics_by_ticker.get(s, {}).get("status") != "ok"]
    if dropped_adds:
        print(f"[Screener] dropped AI adds without data: {dropped_adds}")
        tickers_default = [s for s in tickers_default if s not in dropped_adds]
        screen_adds = [a for a in screen_adds if a["s"] not in dropped_adds]
        screen_by = {a["s"]: a for a in screen_adds}

    if valid_count < len(tickers_core):
        critical_msg = f"CRITICAL ERROR: ประมวลผลหุ้นสำเร็จเพียง {valid_count}/{len(tickers_core)} ตัว ข้อมูลไม่ครบ บังคับหยุดระบบ"
        print(f"\n{critical_msg}")
        raise RuntimeError(critical_msg)

    # Known events (next earnings date + recent headlines) instead of open-ended AI web search
    events_by_ticker = {}
    funds = {s for s, sec in (watchlist_cfg.get("sectors") or {}).items() if "ETF" in sec or "Index" in sec}
    if os.getenv("FETCH_EVENTS", "true").lower() != "false":
        log_phase(f"Fetching earnings dates and headlines (limit {EVENTS_BUDGET_SECONDS}s)...")
        partial = {}
        # ETFs and indexes have no earnings: Yahoo answers those lookups with a 404 that only adds log noise
        try:
            run_with_budget(lambda: fetch_events(event_symbols, expected_asof, yf.Ticker,
                                                 lambda a, b: count_trading_days_between(a, b, holidays), out=partial,
                                                 no_earnings=funds),
                            EVENTS_BUDGET_SECONDS, "events fetch")
        except Exception as e:
            step_warning("Events fetch", e)
        # whatever arrived in time; the rest have no events (same as a Yahoo miss)
        events_by_ticker = {s: partial.get(s) or {"earnings_date": None, "trading_days_to_earnings": None, "headlines": []}
                            for s in all_symbols}
        for s, e in events_by_ticker.items():  # v4.58: past earnings reactions from the prices already downloaded
            past = e.pop("past_earnings", None)
            if past and s in frames_bt:
                try:
                    e["earnings_moves"] = earnings_reactions(frames_bt[s]["Close"], past)
                except Exception as ex:
                    step_warning(f"Earnings moves {s}", ex)
        upcoming = {s: e["earnings_date"] for s, e in events_by_ticker.items() if e.get("earnings_date")}
        n_head = sum(len(e["headlines"]) for e in events_by_ticker.values())
        print(f"  -> earnings dates: {upcoming} | headlines: {n_head}")

    prices_all = {}
    for ym, days_map in monthly_price_updates.items():
        existing_p = load_json(f"{DATA_DIR}/prices/prices_{ym}.json", {})
        for d_k, sym_map in days_map.items():
            existing_p.setdefault(d_k, {}).update(sym_map)
        monthly_price_updates[ym] = existing_p
        prices_all.update(existing_p)

    trading_days_sorted = sorted(prices_all.keys())

    ym_cur = expected_asof[:7]
    prev_month_dt = date.fromisoformat(expected_asof).replace(day=1) - timedelta(days=1)
    ym_prev = prev_month_dt.strftime("%Y-%m")

    hist_by_ym = {
        ym_prev: load_json(f"{DATA_DIR}/history/history_{ym_prev}.json", []),
        ym_cur: load_json(f"{DATA_DIR}/history/history_{ym_cur}.json", [])
    }

    decided_today = []
    yesterday_summary = {}
    neutral_band_mult = float(params.get("neutral_band_mult", 0.3))

    for ym_key, records in hist_by_ym.items():
        for rec in records:
            if rec.get("outcome") is None and rec.get("target_date") <= expected_asof:
                verdict = evaluate_decision_rule_j(rec, prices_all, trading_days_sorted, neutral_band_mult)
                if verdict:
                    rec.update(verdict)
                    decided_today.append(rec)
                    yesterday_summary[rec["ticker"]] = {
                        "call": f"{rec['bias']} {rec['horizon']}",
                        "result": verdict["outcome"],
                        "note": f"ออกที่ {verdict['outcome_close']} ({verdict['outcome_date']})" if verdict["outcome_close"] else "ข้อมูลขาดช่วง"
                    }

    # Learned rules stay on file until they expire, but only rules backed by enough independent evidence
    # (n_eff >= params.min_n_eff) reach the prompts: a rule drawn from one day is an anecdote, not a lesson.
    lessons["rules"] = [r for r in lessons.get("rules", []) if r.get("expires", "9999-12-31") >= expected_asof]
    min_n_eff = int(config.get("params", {}).get("min_n_eff", 30))
    active_rules = [r for r in lessons["rules"] if int(r.get("n_eff") or 0) >= min_n_eff]
    if len(active_rules) < len(lessons["rules"]):
        print(f"  [Rules] {len(lessons['rules']) - len(active_rules)} rule(s) kept out of the prompts (n_eff below {min_n_eff})")

    # Fair score (return and excess vs SPY over the horizon) on every resolved call; backfills older records.
    all_records = [rec for recs in hist_by_ym.values() for rec in recs]
    for rec in all_records:
        if rec.get("outcome") in ("hit", "miss") and rec.get("excess_pct") is None:
            s = score_call(rec, prices_all)
            if s:
                rec.update({k: s[k] for k in ("ret_pct", "spy_ret_pct", "excess_pct")})

    # How have past calls actually done? Fed back into the prompts and used to cap confidence.
    # Track record over the last TRACK_WINDOW_MONTHS: older months read-only from disk, the two months
    # just updated from memory.
    win_records, win_prices = load_track_window(expected_asof)
    win_records = [r for r in win_records if r.get("date", "")[:7] not in hist_by_ym] + all_records
    for d_k, m in prices_all.items():
        win_prices.setdefault(d_k, {}).update(m)
    log_phase("Track record and rules backtest...")
    track = compute_track_record(win_records, win_prices)
    conf_cap = confidence_cap(track)
    track_summary = {
        "window_months": TRACK_WINDOW_MONTHS,
        "uncertainty": track["uncertainty"],
        "by_earnings": track["by_earnings"],
        "resolved": track["resolved"],
        "hit_rate": track["hit_rate"],
        "by_bias": track["by_bias"],
        "payoff_by_bias": track["payoff_by_bias"],
        "guarded_bear": track["guarded_bear"],
        "by_confidence": track["by_confidence"],
        "calibration": track["calibration"],
        "directional": track["directional"],
        "fair_vs_spy": track["fair"],
        "follows_last_day_move_rate": track["follows_last_day_move_rate"],
        "confidence_cap": conf_cap,
        "base_rates": {"long_run": LONG_RUN, "bear_conf_cap": BEAR_CONF_CAP, "bear_guard_check": BEAR_GUARD_CHECK},
    }
    print(f"[Track] resolved={track['resolved']} hit_rate={track['hit_rate']} directional={track['directional']} "
          f"follows_last_day={track['follows_last_day_move_rate']} confidence_cap={conf_cap}")
    print(f"[Track] fair_vs_spy={track['fair']}")

    # Desk view (v4.11), the numbers a risk desk asks for first, fed to the prompts: the paper book still open
    # from earlier calls, which names are really the same trade, and where the AI's return per call came from.
    sectors_map = watchlist_cfg.get("sectors", {})
    book_params = {
        "risk_pct": float(params.get("risk_per_trade_pct", 1.0)),
        "max_pos_pct": float(params.get("max_position_pct", 15)),
        "sector_cap_pct": float(params.get("sector_concentration_pct", 40)),
    }
    # v4.56: the VIX (market fear gauge) for the review and the dashboard; optional, never fails the run
    vix = None
    try:
        def _vix():
            df = yf.download("^VIX", period="1y", interval="1d", auto_adjust=False, progress=False, threads=False, timeout=15)
            col = df["Close"]
            if hasattr(col, "columns"):
                col = col.iloc[:, 0]
            return vix_snapshot(col.dropna().tolist())
        _done, vix = run_with_budget(_vix, 45, "VIX")
        print(f"  [VIX] {vix}")
    except Exception as e:
        print(f"  [Warning] VIX failed ({e})")
    desk_rets = desk_returns(win_prices, list(dict.fromkeys(tickers_default + [r["ticker"] for r in open_calls(win_records, expected_asof)] + ["SPY"])), 60)
    open_book = desk_book([{"ticker": r["ticker"], "bias": r["bias"], "close": r["entry_close"], "atr14": r.get("atr14"),
                            "sector": sectors_map.get(r["ticker"])} for r in open_calls(win_records, expected_asof)],
                          desk_rets, tranches=int(params.get("portfolio_tranches", 3)), **book_params)
    book_risk = {
        "open_book": open_book,
        "concentration": concentration(desk_rets, tickers_core),
        "attribution": attribution(win_records),
    }
    print(f"[Desk] open_book={ {k: v for k, v in (open_book or {}).items() if k != 'positions'} } "
          f"attribution={book_risk['attribution']}")

    # Rules baseline tested on the downloaded history (3-day horizon), so the AI and the dashboard know
    # how much the yardstick itself is worth instead of waiting weeks for live results.
    bt_summary, bt_trades = None, []
    try:
        # the watchlist only: screener names change daily and would make the yardstick drift
        frames_core = {s: f for s, f in frames_bt.items() if s in set(tickers_core) | set(benchmarks)}
        bt_summary, bt_trades = backtest_rules(frames_core, horizon=3)
        if bt_summary:
            print(f"[Backtest] rules 3d {bt_summary['period']}: {bt_summary['rules']} vs always-bull {bt_summary['always_bull_same_days']}")
    except Exception as e:
        step_warning("Rules backtest", e)
    bt_compact = None
    if bt_summary:
        bt_compact = {k: bt_summary[k] for k in ("horizon_days", "period", "rules", "always_bull_same_days", "by_bias", "robustness", "uncertainty")}

    # Same test on a fixed list of large caps chosen without looking at returns: the watchlist itself was
    # picked by hand (with hindsight), so its backtest flatters any trend rule.
    universe_cfg = watchlist_cfg.get("backtest_universe") or {}
    universe = None
    if universe_cfg and os.getenv("BACKTEST_UNIVERSE", "true").lower() != "false" and "SPY" in frames_bt:
        try:
            log_phase(f"Universe backtest: downloading {len(universe_cfg)} large caps (limit {UNIVERSE_BUDGET_SECONDS}s)...")
            done, frames_uni = run_with_budget(lambda: download_frames([s for s in universe_cfg if s != "SPY"], expected_asof),
                                               UNIVERSE_BUDGET_SECONDS, "universe download")
            frames_uni = dict(frames_uni or {})
            frames_uni["SPY"] = frames_bt["SPY"]
            u_sum, u_trades = backtest_rules(frames_uni, horizon=3) if len(frames_uni) > 20 else (None, [])
            if u_sum:
                universe = {"frames": frames_uni, "summary": u_sum, "trades": u_trades, "sectors": universe_cfg}
                track_summary["base_rates"]["recent_universe"] = {
                    "period": u_sum["period"],
                    "p_up_3d": u_sum["always_bull_all_days"]["dir_rate"],
                    "rules_bull": u_sum["by_bias"].get("bull"),
                }
                print(f"[Backtest-Universe] {len(frames_uni) - 1} tickers: rules {u_sum['rules']} vs always-bull {u_sum['always_bull_same_days']}")
        except Exception as e:
            step_warning("Universe backtest", e)
    uni_compact = None
    if universe:
        us = universe["summary"]
        uni_compact = {"tickers": len(us["by_ticker"]), **{k: us[k] for k in ("period", "rules", "always_bull_same_days", "robustness", "uncertainty")}}

    # Per-request limit: a hung call raises, and call_gemini_with_fallback moves on to the next model.
    client = genai.Client(api_key=api_key, http_options=types.HttpOptions(timeout=GEMINI_TIMEOUT_MS))
    log_phase(f"Phase AI: Gemini (timeout {GEMINI_TIMEOUT_MS // 1000}s per request)...")
    prev_rev = prev_analysis.get("market_review", {})
    meta_status = "ok"
    macro_calls_used = 0
    micro_calls_used = 0
    models_used = []
    search_used_in_macro = False
    
    print(f"\n[M4] Running Macro Phase ({MAX_MACRO_CALLS} Request, Fallback Chain={models_chain}, Initial Search={use_search_env})...")
    macro_out = {
        "macro_md": prev_rev.get("macro_md", "ไม่มีข้อมูล"),
        "analyst_md": prev_rev.get("analyst_md", "ไม่มีข้อมูล"),
        "critic_md": prev_rev.get("critic_md", "ไม่มีข้อมูล"),
        "risk_md": prev_rev.get("risk_md", "ไม่มีข้อมูล"),
        "search_grounding": False
    }

    try:
        benchmark_snap = {b: metrics_by_ticker.get(b) for b in benchmarks if b in metrics_by_ticker}
        sector_moves = {}
        for sym in tickers_default:
            sec = watchlist_cfg.get("sectors", {}).get(sym, "Other")
            m = metrics_by_ticker.get(sym, {})
            if m.get("status") == "ok":
                sector_moves.setdefault(sec, []).append({"ticker": sym, "pct_change": m["pct_change"], "move_atr": m["move_atr"]})

        macro_payload = {
            "asof": expected_asof,
            "benchmarks": benchmark_snap,
            "sector_moves": sector_moves,
            "risk_params": {
                "risk_per_trade_pct": params.get("risk_per_trade_pct", 1.0),
                "max_position_pct": params.get("max_position_pct", 15),
                "sector_concentration_pct": params.get("sector_concentration_pct", 40),
            },
            # v4.30: neutral means "no edge, stand aside", not "the price will not move", so its band
            # result is reported apart from the directional hits and misses.
            "decided_today_count": {
                "directional_hit": sum(1 for x in decided_today if x["outcome"] == "hit" and x.get("bias") in ("bull", "bear")),
                "directional_miss": sum(1 for x in decided_today if x["outcome"] == "miss" and x.get("bias") in ("bull", "bear")),
                "neutral": sum(1 for x in decided_today if x.get("bias") == "neutral" and x["outcome"] in ("hit", "miss")),
                "neutral_moved_out_of_band": sum(1 for x in decided_today if x.get("bias") == "neutral" and x["outcome"] == "miss"),
                "n_a": sum(1 for x in decided_today if x["outcome"] == "n/a"),
            },
            "yesterday_summary": yesterday_summary,
            "active_rules": active_rules,
            "track_record": track_summary,
            "book_risk": book_risk,
            "vix": vix,
            "market_headlines": market_headlines(events_by_ticker, benchmarks),
            "rules_backtest_3d": bt_compact,
            "rules_backtest_universe_3d": uni_compact,
            "long_history_research": research_context(load_json(RESEARCH_PATH, None)),
            "upcoming_earnings": sorted(
                [{"ticker": s, "date": e["earnings_date"], "trading_days": e["trading_days_to_earnings"]}
                 for s, e in events_by_ticker.items()
                 if s in tickers_default and e.get("earnings_date") and (e.get("trading_days_to_earnings") or 0) <= 10],
                key=lambda x: x["date"],
            ),
        }

        search_prompt_add = (" อ้างอิงข่าวได้เฉพาะจาก market_headlines ที่ให้มา (เป็นแค่พาดหัว อาจเป็นบทความโฆษณาหรือความเห็น ห้ามแต่งรายละเอียดเพิ่ม)"
                             " และระบุหุ้นใน upcoming_earnings ที่จะประกาศงบเร็วๆ นี้ใน risk_md") if not use_search_env else ""
        
        macro_sys = f"""
คุณคือทีม 4 เอเจนต์ภาพรวม (Macro Sentinel, Lead Analyst, Critic และ Portfolio Risk Manager) (PROMPT_VERSION={PROMPT_VERSION}-Macro1)
หน้าที่: สรุปภาพรวมเศรษฐกิจมหภาคสหรัฐฯ ณ วันที่ {expected_asof} และวิเคราะห์พอร์ต {len(tickers_default)} ตัว{search_prompt_add}

ข้อจำกัด:
- `macro_md`: ภาษาไทย ไม่เกิน 150 คำ แยกหัวข้อ **ข้อเท็จจริง** และ **การตีความ**
  {SEASON_RULE} ถ้าพาดหัวข่าวพูดถึงเรื่องพวกนี้ ให้บอกว่าข่าวพูดถึงได้ แต่ห้ามใช้หนุนมุมมองตลาด
- `analyst_md`: ภาษาไทย ไม่เกิน 100 คำ สรุปธีมการถกเถียงภาพรวมระหว่างฝั่ง Bull และ Skeptic วันนี้
- `critic_md`: ภาษาไทย ไม่เกิน 120 คำ สรุปผลตัดสินวันนี้ (hit/miss/n/a) จุดบอด และการบังคับใช้กฎ `[R...]`
  นับ hit/miss จาก decided_today_count.directional_* เท่านั้น neutral แปลว่า "ไม่มี edge จึงยืนดู" ไม่ใช่การทายว่าราคาจะไม่ขยับ
  ห้ามนับ neutral ที่ราคาออกนอกกรอบเป็นความผิดพลาด และห้ามแนะนำให้เปลี่ยน neutral เป็น bull/bear เพื่อเพิ่ม hit (bear ที่ไม่มีฐานสถิติขาดทุนรวม ดู payoff_by_bias)
  ต้องอ้างอิง `track_record` ตามตัวเลขจริง: เทียบ directional.ai_rate กับ always_bull_rate และ quant_rate (ถ้ามี),
  และเทียบ fair_vs_spy (avg_excess_pct = ผลตอบแทนเฉลี่ยต่อ call ที่เกิน SPY, beat_spy_rate) ของ ai กับ always_bull และ quant,
  ระบุว่า confidence สอดคล้องกับผลจริงหรือไม่ (by_confidence) และถ้า follows_last_day_move_rate สูง ให้เตือนเรื่องการไล่ตามแท่งเทียนวันล่าสุด
  ถ้ามี rules_backtest_3d ให้เทียบสั้นๆ ว่ากฎพื้นฐานย้อนหลังชนะ always-bull หรือไม่ และเทียบกับ rules_backtest_universe_3d (หุ้นใหญ่ที่ไม่ได้เลือกจากผลย้อนหลัง)
  ดู track_record.uncertainty: ถ้า verdict = "unclear" (ช่วงความเชื่อมั่น 95% คร่อม 0) ต้องเขียนว่ายังแยกฝีมือออกจากดวงไม่ได้ ห้ามสรุปว่า AI ชนะหรือแพ้
  ถ้า track_record.by_earnings มีทั้ง in_window และ outside ให้เทียบสั้นๆ ว่า call ที่มีงบในช่วงถือแม่นกว่าหรือแย่กว่า
  ถ้ามี long_history_research: ใช้เป็นบริบทระดับตลาดเท่านั้น (ไม่ใช่สัญญาณรายหุ้น) อ้างได้เฉพาะ survived ว่ามีหลักฐาน
  weakened และ holdout_only_unconfirmed ต้องบอกว่ายังแยกจากดวงไม่ได้ และห้ามอ้าง pattern ที่ failed หรือไม่อยู่ในรายการว่าได้ผล
  ถ้ามี book_risk.attribution: บอกว่าผลตอบแทนต่อ call มาจากทิศตลาด (market_direction_pct) หรือการเลือกหุ้น (stock_selection_pct) เท่าไร
  ถ้า market_share สูงกว่า 0.5 ต้องเขียนว่าผลงานส่วนใหญ่มาจากการเดาทิศตลาด ไม่ใช่การเลือกหุ้น
- `risk_md`: ภาษาไทย ไม่เกิน 120 คำ ในฐานะ Portfolio Risk Manager อ้างตัวเลขจริงจาก book_risk:
  open_book = พอร์ตจำลองที่ยังเปิดอยู่จาก call ก่อนหน้า (n_long/n_short, net_pct, beta_net_pct = net ที่ถ่วงด้วย beta ต่อ SPY,
  var95_1d_pct = ขาดทุนวันแย่ 1 ใน 20 วัน, effective_bets = จำนวนเดิมพันที่อิสระจริงหลังหัก correlation)
  บอกว่าพอร์ตเป็นการเดิมพันทิศตลาดหรือการเลือกหุ้น (|beta_net_pct| เกิน 50 = เดิมพันทิศตลาด), ระบุกลุ่มหุ้นที่เคลื่อนไหวเหมือนกัน
  จาก concentration.most_correlated และความเสี่ยงกระจุกตัวรายเซกเตอร์ ถ้า open_book เป็น null ให้บอกว่าไม่มีสถานะเปิดค้าง

ตอบเป็น JSON ล้วน:
{{
  "macro_md": "...",
  "analyst_md": "...",
  "critic_md": "...",
  "risk_md": "..."
}}
"""
        log_phase("Macro call (1 request)...")
        m_json, used_mdl, final_search_state = call_gemini_with_fallback(
            client,
            models_chain,
            json.dumps(macro_payload, ensure_ascii=False),
            macro_sys,
            allow_search=use_search_env,
            json_schema=MACRO_SCHEMA,
        )
        for k in ("macro_md", "analyst_md", "critic_md", "risk_md"):
            if m_json.get(k):
                macro_out[k] = m_json[k]
        macro_out["search_grounding"] = final_search_state
        search_used_in_macro = final_search_state
        macro_calls_used = 1
        models_used.append(used_mdl)
        print(f"  [Macro 1/1] Completed using model '{used_mdl}', search_grounding={final_search_state}.")
    except Exception as e:
        print(f"  [Warning] Macro 1/1 failed across all models: {e}")
        meta_status = "partial"

    final_tickers = {}
    new_history_entries = []

    valid_symbols = []
    for sym in tickers_default:
        m = metrics_by_ticker.get(sym, {})
        if m.get("status") == "ok":
            valid_symbols.append(sym)

    all_hist = [r for recs in hist_by_ym.values() for r in recs]
    recent_by_ticker = {s: ticker_recent(all_hist, s, expected_asof) for s in valid_symbols}
    cap_note = f" — เพดาน confidence ตอนนี้คือ {conf_cap}" if conf_cap else ""
    batches = chunk_list(valid_symbols, MAX_MICRO_CALLS)
    evidence_items = (load_json(EVIDENCE_PATH, None) or {}).get("items") or []
    print(f"\n[M4] Running Micro Phase ({len(batches)} Batches covering {len(valid_symbols)} valid tickers, sleep={SLEEP_SECONDS}s)...")

    for b_idx, batch_syms in enumerate(batches, start=1):
        log_phase(f"Micro batch {b_idx}/{len(batches)}: {batch_syms}")
        print(f"  [Micro Batch {b_idx}/{len(batches)}] Tickers: {batch_syms} (waiting {SLEEP_SECONDS}s for 5 RPM limit)...")
        time.sleep(SLEEP_SECONDS)

        try:
            batch_metrics = {}
            for sym in batch_syms:
                m = metrics_by_ticker[sym]
                batch_metrics[sym] = {
                    "sector": watchlist_cfg.get("sectors", {}).get(sym, "Unknown"),
                    "close": m["close"],
                    "pct_change": m["pct_change"],
                    "sma20": m["sma20"],
                    "sma50": m["sma50"],
                    "rsi14": m["rsi14"],
                    "atr14": m["atr14"],
                    "move_atr": m["move_atr"],
                    "vol_ratio_20d": m["vol_ratio_20d"],
                    "support": m["support"],
                    "resistance": m["resistance"],
                    "bull_invalidation": m["bull_invalidation"],
                    "bear_invalidation": m["bear_invalidation"],
                    "analysis_mode": m["analysis_mode"],
                    "yesterday": yesterday_summary.get(sym),
                    "features": m.get("features"),
                    "quant_signal": m.get("quant"),
                    "state_base_rate": m.get("state_base"),
                    "ticker_track_record": ticker_record(track["by_ticker"].get(sym)),
                    "ticker_recent": recent_by_ticker.get(sym),
                    "events": events_by_ticker.get(sym),
                    "beta_60d": (lambda b: round(b, 2) if b is not None else None)(desk_beta(desk_rets, sym)),
                    "moves_with": moves_with(desk_rets, sym, tickers_default),
                }
                if sym in screen_by:
                    batch_metrics[sym]["from_screener"] = {k: screen_by[sym].get(k) for k in ("mom_12_1", "mom_pct", "vol_1y")}

            micro_payload = {
                "asof": expected_asof,
                "macro_summary": macro_out["macro_md"][:450],
                "tickers": batch_metrics,
                "active_rules": active_rules,
                "track_record": track_summary,
                "book_risk": {
                    "open_book": {k: v for k, v in (open_book or {}).items() if k != "positions"} or None,
                    "attribution": book_risk["attribution"],
                },
            }
            
            micro_search_prompt_add = " ห้ามค้นหาข่าวใหม่ ใช้เฉพาะข้อมูลที่ส่งให้ (ราคา, Technical, Sector และ tickers[SYM].events)" if not search_used_in_macro else " ใช้ Google Search ค้นหาข่าวล่าสุดเฉพาะเจาะจงของหุ้นแต่ละตัวประกอบการตัดสินใจ"
            
            micro_sys = f"""
คุณคือ Quant Analyst (Bull vs Skeptic) วิเคราะห์หุ้นชุด {batch_syms} ณ วันที่ {expected_asof} (PROMPT_VERSION={PROMPT_VERSION}-MicroBatch{b_idx})
หน้าที่:{micro_search_prompt_add}

กฎเหล็ก:
1. ห้ามเดาตัวเลข levels เอง ให้ใช้ค่าจาก tickers[SYM] เท่านั้น:
   - ถ้า bias="bull": invalidation = bull_invalidation
   - ถ้า bias="bear": invalidation = bear_invalidation
   - ถ้า bias="neutral": invalidation = null
2. บังคับใช้กฎใน active_rules และอ้างอิงรหัสกฎเช่น [R001] หากเข้าเงื่อนไข
3. ห้ามใช้ทิศทางของแท่งเทียนวันล่าสุด (ret_1d / pct_change) เป็นเหตุผลหลักของ bias
   ให้พิจารณาหลายกรอบเวลา: trend_regime, ret_5d, ret_20d, ret_60d, rs_20d_vs_spy, dist_sma*_atr, above_sma200, bb_pctb, macd_hist_atr
   (ถ้า track_record.follows_last_day_move_rate สูง แปลว่าที่ผ่านมาคุณไล่ตามแท่งล่าสุดมากเกินไป)
4. quant_signal คือ baseline แบบกฎตายตัว ถ้าคุณเลือก bias ต่างจาก quant_signal.bias ต้องมีเหตุผลข้อแรกใน reasons อธิบายว่าทำไม
   {EVIDENCE_RULE}
5. confidence ต้องสะท้อนผลจริงใน track_record (รวม fair_vs_spy ที่วัดว่าชนะ SPY หรือไม่) และ ticker_track_record ไม่ใช่ความรู้สึก
   track_record.calibration = call ในอดีตที่ confidence ระดับนั้นทายทิศถูกจริงกี่ % (calibrated ปรับตามจำนวนวันแล้ว) ถ้าระดับสูงไม่ได้ถูกบ่อยกว่าระดับต่ำ อย่าให้ confidence สูง
   ticker_track_record ที่ too_small=true (n น้อยกว่า 20) ช่วงความเชื่อมั่น ci95 กว้างมาก ห้ามใช้เป็นเหตุผลเพิ่ม confidence หรืออ้างเป็นหลักฐานใน reasons
   ticker_recent = call ล่าสุดของคุณกับหุ้นตัวนี้ที่รู้ผลแล้ว (last) และที่ยังรอผล (open_calls) ถ้า miss_streak.n ตั้งแต่ 3 (ทายทิศเดิมพลาดติดกัน)
   ห้ามทายทิศเดิมซ้ำด้วยเหตุผลชุดเดิม ต้องมีหลักฐานใหม่ที่ต่างจากครั้งก่อนเป็นข้อแรกของ reasons ไม่อย่างนั้นเลือก neutral หรือ confidence ไม่เกิน 55
   และไม่ต้องกลับทิศเพื่อแก้เกม การพลาดติดกันไม่ได้แปลว่าครั้งหน้าฝั่งตรงข้ามจะถูก
   ถ้าสัญญาณขัดแย้งกัน ให้เลือก neutral หรือ confidence ต่ำ (50-60){cap_note}
   from_screener = หุ้นที่ระบบคัดเข้ามาวันนี้เพราะโมเมนตัม 12-1 เดือนสูง (ไม่ได้อยู่ใน watchlist) ไม่ใช่เหตุผลให้ทาย bull:
   โมเมนตัมเป็นผลระยะ 3-12 เดือน ไม่ได้บอกทิศ 3 วัน ให้วิเคราะห์ด้วยหลักฐานชุดเดียวกับตัวอื่น
6. reasons = หลักฐานที่ "สนับสนุน" bias ที่เลือก (2-3 ข้อ), risks = หลักฐานที่ "ค้าน" bias นั้น (1-2 ข้อ) อ้างตัวเลขจาก tickers[SYM] เสมอ
7. events: earnings_date / trading_days_to_earnings = วันประกาศงบครั้งถัดไป ถ้าอยู่ภายใน horizon ที่เลือก ราคาอาจกระโดดได้ทั้งสองทาง
   ให้เลือก neutral หรือ confidence ไม่เกิน {EARNINGS_CONF_CAP} (ระบบจะจำกัดให้อัตโนมัติอยู่แล้ว) และระบุใน risks
   events.reported_today = งบออกก่อนตลาดเปิดวันนี้แล้ว ราคาปิดสะท้อนข่าวไปแล้ว ไม่ใช่ความเสี่ยงที่รออยู่
   events.report_time = บริษัทนี้มักประกาศก่อนตลาดเปิด (before_open) หรือหลังตลาดปิด (after_close) ถ้า after_close และ trading_days_to_earnings เท่ากับ horizon พอดี ราคายังไม่ทันรับข่าวงบใน horizon นี้
   events.headlines เป็นแค่พาดหัวข่าว (บางข่าวเป็นบทความความเห็น/โฆษณา) ใช้เป็นบริบทหรือ catalyst ได้ แต่ห้ามแต่งรายละเอียดที่ไม่มีในพาดหัว และห้ามใช้ข่าวเป็นเหตุผลเดียวของ bias
   events.earnings_moves = ราคาขยับวันแรกหลังงบ n ครั้งล่าสุด (avg_abs_move_pct) เทียบวันปกติ (typical_day_pct) ถ้างบอยู่ใน horizon ใช้ขนาดนี้ประเมินความเสี่ยงใน risks
8. book_risk.open_book คือพอร์ตจำลองที่ยังเปิดอยู่ และ book_risk.attribution บอกว่าผลงานที่ผ่านมามาจากทิศตลาดหรือการเลือกหุ้น
   ถ้า open_book.beta_net_pct เกิน ±50 อยู่แล้ว call ทิศเดียวกันกับหุ้น beta_60d สูงคือการเพิ่มเดิมพันทิศตลาดเดิม
   ต้องมีหลักฐานเฉพาะตัวหุ้น (เช่น งบหรือแนวทางที่เพิ่งประกาศใน events) ไม่ใช่แค่ทิศตลาดหรือแรงส่งของราคา ถ้าไม่มีให้ลด confidence หรือเลือก neutral
   tickers[SYM].moves_with = หุ้นที่เคลื่อนไหวแทบเหมือนกัน (correlation ≥ 0.8) ถ้าให้ทิศเดียวกันทั้งกลุ่ม ถือเป็นเดิมพันเดียว อย่านับเป็นหลักฐานซ้ำ
9. มองจากภายนอกก่อน (outside view, Tetlock/Kahneman): เริ่มจาก track_record.base_rates ก่อนดูรายละเอียดหุ้น
   ระยะยาว 2012-2026 หุ้นขึ้นใน 3 วันราว 54% ETF ราว 58% และ call bear ของกฎทายถูกแค่ 43-47% แม้หุ้นอยู่ใต้ SMA200
   ดังนั้น bear ต้องมีเหตุเฉพาะตัวที่ชัด (งบ/แนวทางแย่, ข่าวลบจริงใน events.headlines, หลุดแนวรับพร้อมวอลุ่ม) ไม่ใช่แค่เทรนด์ลงหรือตลาดลง
   ถ้าไม่มีให้เลือก neutral ระบบจำกัด confidence ของ bear ไว้ไม่เกิน {BEAR_CONF_CAP}
   และระบบจะเปลี่ยน bear เป็น neutral อัตโนมัติ เว้นแต่ state_base_rate.p_up_3d ทั้งสองช่วงต่ำกว่า 0.5 (ตอนนี้มีแค่ below200/overbought)
   ดังนั้นถ้าเห็นด้านลบในหุ้นแบบนั้น ให้เขียนเป็น risks และเลือก neutral เอง track_record.guarded_bear บอกผลของ bear ที่ถูกเปลี่ยน
   track_record.by_bias มาจากช่วงสั้น ถ้าช่วงนั้นตลาดลง bear จะดูแม่นเกินจริง ห้ามสรุปว่า bear ได้ผลจากตัวเลขนี้
   ทายถูกบ่อยไม่เท่ากับได้เงิน: track_record.payoff_by_bias[bull|bear] ให้ win_rate, avg_win_pct, avg_loss_pct, expectancy_pct (ผลตอบแทนเฉลี่ยต่อ call ตามทิศที่ทาย)
   ถ้าทิศไหน expectancy_pct ติดลบแม้ win_rate เกิน 50% แปลว่าชนะทีละน้อยแพ้ทีละมาก ให้ระวังทิศนั้นเป็นพิเศษ และอย่าอ้าง win_rate เป็นหลักฐาน
   tickers[SYM].state_base_rate = ฐานระยะยาวของหุ้นในสภาพเดียวกัน (เหนือ/ใต้ SMA200 x RSI14 ต่ำ ≤30 / กลาง / สูง ≥70)
   p_up_3d = [2012-2020, 2021-2026] ใช้เป็นจุดเริ่มของความน่าจะเป็น ถ้าทั้งสองช่วง ≥ 0.5 แล้วเลือก bear เหตุผลข้อแรกต้องบอกว่าอะไรต่างจากปกติ
   RSI ≤ 30 ระยะยาวขึ้นใน 3 วันราว 57-58% (สูงกว่าปกติเล็กน้อย) เฉลี่ยเด้งมากกว่าหุ้นอื่นแค่ 0.1-0.2% และชนะแค่ครึ่งหนึ่งของครั้ง ห้ามใช้ oversold เป็นเหตุผลเดียวของ bull ส่วน RSI ≥ 70 เหนือ SMA200 ไม่ใช่สัญญาณขาย (ยังขึ้นราว 51%)
   ถ้า thin = true แปลว่าตัวอย่างน้อย อย่าพึ่งตัวเลขนี้มาก
   ทายตามทิศแท่งวันล่าสุดถูกแค่ 49.9% ทั้งสองช่วง (base_rates.long_run.last_day_follow_hit) ห้ามใช้ทิศแท่งล่าสุดเป็นเหตุผลหลัก
   {SEASON_RULE}
   ห้ามใช้ Santa Rally, ช่วงสิ้นปี, เปลี่ยนเดือน หรือ "ใกล้วันงบ" เป็น reasons หรือ catalyst ของทิศ แม้พาดหัวข่าวจะพูดถึง (ความเสี่ยงที่ราคากระโดดตอนงบออกยังเขียนใน risks ได้)
10. {PROB_RULE}
11. ตอบเป็น JSON ล้วน โดยมี key เป็นชื่อหุ้นทุกตัวใน {batch_syms} (horizon ต้องเป็น 1d, 3d, หรือ 5d):
{{
  "TICKER": {{
    "bias": "bull/bear/neutral",
    "confidence": 60,
    "horizon": "3d",
    "reasons": ["...", "..."],
    "risks": ["..."],
    "catalyst": "ปัจจัยเร่ง...",
    "long_term": {{"view": "...", "zone": "..."}},
    "prob_up": 53
  }}
}}
"""
            batch_ai, used_mdl, final_batch_search = call_gemini_with_fallback(
                client,
                models_chain,
                json.dumps(micro_payload, ensure_ascii=False),
                micro_sys,
                allow_search=search_used_in_macro,
                json_schema=micro_schema(batch_syms),
            )
            micro_calls_used += 1
            if used_mdl not in models_used:
                models_used.append(used_mdl)
            print(f"    -> Batch {b_idx}/{len(batches)} succeeded via '{used_mdl}', search={final_batch_search}.")

            for sym in batch_syms:
                m = metrics_by_ticker[sym]
                t_ai = batch_ai.get(sym) if isinstance(batch_ai, dict) else None
                if not isinstance(t_ai, dict):
                    meta_status = "partial"
                    final_tickers[sym] = {"status": "ไม่มีข้อมูล", "reason": "AI ไม่ได้ส่งผลวิเคราะห์ของหุ้นตัวนี้กลับมาในชุด"}
                    continue

                bias = t_ai.get("bias", "neutral")
                if bias not in ("bull", "bear", "neutral"):
                    bias = "neutral"
                bias_raw = bias
                bias, guard = bear_guard(bias, m.get("state_base"))
                try:
                    conf_raw = int(max(0, min(100, round(float(t_ai.get("confidence", 50))))))
                except (TypeError, ValueError):
                    conf_raw = 50
                conf = min(conf_raw, conf_cap) if conf_cap else conf_raw
                prob_ai, prob_base = read_prob_up(t_ai.get("prob_up")), base_prob_up(m.get("state_base"), sym in funds)
                horizon = t_ai.get("horizon", "3d")
                if horizon not in ("1d", "3d", "5d"):
                    horizon = "3d"
                h_days = int(horizon.replace("d", ""))
                ev = events_by_ticker.get(sym) or {}
                dte = ev.get("trading_days_to_earnings")
                in_window = earnings_in_window(dte, h_days)
                after_window = report_after_window(dte, h_days, ev.get("report_time"))  # v4.80: the price has not seen it by then
                conf = apply_event_cap(conf, dte, h_days)
                conf = apply_bear_cap(conf, bias)
                conf_cal = calibrated_confidence(conf, track) if bias in ("bull", "bear") else None

                close_px = m["close"]
                month = month_range(close_px, m["atr14"], m.get("atr_share_1y"), dte, usual_report_move(ev.get("earnings_moves")))
                sup = m["support"]
                res = m["resistance"]
                if bias == "bull":
                    inv = m["bull_invalidation"]
                    if inv >= close_px:
                        inv = round(close_px - max(0.5, (m["atr14"] or 1.0) * 0.5), 2)
                elif bias == "bear":
                    inv = m["bear_invalidation"]
                    if inv <= close_px:
                        inv = round(close_px + max(0.5, (m["atr14"] or 1.0) * 0.5), 2)
                else:
                    inv = None

                reasons = [str(x) for x in (t_ai.get("reasons") or [])][:3]
                risks = [str(x) for x in (t_ai.get("risks") or [])][:2]
                if in_window and not any("งบ" in r or "earning" in r.lower() for r in risks):
                    risks = risks[:1] + [f"ประกาศงบ {ev['earnings_date']} อยู่ในกรอบ {horizon} — ราคาอาจกระโดดได้ทั้งสองทาง (จำกัด confidence ≤ {EARNINGS_CONF_CAP})"]

                final_tickers[sym] = {
                    "close": close_px,
                    "source": m["source"],
                    "atr14": m["atr14"],
                    "move_atr": m["move_atr"],
                    "analysis_mode": m["analysis_mode"],
                    "last_full_date": m["last_full_date"],
                    "bias": bias,
                    "bias_raw": bias_raw,
                    "guard": guard,
                    "from_screener": sym in screen_by,
                    "confidence": conf,
                    "confidence_raw": conf_raw,
                    "confidence_calibrated": conf_cal,
                    "prob_up_ai": prob_ai,
                    "prob_up_base": prob_base,
                    "month_range": month,
                    "horizon": horizon,
                    "features": m.get("features"),
                    "quant": m.get("quant"),
                    "state_base": m.get("state_base"),
                    "rsi14": m["rsi14"],
                    "pct_change": m["pct_change"],
                    "vol_ratio_20d": m["vol_ratio_20d"],
                    "levels": {"support": sup, "resistance": res, "invalidation": inv},
                    "reasons": reasons,
                    "risks": risks,
                    "catalyst": t_ai.get("catalyst", "ไม่มีข้อมูล"),
                    "long_term": t_ai.get("long_term", {"view": "ไม่มีข้อมูล", "zone": "ไม่มีข้อมูล"}),
                    "search_grounding": final_batch_search,
                    "model": used_mdl,
                    "events": ev or None,
                    "earnings_in_window": in_window,
                    "report_after_window": after_window,
                    "yesterday": yesterday_summary.get(sym, {"call": "", "result": "n/a", "note": "ไม่มีรายการครบกำหนด"}),
                }

                new_history_entries.append({
                    "date": expected_asof,
                    "ticker": sym,
                    "bias": bias,
                    "bias_raw": bias_raw,
                    "guard": guard,
                    "from_screener": sym in screen_by,
                    "confidence": conf,
                    "confidence_raw": conf_raw,
                    "confidence_calibrated": conf_cal,
                    # v4.74: chance of a higher close in 3 days, from the AI and from the base rate known that day
                    "prob_up_ai": prob_ai,
                    "prob_up_base": prob_base,
                    "quant_bias": (m.get("quant") or {}).get("bias"),
                    # v4.84: which tested evidence the reasons cite, so calls can be scored by what they stood on
                    "cites": cited_evidence(final_tickers[sym], evidence_items),
                    "horizon": horizon,
                    "entry_close": close_px,
                    "invalidation": inv,
                    # v4.70: kept so "how often was the level reached" can be scored on calls made from now on
                    "support": sup,
                    "resistance": res,
                    "month_range": month,  # v4.76: scored 20 trading days later, not at target_date
                    "atr14": m["atr14"],
                    "target_date": add_trading_days(expected_asof, h_days, holidays),
                    "earnings_in_window": in_window,
                    "report_after_window": after_window,
                    # v4.69: the average move on past reports, so the 3-day range shown today can be scored later
                    "earnings_move_pct": usual_report_move(ev.get("earnings_moves")) if in_window else None,
                    "headlines_n": len(ev.get("headlines") or []),
                    "repeat_after_misses": (lambda ms: ms["n"] if ms and ms["bias"] == bias else 0)(
                        (recent_by_ticker.get(sym) or {}).get("miss_streak")),
                    "prompt_version": f"{PROMPT_VERSION}-MicroBatch",
                    "model": used_mdl,
                    "config_version": config.get("config_version", 1),
                    "outcome": None,
                    "outcome_close": None,
                    "outcome_date": None,
                })

        except Exception as e:
            print(f"  [Warning] Micro Batch {b_idx}/{len(batches)} failed across all models: {e}")
            meta_status = "partial"
            for sym in batch_syms:
                m = metrics_by_ticker[sym]
                prev_e = prev_analysis.get("tickers", {}).get(sym)
                if prev_e and prev_e.get("status") != "ไม่มีข้อมูล":
                    fallback_entry = prev_e.copy()
                    fallback_entry.pop("month_range", None)  # built on an older close
                    fallback_entry["close"] = m["close"]
                    fallback_entry["source"] = f"Yahoo Finance ({expected_asof} close) [AI Fallback]"
                    final_tickers[sym] = fallback_entry
                else:
                    final_tickers[sym] = {"status": "ไม่มีข้อมูล", "reason": "AI ไม่สามารถสรุปข้อมูลได้ (API Rate Limit หรือเกิดข้อผิดพลาด)"}

    ordered_final_tickers = {sym: final_tickers[sym] for sym in tickers_default if sym in final_tickers}
    # Today's calls as one full-size book (same as the dashboard's Desk View), kept with the run for the record.
    book_risk["today_book"] = desk_book([{"ticker": s, "bias": t.get("bias"), "close": t.get("close"), "atr14": t.get("atr14"),
                                          "sector": sectors_map.get(s)} for s, t in ordered_final_tickers.items()
                                         if t.get("status") != "ไม่มีข้อมูล"], desk_rets, **book_params)

    for ym, p_data in monthly_price_updates.items():
        save_json(f"{DATA_DIR}/prices/prices_{ym}.json", p_data)

    existing_keys = {(x["date"], x["ticker"]) for x in hist_by_ym[ym_cur]}
    for entry in new_history_entries:
        if (entry["date"], entry["ticker"]) not in existing_keys:
            hist_by_ym[ym_cur].append(entry)
            existing_keys.add((entry["date"], entry["ticker"]))

    for ym_key, records in hist_by_ym.items():
        if records:
            save_json(f"{DATA_DIR}/history/history_{ym_key}.json", records)

    save_json(f"{DATA_DIR}/lessons.json", lessons)
    save_json(f"{DATA_DIR}/config.json", config)

    log_phase("Saving history, archive, data index and paper portfolio...")
    try:
        moved = archive_old_months(expected_asof)
        if moved:
            print(f"[Archive] moved to data/archive/: {moved}")
        write_data_index(expected_asof)
    except Exception as e:
        step_warning("Archive/index", e)

    try:
        portfolio_doc = build_portfolio_doc(expected_asof, frames_bt, bt_summary, bt_trades,
                                            watchlist_cfg.get("sectors", {}), params, universe)
        save_json(f"{DATA_DIR}/portfolio.json", portfolio_doc)
        live_ai = (portfolio_doc["live"].get("ai") or {})
        print(f"[Portfolio] live AI {live_ai.get('total_return_pct')}% vs SPY {live_ai.get('benchmark_return_pct')}% | "
              f"backtest rules {(portfolio_doc['backtest'].get('rules') or {}).get('total_return_pct')}% | "
              f"universe rules {((portfolio_doc.get('backtest_universe') or {}).get('rules') or {}).get('total_return_pct')}%")
    except Exception as e:
        step_warning("Paper portfolio", e)

    # Value-investor view (v4.12): the weekly fundamentals (protrade_value.yml) re-priced with today's close,
    # so the margin of safety and the growth the price implies stay current. No network here.
    try:
        fund_doc = load_json(f"{DATA_DIR}/fundamentals.json", None)
        if fund_doc and fund_doc.get("tickers"):
            closes_today = {s: t.get("close") for s, t in ordered_final_tickers.items() if t.get("close")}
            closes_today.update({s: m["close"] for s, m in metrics_by_ticker.items() if m.get("status") == "ok" and s not in closes_today})
            save_json(f"{DATA_DIR}/valuation.json", build_valuation(fund_doc, closes_today, expected_asof))
            print(f"[Value] valuation.json re-priced for {expected_asof} (fundamentals {fund_doc.get('fetched_at')})")
    except Exception as e:
        step_warning("Valuation", e)

    # Forward test (v4.19): fixed rule plans recorded monthly and valued only on later real closes.
    fw_closes = {}
    try:
        fw_stocks = sorted(s for s in (watchlist_cfg.get("backtest_universe") or {}) if s not in FORWARD_ETFS)
        fw_closes = download_adjusted_closes(sorted(set(FORWARD_ETFS) | set(fw_stocks) | {FX_SYMBOL}))
        if "SPY" not in fw_closes:
            raise RuntimeError("no SPY prices for the forward test")
        fw_doc = forward_update(load_json(f"{DATA_DIR}/forward_test.json", None), expected_asof, fw_closes, stocks=fw_stocks)
        fw_doc = dca_update(fw_doc, expected_asof, fw_closes.get(FX_SYMBOL))  # v4.20 monthly-savings plans in baht
        save_json(f"{DATA_DIR}/forward_test.json", fw_doc)
        print("[Forward] " + ", ".join(f"{k} {v['return_pct']}% (vs SPY {v['vs_spy_pct']})" for k, v in fw_doc["summary"].items()))
    except Exception as e:
        step_warning("Forward test", e)

    # Screener (v4.66): Nasdaq-100 + S&P 100 on rules only, no AI. One extra batch of adjusted closes
    # (names the forward test already downloaded are reused); a slow or failed download never stops the run.
    try:
        uni_doc = load_json(f"{DATA_DIR}/screener_universe.json", None)
        if uni_doc and uni_doc.get("tickers"):
            have = dict(fw_closes)
            need = sorted(s for s in set(uni_doc["tickers"]) | {"SPY"} if s not in have)
            log_phase(f"Screener: downloading {len(need)} names (limit {SCREENER_BUDGET_SECONDS}s)...")
            done, got = run_with_budget(lambda: download_adjusted_closes(need), SCREENER_BUDGET_SECONDS, "screener download")
            have.update(got or {})
            sc_doc = build_screener(uni_doc, have, expected_asof, watch=tickers_default)
            save_json(f"{DATA_DIR}/screener.json", sc_doc)
            print(f"[Screener] {sc_doc['priced']}/{sc_doc['count']} priced, missing {sc_doc['missing']}, "
                  f"rule picks {sc_doc['rule']['picks']} (risk_on {sc_doc['rule']['risk_on']})")
    except Exception as e:
        step_warning("Screener", e)

    if macro_calls_used == 0 and micro_calls_used == 0:
        meta_status = "failed"

    active_model_label = ", ".join(models_used) if models_used else primary_model

    analysis_doc = {
        "meta": {
            "asof": expected_asof,
            "generated_at": now_bkk_iso,
            "version": SYSTEM_VERSION,
            "prompt_version": PROMPT_VERSION,
            "config_version": config.get("config_version", 1),
            "model": active_model_label,
            "api_calls": {
                "macro": macro_calls_used,
                "max_macro": MAX_MACRO_CALLS,
                "micro": micro_calls_used,
                "max_micro": MAX_MICRO_CALLS,
            },
            "status": meta_status,
            "warnings": list(STEP_WARNINGS),
            "track_record": track_summary,
            "book_risk": book_risk,
            "vix": vix,
            "screen_adds": screen_adds,
        },
        "market_review": macro_out,
        "tickers": ordered_final_tickers,
    }
    save_json(f"{DATA_DIR}/analysis.json", analysis_doc)

    heartbeat.update({
        "last_checked": now_bkk_iso,
        "expected_asof": expected_asof,
        "last_ok_asof": expected_asof if meta_status != "failed" else heartbeat.get("last_ok_asof"),
        "status": meta_status,
        "warnings": list(STEP_WARNINGS),
        "note": f"Macro {macro_calls_used}/{MAX_MACRO_CALLS} + Micro {micro_calls_used}/{MAX_MICRO_CALLS} ({len(ordered_final_tickers)} tickers, models={active_model_label})",
    })
    save_json(f"{DATA_DIR}/heartbeat.json", heartbeat)
    print(f"\n[Success] ProTrade run completed for {expected_asof} (Macro={macro_calls_used}/{MAX_MACRO_CALLS}, Micro={micro_calls_used}/{MAX_MICRO_CALLS}, status={meta_status}).")

if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        traceback.print_exc()
        lessons_err = load_json(f"{DATA_DIR}/lessons.json", {"rules": [], "last_review": "2026-01-01", "failed_runs": []})
        record_failure(lessons_err, "Runtime", str(exc))
        hb_err = load_json(f"{DATA_DIR}/heartbeat.json", {})
        hb_err.update({
            "last_checked": datetime.now(BKK).isoformat(timespec="seconds"),
            "status": "failed",
            "note": f"Error: {str(exc)[:150]}",
        })
        save_json(f"{DATA_DIR}/heartbeat.json", hb_err)
        sys.exit(1)
