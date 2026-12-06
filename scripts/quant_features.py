"""
ProTrade deterministic analytics (no network, no AI).

- compute_features(): multi-timeframe indicators from a daily OHLCV DataFrame.
- quant_signal():     a simple, transparent rules baseline the AI is measured against.
- compute_track_record(): how past AI calls actually performed, vs. naive baselines.
- confidence_cap():   upper bound on AI confidence derived from that track record.
"""

import math

import numpy as np
import pandas as pd

CONF_BUCKETS = [(0, 59, "<60"), (60, 69, "60-69"), (70, 79, "70-79"), (80, 100, "80+")]


def _f(x, nd=2):
    try:
        x = float(x)
    except (TypeError, ValueError):
        return None
    return round(x, nd) if math.isfinite(x) else None


def trend_regime(close, sma20, sma50):
    if close is None or sma20 is None or sma50 is None:
        return "unknown"
    if close > sma50 and sma20 > sma50:
        return "up"
    if close < sma50 and sma20 < sma50:
        return "down"
    return "mixed"


def compute_features(df, atr14=None):
    """df: daily OHLC(V) indexed by date string, oldest first, last row = as-of day."""
    close = df["Close"].astype(float)
    high = df["High"].astype(float)
    low = df["Low"].astype(float)
    n = len(close)
    last = float(close.iloc[-1])

    def ret(k):
        return _f((last / float(close.iloc[-1 - k]) - 1.0) * 100.0) if n > k else None

    def sma(w):
        return float(close.rolling(w).mean().iloc[-1]) if n >= w else None

    sma20, sma50, sma200 = sma(20), sma(50), sma(200)

    bb_pctb = None
    if n >= 20:
        mid = float(close.rolling(20).mean().iloc[-1])
        sd = float(close.rolling(20).std(ddof=0).iloc[-1])
        if sd > 0:
            bb_pctb = (last - (mid - 2 * sd)) / (4 * sd)

    macd_hist_atr = None
    if n >= 35 and atr14:
        ema12 = close.ewm(span=12, adjust=False).mean()
        ema26 = close.ewm(span=26, adjust=False).mean()
        macd = ema12 - ema26
        signal = macd.ewm(span=9, adjust=False).mean()
        macd_hist_atr = float((macd - signal).iloc[-1]) / atr14

    rvol_20d = None
    if n >= 21:
        lr = np.log(close / close.shift(1)).tail(20)
        rvol_20d = float(lr.std(ddof=1)) * math.sqrt(252) * 100.0

    window = min(n, 252)
    hi = float(high.tail(window).max())
    lo = float(low.tail(window).min())

    def dist_atr(level):
        return _f((last - level) / atr14) if (level is not None and atr14) else None

    return {
        "ret_1d": ret(1),
        "ret_5d": ret(5),
        "ret_20d": ret(20),
        "ret_60d": ret(60),
        "rs_20d_vs_spy": None,  # filled in by the runner once SPY is known
        "sma200": _f(sma200),
        "dist_sma20_atr": dist_atr(sma20),
        "dist_sma50_atr": dist_atr(sma50),
        "dist_sma200_atr": dist_atr(sma200),
        "above_sma200": (last > sma200) if sma200 is not None else None,
        "bb_pctb": _f(bb_pctb),
        "macd_hist_atr": _f(macd_hist_atr),
        "rvol_20d_ann_pct": _f(rvol_20d, 1),
        "pct_from_high": _f((last / hi - 1.0) * 100.0) if hi else None,
        "pct_from_low": _f((last / lo - 1.0) * 100.0) if lo else None,
        "range_days": window,
        "trend_regime": trend_regime(last, sma20, sma50),
    }


def quant_signal(features, rsi14):
    """Transparent rules baseline: follow the 20/50 trend, stand aside at stretched extremes,
    fade extremes when there is no trend. Not advice; it exists so the AI has a yardstick."""
    regime = features.get("trend_regime", "unknown")
    pctb = features.get("bb_pctb")
    if rsi14 is None:
        return {"bias": "neutral", "rule": "insufficient data"}
    if regime == "up":
        if rsi14 >= 75 or (pctb is not None and pctb > 1.05):
            return {"bias": "neutral", "rule": f"uptrend but stretched (RSI {rsi14:.0f})"}
        return {"bias": "bull", "rule": f"uptrend: close & SMA20 above SMA50, RSI {rsi14:.0f}"}
    if regime == "down":
        if rsi14 <= 30 or (pctb is not None and pctb < -0.05):
            return {"bias": "neutral", "rule": f"downtrend but oversold (RSI {rsi14:.0f})"}
        return {"bias": "bear", "rule": f"downtrend: close & SMA20 below SMA50, RSI {rsi14:.0f}"}
    if rsi14 <= 35:
        return {"bias": "bull", "rule": f"no trend, oversold (RSI {rsi14:.0f})"}
    if rsi14 >= 65:
        return {"bias": "bear", "rule": f"no trend, overbought (RSI {rsi14:.0f})"}
    return {"bias": "neutral", "rule": f"no trend, RSI {rsi14:.0f} mid-range"}


def _rate(h, n):
    return round(h / n, 3) if n else None


def _prev_close(prices_all, days_sorted, ticker, d):
    for day in reversed([x for x in days_sorted if x < d]):
        px = prices_all.get(day, {}).get(ticker)
        if px and len(px) >= 2:
            return float(px[1])
    return None


def compute_track_record(records, prices_all):
    """records: history entries (any month). prices_all: {date: {ticker: [open, close]}}."""
    days_sorted = sorted(prices_all.keys())
    resolved = [r for r in records if r.get("outcome") in ("hit", "miss")]

    by_bias, by_conf, by_ticker = {}, {}, {}
    for r in resolved:
        hit = r["outcome"] == "hit"
        for bucket_map, key in (
            (by_bias, r.get("bias", "?")),
            (by_ticker, r.get("ticker", "?")),
            (by_conf, next((lbl for lo, hi, lbl in CONF_BUCKETS if lo <= int(r.get("confidence", 0)) <= hi), "?")),
        ):
            b = bucket_map.setdefault(key, [0, 0])
            b[0] += int(hit)
            b[1] += 1

    # Close-to-close direction on the same calls: AI vs always-bull vs rules baseline.
    n_dir = ai_ok = bull_ok = 0
    q_n = q_ok = 0
    follow_n = follow_yes = 0
    for r in records:
        if r.get("bias") not in ("bull", "bear"):
            continue
        prev = _prev_close(prices_all, days_sorted, r["ticker"], r["date"])
        if prev is not None and r.get("entry_close") is not None and float(r["entry_close"]) != prev:
            follow_n += 1
            follow_yes += int((float(r["entry_close"]) > prev) == (r["bias"] == "bull"))
        if r.get("outcome") not in ("hit", "miss"):
            continue
        tpx = prices_all.get(r.get("target_date"), {}).get(r["ticker"])
        if not tpx or len(tpx) < 2:
            continue
        up = float(tpx[1]) > float(r["entry_close"])
        n_dir += 1
        ai_ok += int((r["bias"] == "bull") == up)
        bull_ok += int(up)
        if r.get("quant_bias") in ("bull", "bear"):
            q_n += 1
            q_ok += int((r["quant_bias"] == "bull") == up)

    hits = sum(1 for r in resolved if r["outcome"] == "hit")
    return {
        "resolved": len(resolved),
        "hit_rate": _rate(hits, len(resolved)),
        "by_bias": {k: {"hits": v[0], "n": v[1], "rate": _rate(*v)} for k, v in by_bias.items()},
        "by_confidence": {k: {"hits": v[0], "n": v[1], "rate": _rate(*v)} for k, v in by_conf.items()},
        "by_ticker": {k: {"hits": v[0], "n": v[1], "rate": _rate(*v)} for k, v in by_ticker.items()},
        "directional": {
            "n": n_dir,
            "ai_rate": _rate(ai_ok, n_dir),
            "always_bull_rate": _rate(bull_ok, n_dir),
            "quant_n": q_n,
            "quant_rate": _rate(q_ok, q_n),
        },
        "follows_last_day_move_rate": _rate(follow_yes, follow_n),
    }


def confidence_cap(track, min_n=20):
    """Once there is enough evidence, AI confidence may not exceed its directional hit rate + 15pp."""
    d = (track or {}).get("directional", {})
    if not d.get("n") or d["n"] < min_n or d.get("ai_rate") is None:
        return None
    return int(max(55, min(90, round(d["ai_rate"] * 100) + 15)))
