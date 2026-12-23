"""How likely is the price to reach a level the page shows within 3 trading days?  By hand, not in the daily run:
    python scripts/touch_study.py --cache prices.pkl   # the cache file is shared with range_study.py

Protocol, fixed before the first run (try #5 of the prediction loop). Levels exactly as the pipeline draws them:
support = lowest low, resistance = highest high of the last 10 bars, stops = that level -/+ 0.5 ATR14.
Outcome: support/resistance = a low (high) at or beyond the level on the next 3 bars; stops = an open or close beyond it
(how run_protrade.evaluate_decision_rule_j ends a call). z = |ln(level/close)| / (ATR14/close).
Model: P = logistic(b0 + b1 z + b2 z^2) per level kind, against one constant rate per kind. With a report 0-3 trading days
ahead ATR is widened by the stock's average past report move, as in the v4.69 range (rows without 4 past reports left out).
Design 2012-2020, one holdout look at 2021-2026. Pass = lower Brier loss with weekly t >= 2 AND every tenth of the
predicted chances within 5 points of what happened.

Result, 49 tickers, 73,147 holdout days: Brier loss lower for all four (t 11 to 50). Largest gap in any tenth: resistance 2.9,
bull stop 4.9, bear stop 2.0 points -> shown on the page (js/stats.js TOUCH). Support 5.2 points (it said 75%, 81%
happened, mostly 2022) -> missed the bar, so the page gives no number for it. The protocol asked for all four together;
judging each level kind on its own was decided after seeing this, so read the pass as "three of four".
Do not refit support on 2021-2026: score it on calls from 2026-12-22 on (history keeps support and resistance).

Second look (try #14, fixed before running, 2026-12-23): the same formulas on 2000-2011 (--old), which no level test had seen.
Support is shown when it passes the same two bars there. Result: PASS, largest gap 3.7 points on 119,325 days (said 25.9%,
happened 26.4%) -> shown since v4.77. Resistance 4.4, bull stop 1.1, bear stop 3.8 points: all still inside the bar.
Today's survivors only. It says how likely a level is to be reached, not which way the price goes. Not advice.
"""
import argparse
import pickle

import numpy as np
import pandas as pd

from range_study import H, atr_3d, cached, report_windows

N, STOP, EARN_K = 10, 0.5, 1.31  # config sr_days, invalidation_atr_mult; EARN_K = the v4.69 quantiles over the plain ones


def next3(x, how):
    return getattr(pd.concat([x.shift(-k) for k in range(1, H + 1)], axis=1), how)(axis=1, skipna=False)


def rows(frames, earn):
    out = []
    for s, df in frames.items():
        c = df["Close"]
        a3 = atr_3d(df)
        idx = df.index.tz_localize(None).normalize()
        flag, m, _ = report_windows(idx, np.log(c).values, earn.get(s))
        w = np.where(flag, EARN_K * np.hypot(a3.values, m), a3.values) / H ** .5
        sup, res, atr = df["Low"].rolling(N).min(), df["High"].rolling(N).max(), a3 / H ** .5 * c
        oc = df[["Open", "Close"]]
        for kind, level, far, down in (
                ("support", sup, next3(df["Low"], "min"), True), ("resistance", res, next3(df["High"], "max"), False),
                ("stop_bull", sup - STOP * atr, next3(oc.min(axis=1), "min"), True),
                ("stop_bear", res + STOP * atr, next3(oc.max(axis=1), "max"), False)):
            y = (far <= level) if down else (far >= level)
            out.append(pd.DataFrame({"t": s, "d": idx, "kind": kind, "report": flag, "z": np.abs(np.log(level / c)).values / w,
                                     "y": np.where(far.isna(), np.nan, y)}))
    p = pd.concat(out).dropna()
    p["z"] = p["z"].clip(upper=6)
    return p


def design_matrix(z):
    return np.column_stack([np.ones(len(z)), z, z * z])


def fit(z, y):
    a, b = design_matrix(z), np.zeros(3)
    for _ in range(30):
        q = 1 / (1 + np.exp(-a @ b))
        b = b + np.linalg.solve((a * (q * (1 - q))[:, None]).T @ a + 1e-6 * np.eye(3), a.T @ (y - q))
    return b


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", help="pickle file for the downloads (read when it exists)")
    ap.add_argument("--old", help="1998-2011 prices written by month_range_study.py --old (try #14)")
    a = ap.parse_args()
    frames, _, earn = cached(a.cache)
    p = rows(frames, earn)
    if a.old:
        with open(a.old, "rb") as f:
            old = rows(pickle.load(f), earn)
        old = old[(old["d"] >= "2000-01-01") & (old["d"] < "2012-01-01")]
        p = pd.concat([p[p["d"] < "2020-12-28"], old.assign(d=old["d"] + pd.DateOffset(years=100))])  # judged as the holdout
    for kind, x in p.groupby("kind", sort=False):
        d, h = x[x["d"] < "2020-12-28"], x[x["d"] >= "2021-01-01"].copy()
        b = fit(d["z"].values, d["y"].values)
        h["p"] = 1 / (1 + np.exp(-design_matrix(h["z"].values) @ b))
        gain = ((d["y"].mean() - h["y"]) ** 2 - (h["p"] - h["y"]) ** 2).groupby(h["d"].dt.to_period("W")).mean()
        t = h.groupby(pd.qcut(h["p"], 10, duplicates="drop"), observed=True)[["p", "y"]].mean()
        gap = float((t["p"] - t["y"]).abs().max())
        e = h[h["report"]]
        ok = gap <= .05 and gain.mean() / (gain.std() / len(gain) ** .5) >= 2
        print(f"{kind}: b {np.round(b, 4).tolist()} | holdout {len(h)} rows, said {h['p'].mean():.3f}, happened {h['y'].mean():.3f}",
              f"| weekly t {gain.mean() / (gain.std() / len(gain) ** .5):.1f} | largest gap {gap:.3f} -> {'PASS' if ok else 'FAIL'}",
              f"| report ahead: {e['p'].mean():.3f} vs {e['y'].mean():.3f}")


if __name__ == "__main__":
    main()
