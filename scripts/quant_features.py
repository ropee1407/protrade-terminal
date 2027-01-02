"""
ProTrade deterministic analytics (no network, no AI).

- compute_features(): multi-timeframe indicators from a daily OHLCV DataFrame.
- quant_signal():     a simple, transparent rules baseline the AI is measured against.
- compute_track_record(): how past AI calls actually performed, vs. naive baselines.
- confidence_cap():   upper bound on AI confidence derived from that track record.
- calibrated_confidence(): what past calls at the same confidence level actually hit.
- LONG_RUN / apply_bear_cap(): the outside view (long-run base rates) and the cap it implies for bear calls.
"""

import math
import re

import numpy as np
import pandas as pd

CONF_BUCKETS = [(0, 59, "<60"), (60, 69, "60-69"), (70, 79, "70-79"), (80, 100, "80+")]
CALIBRATION_PRIOR_DAYS = 10  # shrink a level's hit rate toward the overall rate as if it had 10 more days of calls
CALIBRATION_MIN_N = 20       # no calibrated figure before this many directional calls are resolved
TICKER_MIN_N = 20            # a per-ticker record below this is too small to lean on

# Outside view, from scripts/base_rate_study.py (49 large US names + the watchlist ETFs, daily, 3-day
# close-to-close, split 2012-2020 / 2021-2026, run 2026-12-17). Both halves agree:
#  - stocks rose over 3 days ~54% of the time, ETFs ~58% (the market drifts up);
#  - "bear" rule calls were right only 43-47% and lost money even below the 200-day average,
#    while "bull" rule calls were right 53-56% and beat SPY slightly.
# A bear call therefore starts below a coin flip; confidence above BEAR_CONF_CAP is not supported.
LONG_RUN = {
    "source": "scripts/base_rate_study.py, 2012-2026, 49 tickers, 3-day horizon",
    "p_up_3d_stocks": 0.544,
    "p_up_3d_etfs": 0.584,
    "rules_bull_hit": [0.531, 0.555],
    "rules_bear_hit": [0.427, 0.461],
    "bear_below_sma200_hit": [0.43, 0.473],
    # v4.21: calling the next 3 days in the direction of the last day's move was a coin flip in both halves.
    "last_day_follow_hit": [0.499, 0.499],
}
BEAR_CONF_CAP = 55
# v4.32: bear_guard replayed on the 90 stored AI bear calls (2026-11-25..12-16), states rebuilt from yfinance closes.
BEAR_GUARD_CHECK = {"calls": 90, "guarded": 89, "guarded_win_rate": 0.607, "guarded_expectancy_pct": -0.58,
                    "guarded_avg_win_pct": 3.55, "guarded_avg_loss_pct": 6.96, "asof": "2026-12-19"}

# v4.21 per-state outside view (stocks only, Wilder RSI14, 3-day close-to-close, [2012-2020, 2021-2026]). Read: "stocks in this
# state rose over the next 3 days this often". v4.78: from 165 stocks instead of 44 (scripts/new_names_study.py, try #20). On 121
# stocks the first table had never seen, three of the four big states were within 3 points; oversold below the 200-day average was
# not (62% became 57%). Overbought is not a sell signal above it; below it stocks rose under half the time on the new names too.
STATE_BASE_RATES = {
    "above200/oversold":   {"p_up_3d": [0.576, 0.571], "excess_vs_spy_pct": [0.321, 0.251], "n": [982, 851]},
    "above200/mid":        {"p_up_3d": [0.553, 0.531], "excess_vs_spy_pct": [0.094, 0.055], "n": [192840, 137876]},
    "above200/overbought": {"p_up_3d": [0.510, 0.516], "excess_vs_spy_pct": [0.012, 0.141], "n": [26714, 18231]},
    "below200/oversold":   {"p_up_3d": [0.572, 0.578], "excess_vs_spy_pct": [0.246, 0.292], "n": [6623, 6520]},
    "below200/mid":        {"p_up_3d": [0.553, 0.523], "excess_vs_spy_pct": [0.107, 0.065], "n": [71940, 75147]},
    "below200/overbought": {"p_up_3d": [0.466, 0.437], "excess_vs_spy_pct": [-0.512, -0.028], "n": [440, 499]},
}
STATE_STOCKS = 165
STATE_MIN_N = 500  # below this in either half the state rate is shown but flagged thin


def market_state(dist_sma200_atr, rsi14):
    """'above200|below200' / 'oversold|mid|overbought' (RSI14 <=30 / >=70), or None without 200 days."""
    if dist_sma200_atr is None or rsi14 is None:
        return None
    trend = "above200" if dist_sma200_atr > 0 else "below200"
    zone = "oversold" if rsi14 <= 30 else "overbought" if rsi14 >= 70 else "mid"
    return f"{trend}/{zone}"


def state_base_rate(features, rsi14):
    """The long-run 3-day base rate for the ticker's current state, for the AI and the ticker card."""
    key = market_state((features or {}).get("dist_sma200_atr"), rsi14)
    if key not in STATE_BASE_RATES:
        return None
    row = STATE_BASE_RATES[key]
    return {"state": key, **row, "stocks": STATE_STOCKS, "thin": min(row["n"]) < STATE_MIN_N}


def atr_share_1y(df):
    """1-year average of ATR14/close (needs ~214 days), the "normal" volatility the next month drifts back to."""
    prev = df["Close"].shift()
    tr = pd.concat([df["High"] - df["Low"], (df["High"] - prev).abs(), (df["Low"] - prev).abs()], axis=1).max(axis=1)
    share = tr.ewm(alpha=1 / 14, adjust=False, min_periods=14).mean() / df["Close"]
    v = share.rolling(252, min_periods=200).mean().iloc[-1]
    return float(v) if v == v and v > 0 else None


MONTH_DAYS, MONTH_Q = 20, (-0.691, 0.940)  # fitted on 2012-2020; held 82% on 2000-2011 and 77% on 2021-2026


def month_range(close, atr14, share_1y, days_to_report=None, report_move=None):
    """[low, high] that should hold the close 20 trading days out 8 times in 10, or None (scripts/month_range_study.py, model C):
    today's ATR and its 1-year average, plus the usual report move (%) when a report falls inside the month."""
    if not close or not atr14 or not share_1y or min(close, atr14, share_1y) <= 0:
        return None
    w = math.sqrt(MONTH_DAYS * ((atr14 / close) ** 2 + share_1y ** 2) / 2)
    if days_to_report is not None and 0 <= days_to_report <= MONTH_DAYS and report_move:
        w = math.hypot(w, report_move / 100)
    return [round(close * math.exp(q * w), 2) for q in MONTH_Q]


def read_prob_up(v):
    """The AI's chance (0-100) that the close is higher 3 trading days out, or None when the answer is unusable.
    A value between 0 and 1 is ambiguous (0.55 or 0.55%?), so it is dropped, not guessed."""
    if isinstance(v, bool):
        return None
    try:
        p = float(v)
    except (TypeError, ValueError):
        return None
    return int(round(p)) if p == 0 or 1 <= p <= 100 else None


def base_prob_up(state_base, is_fund):
    """The number the AI has to beat, in %: funds rose in 58% of 3-day windows; a stock gets its state's rate
    (mean of both halves), or the all-stock rate when it has no state. Fixed on the call day, never refitted."""
    p = (state_base or {}).get("p_up_3d") or []
    if is_fund:
        return round(LONG_RUN["p_up_3d_etfs"] * 100, 2)
    return round(sum(p) / len(p) * 100, 2) if p else round(LONG_RUN["p_up_3d_stocks"] * 100, 2)


def apply_bear_cap(conf, bias, cap=BEAR_CONF_CAP):
    """Bear calls start below 50% in the long run, so their confidence is held at or under the cap."""
    return min(conf, cap) if bias == "bear" else conf


def vix_snapshot(closes):
    """Level of the VIX against its own last year: closes is a list of daily closes, oldest first.
    Bands follow the usual reading: under 15 calm, 15-20 normal, 20-30 elevated, 30+ stress."""
    c = [float(x) for x in (closes or []) if x is not None and x == x]
    if len(c) < 20:
        return None
    last, year = c[-1], c[-252:]
    band = "calm" if last < 15 else "normal" if last < 20 else "elevated" if last < 30 else "stress"
    return {"close": round(last, 2), "chg_1d_pct": round((last / c[-2] - 1) * 100, 2) if c[-2] else None,
            "pct_rank_1y": round(sum(1 for x in year if x < last) / len(year), 3),
            "avg_1y": round(sum(year) / len(year), 2), "high_1y": round(max(year), 2), "band": band}


def bear_guard(bias, state_base):
    """A 3-day bear call stays bear only when the stock's state fell more often than it rose in BOTH halves
    of the 15-year study (STATE_BASE_RATES p_up_3d max < 0.5; today only below200/overbought). Otherwise it
    becomes neutral, including when there is no state (fewer than 200 days, or an ETF: stocks rose 54% and
    ETFs 58% of 3-day windows overall). v4.29 let any thin state through, which allowed a bear in
    above200/oversold (58-63% up); v4.32 judges thin states by their direction too, and the bear confidence
    cap still applies. Live check (v4.32, yfinance states for the 90 stored AI bear calls): 89 would have
    been guarded; they were right 61% but returned -0.58% per call. Returns (bias, guard reason or None)."""
    if bias != "bear":
        return bias, None
    p = (state_base or {}).get("p_up_3d") or []
    if len(p) == 2 and max(p) < 0.5:
        return bias, None
    return "neutral", "bear_vs_base_rate"


def conf_bucket(conf):
    try:
        c = int(conf)
    except (TypeError, ValueError):
        return "?"
    return next((lbl for lo, hi, lbl in CONF_BUCKETS if lo <= c <= hi), "?")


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
    """Transparent long/flat rules baseline: bull in an uptrend unless stretched, bull when oversold
    with no trend, otherwise neutral. It never calls bear: over 2012-2026 bear calls were right
    less than half the time (LONG_RUN). Not advice; it exists so the AI has a yardstick."""
    regime = features.get("trend_regime", "unknown")
    pctb = features.get("bb_pctb")
    if rsi14 is None:
        return {"bias": "neutral", "rule": "insufficient data"}
    if regime == "up":
        if rsi14 >= 75 or (pctb is not None and pctb > 1.05):
            return {"bias": "neutral", "rule": f"uptrend but stretched (RSI {rsi14:.0f})"}
        return {"bias": "bull", "rule": f"uptrend: close & SMA20 above SMA50, RSI {rsi14:.0f}"}
    if regime == "down":
        # Long-run evidence: shorting downtrends over 3 days lost money (see LONG_RUN), so stand aside.
        return {"bias": "neutral", "rule": f"downtrend: stand aside, bear calls lost over 15y (RSI {rsi14:.0f})"}
    if rsi14 <= 35:
        return {"bias": "bull", "rule": f"no trend, oversold (RSI {rsi14:.0f})"}
    if rsi14 >= 65:
        return {"bias": "neutral", "rule": f"no trend, overbought: stand aside (RSI {rsi14:.0f})"}
    return {"bias": "neutral", "rule": f"no trend, RSI {rsi14:.0f} mid-range"}


def _holds(need, rec):
    """need: null, or [field path, "is"|"over"|"between", value(s)] checked against one ticker record."""
    if not need:
        return True
    v = rec
    for k in need[0].split("."):
        v = (v or {}).get(k)
    if need[1] == "is":
        return v == need[2]
    if not isinstance(v, (int, float)) or isinstance(v, bool):
        return False
    return v > need[2] if need[1] == "over" else need[2] <= v <= need[3]


def cited_evidence(rec, items):
    """v4.84: ids of the tested pieces of evidence (data/evidence.json) a bull call's reasons cite.
    The words must be in the text and the piece must be true of the stock. Same rule as citedEvidence() in js/core.js."""
    if (rec or {}).get("bias") != "bull":
        return []
    text = " ".join(str(x) for x in rec.get("reasons") or [])
    return [i["id"] for i in items or [] if re.search(i["match"], text, re.I) and _holds(i.get("need"), rec)]


def _rate(h, n):
    return round(h / n, 3) if n else None


def _close(prices_all, d, ticker):
    px = (prices_all.get(d) or {}).get(ticker)
    return float(px[1]) if px and len(px) >= 2 else None


DIRECTION = {"bull": 1, "bear": -1}


def score_call(rec, prices_all, benchmark="SPY"):
    """Fair score for one call over its horizon (entry close -> target_date close).
    Returns None until the target close is known.
    - ret_pct / spy_ret_pct / excess_pct: raw stock return, benchmark return, stock minus benchmark.
    - signed_*: multiplied by the call direction (bull +1, bear -1); None for neutral.
      signed_excess_pct > 0 means the call beat simply holding the benchmark."""
    entry = rec.get("entry_close")
    exit_px = _close(prices_all, rec.get("target_date"), rec.get("ticker"))
    if entry in (None, 0) or exit_px is None:
        return None
    ret = (exit_px / float(entry) - 1.0) * 100.0
    b0 = _close(prices_all, rec.get("date"), benchmark)
    b1 = _close(prices_all, rec.get("target_date"), benchmark)
    spy = (b1 / b0 - 1.0) * 100.0 if (b0 and b1) else None
    excess = ret - spy if spy is not None else None
    sign = DIRECTION.get(rec.get("bias"))
    return {
        "ret_pct": round(ret, 3),
        "spy_ret_pct": round(spy, 3) if spy is not None else None,
        "excess_pct": round(excess, 3) if excess is not None else None,
        "signed_ret_pct": round(sign * ret, 3) if sign else None,
        "signed_excess_pct": round(sign * excess, 3) if (sign and excess is not None) else None,
    }


def _mean(xs):
    xs = [x for x in xs if x is not None]
    return round(sum(xs) / len(xs), 3) if xs else None


def fair_summary(records, prices_all, key="bias"):
    """Average signed return / excess vs SPY and the share of calls that beat SPY,
    for the strategy whose direction is rec[key] ('bias' = AI, 'quant_bias' = rules).
    The always-bull baseline is computed on the same records."""
    strat, bull = [], []
    for r in records:
        if r.get("outcome") not in ("hit", "miss"):
            continue
        s = score_call(r, prices_all)
        if not s or s["excess_pct"] is None:
            continue
        sign = DIRECTION.get(r.get(key))
        if sign:
            strat.append((sign * s["ret_pct"], sign * s["excess_pct"]))
        if r.get("bias") in DIRECTION:  # baseline on the same set of AI directional calls
            bull.append((s["ret_pct"], s["excess_pct"]))

    def pack(rows):
        return {
            "n": len(rows),
            "avg_ret_pct": _mean([a for a, _ in rows]),
            "avg_excess_pct": _mean([b for _, b in rows]),
            "beat_spy_rate": _rate(sum(1 for _, b in rows if b > 0), len(rows)),
        }

    return pack(strat), pack(bull)


def wilson(k, n, z=1.96):
    """95% interval for a hit rate k/n (Wilson score: sane at small n and near 0/1). None if n == 0."""
    if not n:
        return None
    p = k / n
    den = 1 + z * z / n
    mid = (p + z * z / (2 * n)) / den
    half = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
    return [round(max(0.0, mid - half), 3), round(min(1.0, mid + half), 3)]


def clustered_mean_ci(rows, horizon_days=3, z=1.96):
    """rows: (date, value). Mean of value with a rough 95% interval that does not pretend every call is
    independent: values are first averaged per signal date (tickers on one day move together), and the
    number of dates is divided by the horizon (a 3-day call overlaps the next two days' calls).
    Returns {mean, ci95, n, n_eff, verdict} or None. verdict: 'positive' / 'negative' if the interval
    excludes 0, else 'unclear'. Indicative only."""
    by_date = {}
    for d, v in rows:
        if v is not None:
            by_date.setdefault(d, []).append(float(v))
    if not by_date:
        return None
    day_means = [sum(v) / len(v) for v in by_date.values()]
    n_values = sum(len(v) for v in by_date.values())
    mean = sum(v for vs in by_date.values() for v in vs) / n_values
    n_eff = len(day_means) / max(1, horizon_days)
    if len(day_means) < 2 or n_eff < 2:
        return {"mean": round(mean, 3), "ci95": None, "n": n_values, "n_eff": round(n_eff, 1), "verdict": "unclear"}
    m = sum(day_means) / len(day_means)
    var = sum((x - m) ** 2 for x in day_means) / (len(day_means) - 1)
    half = z * math.sqrt(var / n_eff)
    lo, hi = mean - half, mean + half
    verdict = "positive" if lo > 0 else "negative" if hi < 0 else "unclear"
    return {"mean": round(mean, 3), "ci95": [round(lo, 3), round(hi, 3)], "n": n_values,
            "n_eff": round(n_eff, 1), "verdict": verdict}


def horizon_days_of(rec, default=3):
    try:
        return int(str(rec.get("horizon", default)).rstrip("d"))
    except ValueError:
        return default


def _prev_close(prices_all, days_sorted, ticker, d):
    for day in reversed([x for x in days_sorted if x < d]):
        px = prices_all.get(day, {}).get(ticker)
        if px and len(px) >= 2:
            return float(px[1])
    return None


def payoff_stats(vals):
    """Hit rate alone hides the size of wins and losses. vals: per-call return signed by direction (%).
    expectancy_pct = mean signed return per call; payoff_ratio = average win / average loss (both positive)."""
    vals = [v for v in vals if v is not None]
    if not vals:
        return None
    wins = [v for v in vals if v > 0]
    losses = [-v for v in vals if v <= 0]
    aw, al = _mean(wins), _mean(losses)
    return {"n": len(vals), "win_rate": _rate(len(wins), len(vals)), "avg_win_pct": aw, "avg_loss_pct": al,
            "expectancy_pct": _mean(vals), "payoff_ratio": round(aw / al, 2) if aw and al else None}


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
            (by_conf, conf_bucket(r.get("confidence", 0))),
        ):
            b = bucket_map.setdefault(key, [0, 0])
            b[0] += int(hit)
            b[1] += 1

    # Close-to-close direction on the same calls: AI vs always-bull vs rules baseline.
    n_dir = ai_ok = bull_ok = 0
    q_n = q_ok = 0
    cal = {}  # confidence level -> [direction right, calls, call dates]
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
        c = cal.setdefault(conf_bucket(r.get("confidence", 0)), [0, 0, set()])
        c[0] += int((r["bias"] == "bull") == up)
        c[1] += 1
        c[2].add(r.get("date"))
        bull_ok += int(up)
        if r.get("quant_bias") in ("bull", "bear"):
            q_n += 1
            q_ok += int((r["quant_bias"] == "bull") == up)

    hits = sum(1 for r in resolved if r["outcome"] == "hit")
    ai_fair, bull_fair = fair_summary(records, prices_all, "bias")
    quant_fair, _ = fair_summary(records, prices_all, "quant_bias")

    # Is the AI's edge real or luck? Per-call excess vs SPY, and AI minus always-bull on the same call
    # (0 for a bull call, -2 x excess for a bear call), with intervals that respect overlapping calls.
    ai_exc, ai_edge, earn = [], [], {}
    horizons, payoff = [], {}
    guarded = []  # v4.29: what the bear calls turned neutral by bear_guard would have returned
    for r in records:
        if r.get("guard") and r.get("bias_raw") == "bear":
            s = score_call(dict(r, bias="bear"), prices_all)
            if s and s["signed_ret_pct"] is not None:
                guarded.append(s["signed_ret_pct"])
    for r in records:
        sign = DIRECTION.get(r.get("bias"))
        if not sign or r.get("outcome") not in ("hit", "miss"):
            continue
        s = score_call(r, prices_all)
        if not s or s["excess_pct"] is None:
            continue
        horizons.append(horizon_days_of(r))
        payoff.setdefault(r["bias"], []).append(sign * s["ret_pct"])
        ai_exc.append((r["date"], sign * s["excess_pct"]))
        ai_edge.append((r["date"], sign * s["excess_pct"] - s["excess_pct"]))
        if r.get("earnings_in_window") is not None:  # recorded from v4.5 on
            e = earn.setdefault("in_window" if r["earnings_in_window"] else "outside", [0, 0, []])
            e[0] += int(sign * s["ret_pct"] > 0)
            e[1] += 1
            e[2].append(sign * s["excess_pct"])
    h = round(sum(horizons) / len(horizons)) if horizons else 3
    uncertainty = {
        "ai_excess_vs_spy": clustered_mean_ci(ai_exc, h),
        "ai_minus_always_bull": clustered_mean_ci(ai_edge, h),
        "directional_ci95": {"ai": wilson(ai_ok, n_dir), "always_bull": wilson(bull_ok, n_dir), "quant": wilson(q_ok, q_n)},
        "note": "95% intervals; calls on the same day are averaged and overlap is discounted. Indicative only.",
    }
    by_earnings = {k: {"n": v[1], "dir_rate": _rate(v[0], v[1]), "dir_ci95": wilson(v[0], v[1]),
                       "avg_excess_pct": _mean(v[2])} for k, v in earn.items()}
    return {
        "uncertainty": uncertainty,
        "calibration": calibration_table(cal, _rate(ai_ok, n_dir), n_dir),
        "by_earnings": by_earnings,
        "fair": {"ai": ai_fair, "always_bull": bull_fair, "quant": quant_fair},
        "resolved": len(resolved),
        "hit_rate": _rate(hits, len(resolved)),
        "by_bias": {k: {"hits": v[0], "n": v[1], "rate": _rate(*v)} for k, v in by_bias.items()},
        "payoff_by_bias": {k: payoff_stats(v) for k, v in sorted(payoff.items())},
        "guarded_bear": payoff_stats(guarded),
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


def calibration_table(cal, base_rate, n_dir):
    """Per confidence level: how often bull/bear calls got the direction right (close to close).
    Calls made on the same day move together, so the level's rate is shrunk toward the overall rate
    by its number of separate days, not its number of calls."""
    if base_rate is None or n_dir < CALIBRATION_MIN_N:
        return {}
    out = {}
    for lbl in [b[2] for b in CONF_BUCKETS] + ["?"]:
        if lbl not in cal:
            continue
        ok, n, days = cal[lbl]
        d = len(days)
        shrunk = (ok / n * d + base_rate * CALIBRATION_PRIOR_DAYS) / (d + CALIBRATION_PRIOR_DAYS)
        out[lbl] = {"n": n, "days": d, "rate": _rate(ok, n), "ci95": wilson(ok, n), "calibrated": round(shrunk, 3)}
    return out


def calibrated_confidence(conf, track):
    """Percent of past bull/bear calls at this confidence level that got the direction right, shrunk toward
    the overall rate. None until there is enough history. A level with no calls yet gets the overall rate."""
    t = track or {}
    base = (t.get("directional") or {}).get("ai_rate")
    table = t.get("calibration") or {}
    if base is None or not table:
        return None
    row = table.get(conf_bucket(conf))
    return int(round(100 * (row["calibrated"] if row else base)))


def ticker_record(rec, min_n=TICKER_MIN_N):
    """Per-ticker hit record with a 95% interval and a flag when it is too small to lean on."""
    if not rec:
        return None
    return {**rec, "ci95": wilson(rec["hits"], rec["n"]), "too_small": rec["n"] < min_n}


def ticker_recent(records, sym, asof, k=5):
    """The AI's own recent record on one name as of asof: the last k resolved calls, the current run of misses in one
    direction, and calls still waiting for their result. Lets the next call see that it keeps repeating a losing view."""
    own = [r for r in records if r.get("ticker") == sym and (r.get("date") or "") < asof]
    done = sorted((r for r in own if r.get("outcome") in ("hit", "miss") and (r.get("outcome_date") or "") <= asof),
                  key=lambda r: r["date"], reverse=True)
    open_calls = {}
    for r in own:
        if r.get("outcome") is None:
            open_calls[r["bias"]] = open_calls.get(r["bias"], 0) + 1
    if not done and not open_calls:
        return None
    streak = 0
    for r in done:
        if r["outcome"] != "miss" or r["bias"] != done[0]["bias"]:
            break
        streak += 1
    return {
        "last": [{"date": r["date"], "bias": r["bias"], "outcome": r["outcome"], "ret_pct": r.get("ret_pct")}
                 for r in done[:k]],
        "miss_streak": {"bias": done[0]["bias"], "n": streak} if streak else None,
        "open_calls": open_calls or None,
    }


def confidence_cap(track, min_n=20):
    """Once there is enough evidence, AI confidence may not exceed its directional hit rate + 15pp."""
    d = (track or {}).get("directional", {})
    if not d.get("n") or d["n"] < min_n or d.get("ai_rate") is None:
        return None
    return int(max(55, min(90, round(d["ai_rate"] * 100) + 15)))
