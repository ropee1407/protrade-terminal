"""Does unusual trading volume say where a stock goes over the next 3 days? (run by hand, not by the pipeline)

    python scripts/volume_study.py --cache prices.pkl --new new.pkl --volume volume.pkl
    # price caches of range_study.py and new_names_study.py; volume.pkl is made here

Volume was the one daily series no study had used. Two ideas from the literature, 165 stocks:
  V  high-volume premium (Gervais, Kaniel, Mingelgrin 2001): volume above 90% of the last 50 days -> long, below 10% -> short
  R  volume-driven moves fade (Campbell, Grossman, Wang 1993): a 1-ATR day on top-10% volume -> bet against the move

Protocol, fixed before any volume was downloaded (2026-12-23, prediction loop try #24, 2 candidates). Return = next 3 days minus the
same-day average of all names, one value per week. Days with a report 0-3 trading days ahead and the first close after a report
are left out (volume is always high there). A candidate must reach t >= 2.5 above 0 on 2012-2020; only then is 2021-2026 opened,
where it needs t >= 2.

Result: both FAIL on 2012-2020, 2021-2026 not opened. V: +0.01% per call, t 0.1. R: +0.03% per call, t 1.8. In today's largest
companies unusual volume does not say where the next 3 days go. Not advice.
"""
import argparse
import os
import pickle
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import pandas as pd

from base_rate_study import ETFS
from event_study import tstat
from range_study import H, atr_3d, cached, report_windows


def volumes(symbols, path):
    if path and os.path.exists(path):
        return pd.read_pickle(path)
    import yfinance as yf

    def one(s):
        try:
            return s, yf.Ticker(s).history(period="15y", auto_adjust=True)["Volume"]
        except Exception as e:
            print("no volume for", s, type(e).__name__)
            return s, None
    with ThreadPoolExecutor(6) as ex:
        out = {s: v for s, v in ex.map(one, symbols) if v is not None and len(v) > 300}
    if path:
        pd.to_pickle(out, path)
    return out


def rows(frames, earn, vol):
    out = []
    for s, df in frames.items():
        if s in ETFS or s not in vol:
            continue
        idx = df.index.tz_localize(None).normalize()
        c = df["Close"].set_axis(idx)
        v = vol[s].set_axis(vol[s].index.tz_localize(None).normalize()).reindex(idx)
        rank = v.rolling(50).rank(pct=True)
        flag, _, done = report_windows(idx, np.log(c).values, earn.get(s))
        flag[[b for b, _ in done]] = True
        move = c.diff().values / (atr_3d(df).values / H ** .5 * c.values)
        out.append(pd.DataFrame({"t": s, "d": idx, "fwd": (c.shift(-H) / c - 1).values, "skip": flag,
                                 "V": np.where(rank > .9, 1, np.where(rank <= .1, -1, 0)),
                                 "R": np.where((rank > .9) & (np.abs(move) >= 1), -np.sign(move), 0)}))
    p = pd.concat(out, ignore_index=True)
    p = p[p["fwd"].notna()]
    p["rel"] = p["fwd"] - p.groupby("d")["fwd"].transform("mean")
    return p[~p["skip"] & (p.groupby("d")["fwd"].transform("size") >= 30)]


def score(p, k):
    e = p[p[k] != 0]
    x = e[k] * e["rel"]
    w = x.groupby(e["d"].dt.to_period("W")).mean()
    return tstat(w), (f"{len(e)} stock-days, {len(w)} weeks, {100 * x.mean():+.3f}% per call, right {100 * (x > 0).mean():.1f}%, "
                      f"long side {100 * x[e[k] > 0].mean():+.3f}%, short side {100 * x[e[k] < 0].mean():+.3f}%")


def main():
    ap = argparse.ArgumentParser()
    for k in ("cache", "new", "volume"):
        ap.add_argument("--" + k)
    a = ap.parse_args()
    frames, _, earn = cached(a.cache)
    with open(a.new, "rb") as f:
        nf, ne = pickle.load(f)
    frames, earn = {**frames, **nf}, {**earn, **ne}
    p = rows(frames, earn, volumes([s for s in frames if s not in ETFS], a.volume))
    print(p["t"].nunique(), "stocks,", len(p), "rows")
    for k in "VR":
        t, txt = score(p[p["d"] < "2020-12-22"], k)
        print(f"{k} 2012-2020: t {t:.2f} | {txt} -> {'open 2021-2026' if t >= 2.5 else 'FAIL, 2021-2026 not opened'}")
        if t >= 2.5:
            t, txt = score(p[p["d"] >= "2021-01-01"], k)
            print(f"{k} 2021-2026: t {t:.2f} | {txt} -> {'PASS' if t >= 2 else 'FAIL'}")


if __name__ == "__main__":
    main()
