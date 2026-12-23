"""Is the 3-day range still right after an unusually big day? (run by hand, not by the pipeline)

    python scripts/shock_study.py --cache prices.pkl --old old.pkl   # caches of range_study.py and month_range_study.py

Protocol, fixed before running (2026-12-23, prediction loop try #15; 2 candidates, so the bar is t >= 2.5). Days with a report
0-3 trading days ahead and Christmas-week days are left out, they have their own ranges.
  N = the last day moved 2 ATR14 or more (the pipeline's move_atr) and was not the first close after a report
  R = the last close was the first one after a report, whatever the size of the move
For each: own 10%/90% quantiles of r/ATR from 2012-2020 against the plain range, one look at 2021-2026. Ships only when
  1. the pinball loss is lower on the holdout with t >= 2.5 (one value per week),
  2. the plain range missed 80% by 3 points or more on the same side in both halves,
  3. the own range held 75-85% on the holdout, and for N on 2000-2011 too (reports are not known that far back).

Result: both FAIL, the page keeps the plain range. N (925 / 524 days): the plain range held only 71% / 74%, but the wider one was
the worse forecast on 2021-2026 (loss 3.4% higher, t -2.6) and too wide on 2000-2011 (88%). R (636 / 418 days): 78.5% / 77.3%
held, own range no better (t 0.8). A big day also said nothing about direction: up 55% / 51% of the time after it.
Today's survivors only. Not advice.
"""
import argparse
import pickle

import numpy as np
import pandas as pd

from event_study import Q_PLAIN, halves, held, tstat, xmas_flag
from range_study import H, atr_3d, cached, pinball, report_windows


def rows(frames, earn):
    out = []
    for s, df in frames.items():
        idx = df.index.tz_localize(None).normalize()
        c = np.log(df["Close"])
        a = atr_3d(df)
        flag, _, done = report_windows(idx, c.values, earn.get(s))
        first = np.zeros(len(idx), bool)
        first[[b for b, _ in done]] = True
        r = (c.shift(-H) - c).values
        big = (df["Close"].diff().abs() / (a / H ** .5 * df["Close"])).values >= 2
        out.append(pd.DataFrame({"t": s, "d": idx, "r": r, "ATR": a.values, "scale": np.nanstd(r), "N": big & ~first, "R": first,
                                 "skip": flag | xmas_flag(idx)}))
    p = pd.concat(out, ignore_index=True)
    return p[p["r"].notna() & (p["ATR"] > 0) & ~p["skip"]]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache")
    ap.add_argument("--old")
    a = ap.parse_args()
    frames, _, earn = cached(a.cache)
    p = rows(frames, earn)
    with open(a.old, "rb") as f:
        o = rows(pickle.load(f), earn)
    o = o[(o["d"] >= "2000-01-01") & (o["d"] < "2012-01-01")]
    for k in ("N", "R"):
        d, h = halves(p[p[k]])
        q = np.quantile(d["r"] / d["ATR"], [.1, .9])
        g = (pinball(h, "ATR", Q_PLAIN) - pinball(h, "ATR", q)).groupby(h["d"].dt.to_period("W")).mean()
        plain, own, t = (held(d, Q_PLAIN), held(h, Q_PLAIN)), held(h, q), tstat(g)
        x = o[o[k]]
        ok = (t >= 2.5 and own >= .75 and own <= .85 and (max(plain) <= .77 or min(plain) >= .83)
              and (k == "R" or .75 <= held(x, q) <= .85))
        print(f"{k}: rows {len(d)} / {len(h)}, quantiles {np.round(q, 3).tolist()} (plain {list(Q_PLAIN)}) | plain range held {plain[0]:.3f} / {plain[1]:.3f}, "
              f"own {own:.3f} | loss {100 * g.mean() / pinball(h, 'ATR', Q_PLAIN).mean():+.2f}% better, t {t:.2f} on {len(g)} weeks -> {'PASS' if ok else 'FAIL'}")
        if len(x) > 100:
            print(f"   2000-2011: {len(x)} rows, plain {held(x, Q_PLAIN):.3f}, own {held(x, q):.3f}")
        print("   up after 3 days", " / ".join(f"{(v['r'] > 0).mean():.3f}" for v in (d, h)), "| other days", " / ".join(f"{(v['r'] > 0).mean():.3f}" for v in halves(p[~p[k]])))


if __name__ == "__main__":
    main()
