"""Outside-view study behind quant_features.LONG_RUN (run by hand, not by the pipeline).

Downloads ~15 years of daily prices for the watchlist and the fixed backtest universe, then scores a
small, fixed set of 3-day signals (no tuning, so no data-mining bias from picking the best of many):
always-bull, the live rules (bull half), the 200-day trend, 5-day reversal, and the old downtrend-bear rule.
Two periods are reported separately so a result has to hold in both.

    python scripts/base_rate_study.py            # prints the tables
    python scripts/base_rate_study.py --years 10
    python scripts/base_rate_study.py --states   # also the per-state table behind STATE_BASE_RATES (v4.21)

Findings on 2026-12-17 (49 tickers): stocks rose over 3 days 54% of the time, ETFs 58%; rule bear calls
were right 43-47% and lost money in both periods, even below the 200-day average; rule bull calls were
right 53-56%. Close-to-close, no costs, today's survivors only. Indicative, not advice.

v4.21 (2026-12-18): following the last day's move was right 49.9% in both halves. A pre-registered set of 8
short rules (fade/follow big moves, oversold bounces, RSI2) found none that beat SPY in both halves; the
per-state table (200-day trend x RSI14 zone) became quant_features.STATE_BASE_RATES.
"""
import argparse
import json
import os
import sys

import numpy as np
import pandas as pd

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from backtest import rules_signal_series  # noqa: E402

ETFS = {"SPY", "QQQ", "DIA", "SCHD", "VGT"}
H = 3


def load(years):
    import yfinance as yf
    wl = json.load(open(os.path.join(HERE, "..", "data", "watchlist.json"), encoding="utf-8"))
    frames = {}
    for s in sorted(set(wl["default"]) | set(wl["backtest_universe"])):
        df = yf.download(s, period=f"{years}y", interval="1d", auto_adjust=True, progress=False, threads=False)
        if isinstance(df.columns, pd.MultiIndex):
            df.columns = df.columns.get_level_values(0)
        if len(df) > 300:
            frames[s] = df[["Open", "High", "Low", "Close"]].dropna()
    return frames


def signals(frames):
    spy = frames["SPY"]["Close"]
    spy_fwd = spy.shift(-H) / spy - 1
    spy_r5 = spy / spy.shift(5) - 1
    rows = []
    for s, df in frames.items():
        c = df["Close"]
        rules = rules_signal_series(df)["bias"].map({"bull": 1, "bear": -1, "neutral": 0})
        d = pd.DataFrame({
            "fwd": c.shift(-H) / c - 1,
            "spy_fwd": spy_fwd.reindex(c.index),
            "always_bull": 1,
            "rules": rules,
            "sma200": np.sign(c - c.rolling(200).mean()),
            "rev5": -np.sign(c / c.shift(5) - 1),
            "follow1": np.sign(c.diff()),
            "rev5_vs_spy": -np.sign((c / c.shift(5) - 1) - spy_r5.reindex(c.index)),
        }).iloc[200:].dropna()
        d["bear_below_sma200"] = np.where(d["sma200"] < 0, -1, 0)
        s20, s50 = c.rolling(20).mean().reindex(d.index), c.rolling(50).mean().reindex(d.index)
        d["downtrend_bear"] = np.where((c.reindex(d.index) < s50) & (s20 < s50), -1, 0)  # the pre-v4.18 bear rule
        d["ticker"] = s
        delta = c.diff()
        up = delta.clip(lower=0).ewm(alpha=1 / 14, adjust=False).mean()
        dn = (-delta.clip(upper=0)).ewm(alpha=1 / 14, adjust=False).mean()
        r14 = (100 - 100 / (1 + up / dn)).reindex(d.index)
        d["state"] = np.where(d["sma200"] > 0, "above200", "below200")
        d["state"] = d["state"] + "/" + np.where(r14 <= 30, "oversold", np.where(r14 >= 70, "overbought", "mid"))
        rows.append(d)
    out = pd.concat(rows)
    out["excess"] = out["fwd"] - out["spy_fwd"]
    out["year"] = out.index.year
    return out


def score(P, sig, only=None):
    x = P[P[sig] != 0] if only is None else P[P[sig] == only]
    if x.empty:
        return None
    return {"n": len(x), "hit": round(float((np.sign(x["fwd"]) == x[sig]).mean()), 3),
            "signed_ret_pct": round(float((x[sig] * x["fwd"]).mean() * 100), 3),
            "signed_excess_pct": round(float((x[sig] * x["excess"]).mean() * 100), 3)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--years", type=int, default=15)
    ap.add_argument("--states", action="store_true")
    a = ap.parse_args()
    D = signals(load(a.years))
    split = 2021
    for name, P in (("early", D[D.year < split]), ("late", D[D.year >= split])):
        print(f"\n== {name}: {P.index.min().date()} .. {P.index.max().date()}, {P.ticker.nunique()} tickers")
        print("  P(up 3d) stocks", round(float((P[~P.ticker.isin(ETFS)].fwd > 0).mean()), 3),
              "ETFs", round(float((P[P.ticker.isin(ETFS)].fwd > 0).mean()), 3))
        for sig in ("always_bull", "rules", "sma200", "rev5", "rev5_vs_spy", "follow1", "bear_below_sma200", "downtrend_bear"):
            print(f"  {sig:<18}", score(P, sig))
        print(f"  {'rules bull only':<18}", score(P, "rules", 1))
        print(f"  {'rules bear only':<18}", score(P, "rules", -1))
        if a.states:
            st = P[~P.ticker.isin(ETFS)].groupby("state").agg(
                n=("fwd", "size"), p_up=("fwd", lambda x: round(float((x > 0).mean()), 3)),
                excess_pct=("excess", lambda x: round(float(x.mean() * 100), 3)))
            print(st.to_string())


if __name__ == "__main__":
    main()
