"""Historical test of the rules baseline (quant_signal) on the downloaded daily prices.

The signal for each past day is rebuilt from data up to that day only (rolling SMA20/50, Wilder RSI14,
Bollinger %B), exactly as the live pipeline computes it, then scored over the following `horizon`
trading days: direction right?, return, and return in excess of SPY over the same days.
Samples overlap (a new signal every day), so treat the numbers as indicative, not significance-tested.
No network, no AI.
"""
import math

import pandas as pd

from quant_features import DIRECTION, clustered_mean_ci, quant_signal, trend_regime

WARMUP_DAYS = 60  # SMA50 + RSI need this much history before the first signal


def wilder_rsi_series(close, period=14):
    delta = close.diff()
    gain = delta.clip(lower=0)
    loss = -delta.clip(upper=0)
    avg_gain = gain.ewm(alpha=1 / period, min_periods=period, adjust=False).mean()
    avg_loss = loss.ewm(alpha=1 / period, min_periods=period, adjust=False).mean()
    rs = avg_gain / avg_loss.replace(0, float("nan"))
    return 100 - (100 / (1 + rs))


def wilder_atr_series(df, period=14):
    prev_close = df["Close"].shift(1)
    tr = pd.concat([df["High"] - df["Low"], (df["High"] - prev_close).abs(), (df["Low"] - prev_close).abs()], axis=1).max(axis=1)
    return tr.ewm(alpha=1 / period, min_periods=period, adjust=False).mean()


def _num(x):
    return float(x) if x is not None and pd.notna(x) else None


def rules_signal_series(df):
    """DataFrame(index=date) with close, atr14 and the rules bias for every day (same math as live)."""
    close = df["Close"].astype(float)
    sma20 = close.rolling(20).mean()
    sma50 = close.rolling(50).mean()
    mid = close.rolling(20).mean()
    sd = close.rolling(20).std(ddof=0)
    pctb = (close - (mid - 2 * sd)) / (4 * sd)
    rsi = wilder_rsi_series(close)
    atr = wilder_atr_series(df.astype(float))
    bias = []
    for c, s20, s50, pb, r in zip(close, sma20, sma50, pctb, rsi):
        pb = _num(pb)
        feats = {
            "trend_regime": trend_regime(_num(c), _num(s20), _num(s50)),
            "bb_pctb": round(pb, 2) if pb is not None and math.isfinite(pb) else None,
        }
        bias.append(quant_signal(feats, _num(r))["bias"])
    return pd.DataFrame({"close": close, "atr14": atr, "bias": bias}, index=df.index)


def _rate(k, n):
    return round(k / n, 3) if n else None


def _mean(xs):
    return round(sum(xs) / len(xs), 3) if xs else None


def _stats(rows):
    """rows: (signed_ret_pct, signed_excess_pct)."""
    return {
        "n": len(rows),
        "dir_rate": _rate(sum(1 for r, _ in rows if r > 0), len(rows)),
        "avg_ret_pct": _mean([r for r, _ in rows]),
        "avg_excess_pct": _mean([e for _, e in rows]),
        "beat_spy_rate": _rate(sum(1 for _, e in rows if e > 0), len(rows)),
    }


def backtest_rules(frames, horizon=3, benchmark="SPY", warmup=WARMUP_DAYS):
    """frames: {ticker: OHLC DataFrame indexed by ISO date}. Returns (summary, trades).
    trades = one per directional signal day, usable by portfolio.simulate()."""
    bench = frames.get(benchmark)
    if bench is None or bench.empty:
        return None, []
    spy_close = bench["Close"].astype(float)
    trades, rows_rules, rows_bull_same, rows_bull_all = [], [], [], []
    by_bias, by_ticker, bull_by_ticker = {}, {}, {}
    dated_exc, dated_edge = [], []
    neutral = total = 0
    first = last = None

    for sym, df in frames.items():
        if sym == benchmark or df is None or len(df) <= warmup + horizon:
            continue
        sig = rules_signal_series(df)
        dates = list(sig.index)
        for i in range(warmup, len(dates) - horizon):
            d, t = dates[i], dates[i + horizon]
            if d not in spy_close.index or t not in spy_close.index:
                continue
            c0, c1 = float(sig["close"].iloc[i]), float(sig["close"].iloc[i + horizon])
            ret = (c1 / c0 - 1) * 100
            spy = (float(spy_close[t]) / float(spy_close[d]) - 1) * 100
            exc = ret - spy
            rows_bull_all.append((ret, exc))
            total += 1
            first = d if first is None or d < first else first
            last = t if last is None or t > last else last
            b = sig["bias"].iloc[i]
            if b not in DIRECTION:
                neutral += 1
                continue
            s = DIRECTION[b]
            row = (s * ret, s * exc)
            rows_rules.append(row)
            rows_bull_same.append((ret, exc))
            dated_exc.append((d, s * exc))
            dated_edge.append((d, s * exc - exc))  # rules minus always-bull on the same ticker-day
            by_bias.setdefault(b, []).append(row)
            by_ticker.setdefault(sym, []).append(row)
            bull_by_ticker.setdefault(sym, []).append((ret, exc))  # always-bull on the same days
            trades.append({"ticker": sym, "date": d, "target_date": t, "bias": b, "entry_close": round(c0, 4),
                           "atr14": _num(sig["atr14"].iloc[i])})

    # Robustness: is the edge broad, or carried by one or two names?
    adv = {}
    for sym, rows in by_ticker.items():
        r_exc, b_exc = _mean([e for _, e in rows]), _mean([e for _, e in bull_by_ticker[sym]])
        adv[sym] = round(r_exc - b_exc, 3) if r_exc is not None and b_exc is not None else None
    top2 = sorted(by_ticker, key=lambda s: _mean([e for _, e in by_ticker[s]]) or 0, reverse=True)[:2]
    robustness = {
        "top2_by_rules_excess": top2,
        "rules_excl_top2": _stats([r for s, rows in by_ticker.items() if s not in top2 for r in rows]),
        "always_bull_excl_top2": _stats([r for s, rows in bull_by_ticker.items() if s not in top2 for r in rows]),
        "tickers_where_rules_beat_bull": sum(1 for v in adv.values() if v is not None and v > 0),
        "tickers": len(adv),
    }

    summary = {
        "horizon_days": horizon,
        "period": {"from": first, "to": last},
        "signals": total,
        "neutral_share": _rate(neutral, total),
        "rules": _stats(rows_rules),
        "always_bull_same_days": _stats(rows_bull_same),
        "always_bull_all_days": _stats(rows_bull_all),
        "by_bias": {k: _stats(v) for k, v in sorted(by_bias.items())},
        "by_ticker": {k: _stats(v) for k, v in sorted(by_ticker.items())},
        "robustness": robustness,
        "uncertainty": {
            "rules_excess_vs_spy": clustered_mean_ci(dated_exc, horizon),
            "rules_minus_always_bull": clustered_mean_ci(dated_edge, horizon),
        },
        "tickers": sorted(by_ticker),
        "note": "Overlapping daily samples; close-to-close; no costs. Indicative only.",
    }
    return summary, trades


def all_days_long_trades(frames, horizon=3, benchmark="SPY", warmup=WARMUP_DAYS):
    """Always-bull comparison: a long trade on every ticker-day the rules backtest could have traded."""
    out = []
    for sym, df in frames.items():
        if sym == benchmark or df is None or len(df) <= warmup + horizon:
            continue
        atr = wilder_atr_series(df.astype(float))
        dates = list(df.index)
        for i in range(warmup, len(dates) - horizon):
            out.append({"ticker": sym, "date": dates[i], "target_date": dates[i + horizon], "bias": "bull",
                        "entry_close": round(float(df["Close"].iloc[i]), 4), "atr14": _num(atr.iloc[i])})
    return out
