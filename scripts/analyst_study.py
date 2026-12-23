"""Do analyst changes say where a stock goes over the next 3 days? (run by hand, not by the pipeline)

    python scripts/analyst_study.py --cache prices.pkl --ratings ratings.pkl   # price cache of range_study.py

Data: yfinance upgrades_downgrades, 44 stocks, 2012 on (~100 upgrades and ~90 downgrades a year, 600-2,900 target changes).
Stamps are UTC; a change made before 16:00 New York counts for that day's close, a later one for the next close, so the
return starts after the market has seen it.

Protocol, fixed before any return was looked at (2026-12-23, prediction loop try #17; 3 candidates). Return = 3 trading days
minus SPY, days with a company report 0-3 trading days ahead left out, one value per week.
  U = more upgrades than downgrades that day, expected above 0
  D = more downgrades than upgrades that day, expected below 0
  T = price targets raised minus lowered over the last 5 trading days is 3 or more (long) or -3 or less (short), expected above 0
A candidate must reach t >= 2.5 in the expected direction on 2012-2020. Only then is 2021-2026 opened, where it needs t >= 2.

Result: all three FAIL on 2012-2020, so 2021-2026 was not opened. U: 835 stock-days, -0.04% against SPY (t -0.6). D: 743
stock-days, stocks did not fall further, +0.03% per call (t 0.9). T: 2,294 stock-days, +0.01% (t -0.3). Whatever a rating
change does to the price is done by the close the page works from. Today's survivors only. Not advice.
"""
import argparse
import os
import pickle
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import pandas as pd

from base_rate_study import ETFS
from range_study import H, cached, report_windows


def ratings(symbols, path):
    if path and os.path.exists(path):
        with open(path, "rb") as f:
            return pickle.load(f)
    import yfinance as yf
    with ThreadPoolExecutor(6) as ex:
        out = dict(ex.map(lambda s: (s, yf.Ticker(s).upgrades_downgrades), symbols))
    if path:
        with open(path, "wb") as f:
            pickle.dump(out, f)
    return out


def rows(frames, earn, rated):
    spy = np.log(frames["SPY"]["Close"])
    out = []
    for s, a in rated.items():
        c = np.log(frames[s]["Close"])
        idx = c.index.tz_localize(None).normalize()
        et = pd.DatetimeIndex(a.index).tz_localize("UTC").tz_convert("America/New_York").tz_localize(None)
        day = et.normalize() + pd.to_timedelta((et.hour >= 16).astype(int), unit="D")
        pos = idx.searchsorted(day)  # first trading day on or after it
        grade = np.zeros(len(idx) + 1)
        target = np.zeros(len(idx) + 1)
        np.add.at(grade, pos, a["Action"].map({"up": 1, "down": -1}).fillna(0).values)
        known = (a["currentPriceTarget"] > 0) & (a["priorPriceTarget"] > 0)
        np.add.at(target, pos, np.where(known, np.sign(a["currentPriceTarget"] - a["priorPriceTarget"]), 0))
        grade[0] = target[0] = 0  # everything before the first price lands here
        sp = spy.reindex(c.index)
        flag, _, _ = report_windows(idx, c.values, earn.get(s))
        net = pd.Series(target[:-1]).rolling(5).sum().values
        out.append(pd.DataFrame({"t": s, "d": idx, "x": ((c.shift(-H) - c) - (sp.shift(-H) - sp)).values, "up": (c.shift(-H) > c).values,
                                 "U": np.where(grade[:-1] > 0, 1, 0), "D": np.where(grade[:-1] < 0, -1, 0),
                                 "T": np.where(net >= 3, 1, np.where(net <= -3, -1, 0)), "flag": flag}))
    p = pd.concat(out, ignore_index=True)
    return p[p["x"].notna() & ~p["flag"]]


def score(p, k):
    e = p[p[k] != 0]
    g = (e[k] * e["x"]).groupby(e["d"].dt.to_period("W")).mean()
    return g.mean() / (g.std() / len(g) ** .5), f"{len(e)} stock-days, {len(g)} weeks, {100 * (e[k] * e['x']).mean():+.3f}% per call, up {e['up'].mean():.3f}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache")
    ap.add_argument("--ratings", help="pickle file for the rating history (read when it exists)")
    a = ap.parse_args()
    frames, _, earn = cached(a.cache)
    p = rows(frames, earn, ratings([s for s in frames if s not in ETFS], a.ratings))
    d, h = p[(p["d"] >= "2012-01-01") & (p["d"] < "2020-12-22")], p[p["d"] >= "2021-01-01"]
    for k in "UDT":
        t, txt = score(d, k)
        print(f"{k} 2012-2020: t {t:.2f} | {txt} -> {'open 2021-2026' if t >= 2.5 else 'FAIL, 2021-2026 not opened'}")
        if t >= 2.5:
            t, txt = score(h, k)
            print(f"{k} 2021-2026: t {t:.2f} | {txt} -> {'PASS' if t >= 2 else 'FAIL'}")


if __name__ == "__main__":
    main()
