"""How often is the price higher one month (20 trading days) later? (run by hand, not by the pipeline)

    python scripts/month_up_study.py --cache prices.pkl --new new.pkl --old old.pkl --funds funds.pkl --funds-old funds_old.pkl
    # caches of range_study.py, new_names_study.py, month_range_study.py and fund_range_study.py

The page gives a 1-month price range but no base rate for the direction. 165 stocks and 30 funds, 2000-2011 (first stocks and the
funds that existed), 2012-2020, 2021-2026.

Protocol, fixed before running (2026-12-23, prediction loop try #28):
  1. The page shows the lowest and highest of the three periods for stocks and for funds, unless they lie more than 10 points apart.
  2. It splits by the 200-day average only when above and below differ by 3 points or more in the same direction in all three
     periods, with t >= 2 over all months (monthly difference of the two shares).

Result: shown since v4.82, not split. Stocks 55.6%, 61.1%, 55.3%; funds 58.9%, 66.6%, 60.6%. Above against below the 200-day
average changed sign between periods for both groups. Stocks are today's largest companies, which flatters them; most fund
windows overlap and move together, so these are rough. Not advice.
"""
import argparse
import pickle

import numpy as np
import pandas as pd

from base_rate_study import ETFS
from event_study import tstat
from range_study import cached

DAYS = 20
PERIODS = (("2000-2011", "2000-01-01", "2011-12-01"), ("2012-2020", "2012-01-01", "2020-12-01"), ("2021-2026", "2021-01-01", "2027-01-01"))


def rows(frames):
    out = []
    for s, df in frames.items():
        c = df["Close"].set_axis(df.index.tz_localize(None).normalize())
        out.append(pd.DataFrame({"t": s, "d": c.index, "up": np.where(c.shift(-DAYS).isna(), np.nan, c.shift(-DAYS) > c),
                                 "above": np.where(c.rolling(200).mean().isna(), np.nan, c > c.rolling(200).mean())}))
    return pd.concat(out, ignore_index=True).dropna()


def main():
    ap = argparse.ArgumentParser()
    for k in ("cache", "new", "old", "funds", "funds-old"):
        ap.add_argument("--" + k)
    a = ap.parse_args()
    load = lambda p: pickle.load(open(p, "rb"))
    first = cached(a.cache)[0]
    stock = lambda x: {s: f for s, f in x.items() if s not in ETFS}
    fund_old, old = load(a.funds_old), stock(load(a.old))
    for name, new, before in (("stocks", {**stock(first), **load(a.new)[0]}, old),
                              ("funds", {**load(a.funds), **{s: first[s] for s in ETFS}}, fund_old)):
        o, n = rows(before), rows(new)
        parts = {k: x[(x["d"] >= lo) & (x["d"] < hi)] for (k, lo, hi), x in zip(PERIODS, (o, n, n))}
        up = {k: round(float(x["up"].mean()), 3) for k, x in parts.items()}
        split = {k: x.groupby("above")["up"].mean().round(3).to_dict() for k, x in parts.items()}
        m = pd.concat(parts.values())
        by = m.groupby([m["d"].dt.to_period("M"), "above"])["up"].mean().unstack().dropna()
        t = tstat(by[1.0] - by[0.0])
        diff = [v[1.0] - v[0.0] for v in split.values()]
        same = all(abs(v) >= .03 and np.sign(v) == np.sign(diff[0]) for v in diff) and abs(t) >= 2
        print(f"{name}: up after a month {up}, spread {max(up.values()) - min(up.values()):.3f} -> {'show' if max(up.values()) - min(up.values()) <= .10 else 'do not show'} "
              f"({ {k: (len(x), x['t'].nunique()) for k, x in parts.items()} })")
        print(f"   below / above the 200-day average {split}, t {t:.2f} on {len(by)} months -> {'split' if same else 'no split'}")


if __name__ == "__main__":
    main()
