"""Does the VIX give funds a better 3-day range? (run by hand, not by the pipeline)

    python scripts/fund_vix_study.py --cache prices.pkl --funds funds.pkl --old funds_old.pkl   # caches of range_study.py, fund_range_study.py

The 3-day range held 77% on funds against a target of 80%. The VIX is the option market's own forecast for the S&P 500, and funds
move with the market. A model with the VIX for all 49 tickers had failed (v4.68), mostly single stocks; this asks it for funds only.

Protocol, fixed before running (2026-12-23, prediction loop try #27, one candidate family). Width = ATR x (V / ATR_SPY)^w, V = VIX
close as a 3-day move, ATR_SPY = the same ATR width of SPY: the fund's own width, corrected by how far the VIX and SPY's recent
swings disagree. w from {.25, .5, .75, 1} and the 10%/90% quantiles are set on the 25 funds in 2012-2020. The rival is the plain
range with quantiles set on the same rows, so a gain cannot come from new quantiles alone. Christmas week left out. Ships only when
  1. on the 25 funds in 2021-2026 the pinball loss is lower with t >= 2.5 (one value per week) and the range holds 77-83%
  2. on the 5 watchlist funds in 2021-2026 the loss is lower than the live range's and the range holds 75-85%
  3. on all funds with prices in 2000-2011 the loss is lower with t >= 2

Result: FAIL, funds keep the plain range. w 0.75 won on the design years, then: 25 funds 0.1% worse (t -0.3), watchlist funds 0.5%
better (t 0.9), 2000-2011 0.3% worse (t -0.5). The recent swings already say what the VIX says about 3 days. Not advice.
"""
import argparse
import pickle

import numpy as np
import pandas as pd

from base_rate_study import ETFS
from event_study import Q_PLAIN, tstat
from fund_range_study import early, late
from new_names_study import inside, rows
from range_study import H, atr_3d, cached, pinball

W = (.25, .5, .75, 1)


def naive(s):
    return s.set_axis(s.index.tz_localize(None).normalize())


def with_vix(p, spy, vix):
    ratio = (vix / 100 * (H / 252) ** .5 / naive(atr_3d(spy))).rename("ratio")
    p = p[~p["xmas"]].join(ratio, on="d")
    return p[p["ratio"].notna()].copy()


def gain(p, qa, w, qv):
    p = p.assign(K=p["ATR"] * p["ratio"] ** w)
    base, new = pinball(p, "ATR", qa), pinball(p, "K", qv)
    g = (base - new).groupby(p["d"].dt.to_period("W")).mean()
    return 100 * g.mean() / base.mean(), tstat(g), inside(p, "ATR", qa), inside(p, "K", qv), len(p)


def main():
    ap = argparse.ArgumentParser()
    for k in ("cache", "funds", "old"):
        ap.add_argument("--" + k)
    a = ap.parse_args()
    frames, vix, _ = cached(a.cache)
    vix, spy = naive(vix), frames["SPY"]
    f = with_vix(rows(pd.read_pickle(a.funds), {}), spy, vix)
    five = with_vix(rows({s: x for s, x in frames.items() if s in ETFS}, {}), spy, vix)
    d = early(f)
    fit = {}
    for w in W:
        k = d["ATR"] * d["ratio"] ** w
        q = np.quantile(d["r"] / k, [.1, .9])
        fit[w] = pinball(d.assign(K=k), "K", q).mean(), q
    w = min(fit, key=lambda v: fit[v][0])
    qv, qa = fit[w][1], np.quantile(d["r"] / d["ATR"], [.1, .9])
    print(f"w {w}, quantiles {np.round(qv, 3).tolist()} | plain on the same rows {np.round(qa, 3).tolist()} | design loss "
          f"{ {v: round(float(x[0]), 5) for v, x in fit.items()} }, plain {pinball(d, 'ATR', qa).mean():.5f}")
    r1, r2 = gain(late(f), qa, w, qv), gain(late(five), Q_PLAIN, w, qv)
    import yfinance as yf
    ov = naive(yf.Ticker("^VIX").history(start="1999-01-01", end="2012-02-10")["Close"])
    with open(a.old, "rb") as x:
        old = pickle.load(x)
    o = with_vix(rows(old, {}), old["SPY"], ov)
    r3 = gain(o[(o["d"] >= "2000-01-01") & (o["d"] < "2012-01-01")], qa, w, qv)
    for name, r in (("25 funds 2021-2026", r1), ("5 watchlist funds 2021-2026", r2), (f"{o['t'].nunique()} funds 2000-2011", r3)):
        print(f"{name}: loss {r[0]:+.2f}% better, t {r[1]:.2f}, held {r[2]:.3f} -> {r[3]:.3f} on {r[4]} rows")
    ok = r1[1] >= 2.5 and .77 <= r1[3] <= .83 and r2[0] > 0 and .75 <= r2[3] <= .85 and r3[1] >= 2
    print("->", "PASS" if ok else "FAIL")


if __name__ == "__main__":
    main()
