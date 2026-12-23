"""Do oversold stocks bounce more than other stocks over 3 days? (run by hand, not by the pipeline)

    python scripts/oversold_study.py --cache prices.pkl --new new.pkl --old old.pkl --sectors sectors.pkl
    # caches of range_study.py, new_names_study.py and month_range_study.py; sectors.pkl is made here

Days with RSI14 <= 30 against the average of all names on the same day, 3-day return, one value per week. The same-day average
cancels most of the lift from using today's largest companies, but not all: a stock that fell and never came back is not in the list.

Protocol, fixed before each run (2026-12-23, prediction loop try #21). A bounce rule had already failed against SPY on the first 44
stocks (v4.21), so this is a second look at the idea, on the 121 names of new_names_study.py.
  1. 121 new names: t >= 2.5 on 2012-2020, then t >= 2 on 2021-2026
  2. set after 1 passed and before these were run: t >= 2 on the 44 stocks in 2000-2011, and t >= 2 on the nine sector funds
     1999-2026, where nothing has dropped out of the list
The page says something about a bounce only when all four hold.

Result: all four hold. New names +0.09% per stock-day in 2012-2020 (t 3.1) and +0.21% in 2021-2026 (t 2.6), first stocks 2000-2011
+0.52% (t 5.2), sector funds +0.23% (t 5.4). But the new names beat the average only 49% and 50% of the time, so the gain sits in a
few big bounces, and it has faded: sector funds +0.42% to 2007, +0.32% to 2012, +0.06% to 2020, +0.11% since. Before costs. It is
background for reading an oversold stock, not a direction call. (A first run counted empty days and printed too large a t; fixed.)
Not advice.
"""
import argparse
import os
import pickle

import numpy as np
import pandas as pd

from event_study import tstat
from range_study import H

SECTORS = "XLB XLE XLF XLI XLK XLP XLU XLV XLY".split()


def oversold(frames, least):
    """Rows for RSI14 <= 30: 3-day return minus the same-day average of all names (days with fewer than `least` names left out)."""
    close = pd.DataFrame({s: f["Close"].set_axis(f.index.tz_localize(None).normalize()) for s, f in frames.items()}).sort_index()
    fwd, rsi = {}, {}
    for s in close:
        c = close[s].dropna()
        d = c.diff()
        up, dn = d.clip(lower=0).ewm(alpha=1 / 14, adjust=False).mean(), (-d.clip(upper=0)).ewm(alpha=1 / 14, adjust=False).mean()
        rsi[s], fwd[s] = (100 - 100 / (1 + up / dn)).iloc[200:], (c.shift(-H) / c - 1).iloc[200:]
    fwd, rsi = pd.DataFrame(fwd), pd.DataFrame(rsi)
    rel = fwd.sub(fwd.mean(axis=1), axis=0)[fwd.notna().sum(axis=1) >= least]
    return rel.where(rsi.reindex(rel.index) <= 30).stack().dropna()


def show(name, x, bar):
    d = x.index.get_level_values(0)
    w = x.groupby(d.to_period("W")).mean()
    t = tstat(w)
    print(f"{name}: {len(x)} stock-days, {len(w)} weeks, {100 * x.mean():+.3f}% per day, {100 * w.mean():+.3f}% per week, t {t:.2f} (bar {bar}), "
          f"beat the average {100 * (x > 0).mean():.1f}%, middle {100 * x.median():+.3f}% -> {'ok' if t >= bar else 'FAIL'}")


def sector_prices(path):
    if path and os.path.exists(path):
        return pd.read_pickle(path)
    import yfinance as yf
    out = {s: yf.Ticker(s).history(start="1998-12-22", auto_adjust=True)[["Close"]].dropna() for s in SECTORS}
    if path:
        pd.to_pickle(out, path)
    return out


def main():
    ap = argparse.ArgumentParser()
    for k in ("cache", "new", "old", "sectors"):
        ap.add_argument("--" + k)
    a = ap.parse_args()
    with open(a.new, "rb") as f:
        new = oversold(pickle.load(f)[0], 30)
    day = new.index.get_level_values(0)
    show("121 new names 2012-2020", new[day < "2020-12-22"], 2.5)
    show("121 new names 2021-2026", new[day >= "2021-01-01"], 2)
    with open(a.old, "rb") as f:
        old = oversold({s: x for s, x in pickle.load(f).items() if s not in ("SPY", "QQQ", "DIA", "SCHD", "VGT")}, 20)
    day = old.index.get_level_values(0)
    show("first stocks 2000-2011", old[(day >= "2000-01-01") & (day < "2011-12-22")], 2)
    show("nine sector funds 1999-2026", oversold(sector_prices(a.sectors), 9), 2)


if __name__ == "__main__":
    main()
