"""Do the ranges and level chances on the page hold for stocks no study has used? (run by hand, not by the pipeline)

    python scripts/new_names_study.py --cache prices.pkl --new new.pkl   # price cache of range_study.py; new.pkl is made here

Every formula was set on 44 stocks (watchlist + backtest universe). The daily screener picks from ~165, so most names it can put
on the page were never checked. Same formulas, nothing refitted, on the screener names outside those 44.

Protocol, fixed before any of these prices was downloaded (2026-12-23, prediction loop tries #18 and #19). Judged on 2021-2026.
#18, each part on its own; a part that fails gets a note on the page for names outside the 44:
  A  3-day range, no report 0-3 trading days ahead, not Christmas week: held 77-83%, and 75-85% in each third of stocks by ATR
  B  3-day range with a report ahead and 4+ earlier reports: held 75-85%
  C  chance of reaching support, resistance and the two stops: no tenth more than 5 points off, for each of the four
  D  1-month range: held 77-83%
#19, one candidate: the plain range scaled to how the stock itself has behaved. k = 1 + w x (ratio - 1), ratio = the stock's mean
|r|/ATR over its last 250 known 3-day moves over the average stock's. w from {.25, .5, 1} and the quantiles are set on the 44 in
2012-2020, then judged once on the new names against the plain range: pinball loss lower with t >= 2.5 (one value per week) and
held 77-83%.

#20, fixed after #18/#19 and before any direction on the new names was looked at: the share of 3-day windows that rose, by state
(200-day trend x RSI14), 2012-2020 and 2021-2026, against quant_features.STATE_BASE_RATES.
  E1  the four states with 500+ days in both halves of the first study: within 3 points in both halves, or the page says so
  E2  the two thin states get the numbers of all stocks pooled, whatever they are. The bear guard keeps its rule (a 3-day bear call
      stands only where the state rose under 50% in both halves), so the pooled numbers decide whether any bear call may stand.

Result, 121 names. #18: everything PASSED. A 81.0% (calm 82, middle 81, wild 80), 116 of 119 stocks within 75-85%. B 79.2%.
C largest gaps 4.8, 3.2, 1.2 and 0.9 points. D 77.4%, just over the bar. #19 FAILED: loss 0.1% lower, t 1.6, so every stock keeps
the same formula. #20: three of the four big states within 3 points; below200/oversold was not (page 62% / 58%, new names 56% / 58%).
below200/overbought rose 46% / 45% on 711 new days, so the one place where a bear call may stand held up. Decided after the look:
all six states now use the 165 stocks, not only the thin two, so the table has one source. These are today's largest companies,
which flatters every rate. Not advice.
"""
import argparse
import json
import os
import pickle
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import pandas as pd

import range_study as rs
from base_rate_study import ETFS, signals
from event_study import Q_PLAIN, halves, held, tstat, xmas_flag
from range_study import H, atr_3d, cached, pinball, report_windows
from quant_features import STATE_BASE_RATES
from touch_study import design_matrix, rows as level_rows

Q_REPORT, Q_MONTH = (-1.073, 1.174), (-0.691, 0.940)
TOUCH = {"support": [1.4903, -2.3803, 0.2224], "resistance": [1.9771, -2.7595, 0.2638],
         "stop_bull": [0.4718, -1.7533, 0.0832], "stop_bear": [0.7471, -1.8382, 0.0199]}  # js/stats.js
LOOKBACK = 250


def new_names(used, path):
    if path and os.path.exists(path):
        with open(path, "rb") as f:
            return pickle.load(f)
    import yfinance as yf
    with open(os.path.join(os.path.dirname(__file__), "..", "data", "screener_universe.json"), encoding="utf-8") as f:
        names = sorted(set(json.load(f)["tickers"]) - set(used))

    def one(s):
        try:
            t = yf.Ticker(s)
            return s, t.history(period="15y", auto_adjust=True)[["Open", "High", "Low", "Close"]].dropna(), t.get_earnings_dates(limit=68)
        except Exception as e:
            print("skipped", s, type(e).__name__)
            return s, None, None
    with ThreadPoolExecutor(6) as ex:
        got = [x for x in ex.map(one, names) if x[1] is not None and len(x[1]) > 300]
    out = {s: df for s, df, _ in got}, {s: e for s, _, e in got}
    if path:
        with open(path, "wb") as f:
            pickle.dump(out, f)
    return out


def rows(frames, earn):
    out = []
    for s, df in frames.items():
        idx = df.index.tz_localize(None).normalize()
        c = np.log(df["Close"])
        a = atr_3d(df)
        flag, m, _ = report_windows(idx, c.values, earn.get(s))
        r = c.shift(-H) - c
        own = (r.abs() / a).shift(H).rolling(LOOKBACK, min_periods=LOOKBACK).mean()
        out.append(pd.DataFrame({"t": s, "d": idx, "r": r.values, "ATR": a.values, "scale": np.nanstd(r), "own": own.values, "flag": flag,
                                 "W": np.hypot(a.values, m), "xmas": xmas_flag(idx)}))
    p = pd.concat(out, ignore_index=True)
    return p[p["r"].notna() & (p["ATR"] > 0)]


def states_part(frames, nf):
    both = {"SPY": frames["SPY"], **nf, **{s: f for s, f in frames.items() if s not in ETFS}}
    P = signals({s: f.set_axis(f.index.tz_localize(None).normalize()) for s, f in both.items()})  # the caches differ in time zone
    P = P[~P.ticker.isin(ETFS)]
    P["up"], P["half"], P["new"] = P.fwd > 0, np.where(P.year < 2021, 0, 1), P.ticker.isin(list(nf))
    for k, row in STATE_BASE_RATES.items():
        x = P[P.state == k]
        g = x[x.new].groupby("half").agg(up=("up", "mean"), ex=("excess", "mean"), n=("up", "size"))
        a = x.groupby("half").agg(up=("up", "mean"), ex=("excess", "mean"), n=("up", "size"))
        off = float((g["up"] - row["p_up_3d"]).abs().max())
        tag = "thin" if min(row["n"]) < 500 else "within 3 points" if off <= .03 else "OFF"
        print(f"E {k}: page {row['p_up_3d']}, new names {g['up'].round(3).tolist()} n {g['n'].tolist()} -> {tag} | all stocks {a['up'].round(3).tolist()}, "
              f"vs SPY % {(100 * a['ex']).round(3).tolist()}, n {a['n'].tolist()}")


def inside(p, col, q):
    return float(((p["r"] >= q[0] * p[col]) & (p["r"] <= q[1] * p[col])).mean())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache")
    ap.add_argument("--new", help="pickle file for the new names (read when it exists)")
    a = ap.parse_args()
    frames, _, earn = cached(a.cache)
    nf, ne = new_names(frames, a.new)
    p = rows(nf, ne)
    say = lambda ok: "PASS" if ok else "FAIL"
    print(len(nf), "new names,", len(p), "rows")

    q = p[~p["flag"] & ~p["xmas"]]
    d, h = halves(q)
    third = h["t"].map(pd.qcut(h.groupby("t")["ATR"].median(), 3, labels=["calm", "middle", "wild"]))
    by = {k: round(float(held(g, Q_PLAIN)), 3) for k, g in h.groupby(third, observed=True)}
    x = held(h, Q_PLAIN)
    print(f"A 3-day range: held {x:.3f} on {len(h)} rows (2012-2020 {held(d, Q_PLAIN):.3f}), thirds {by} -> "
          f"{say(.77 <= x <= .83 and all(.75 <= v <= .85 for v in by.values()))}")
    each = h.groupby("t").apply(lambda g: held(g, Q_PLAIN) if len(g) >= 500 else np.nan, include_groups=False).dropna()
    print(f"   per stock: lowest {each.nsmallest(4).round(2).to_dict()}, highest {each.nlargest(4).round(2).to_dict()}, "
          f"{int(((each >= .75) & (each <= .85)).sum())} of {len(each)} within 75-85%")
    z = h[~h["d"].isna()]
    print(f"   missed below {(z['r'] < Q_PLAIN[0] * z['ATR']).mean():.3f}, above {(z['r'] > Q_PLAIN[1] * z['ATR']).mean():.3f}")

    d, h = halves(p[p["flag"] & p["W"].notna()])
    x = inside(h, "W", Q_REPORT)
    print(f"B report ahead: held {x:.3f} on {len(h)} rows (2012-2020 {inside(d, 'W', Q_REPORT):.3f}) -> {say(.75 <= x <= .85)}")

    for kind, v in level_rows(nf, ne).groupby("kind", sort=False):
        v = v[v["d"] >= "2021-01-01"]
        g = 1 / (1 + np.exp(-design_matrix(v["z"].clip(upper=5).values) @ np.array(TOUCH[kind])))
        t = pd.DataFrame({"p": g, "y": v["y"].values}).groupby(pd.qcut(g, 10, duplicates="drop"), observed=True).mean()
        gap = float((t["p"] - t["y"]).abs().max())
        print(f"C {kind}: said {g.mean():.3f}, happened {v['y'].mean():.3f} on {len(v)} rows, largest gap {gap:.3f} -> {say(gap <= .05)}")

    # try #19
    o = rows(frames, earn)
    o = o[~o["flag"] & ~o["xmas"] & o["own"].notna()]
    o = o[o["d"] < "2020-12-22"]
    n = halves(p[~p["flag"] & ~p["xmas"] & p["own"].notna()])[1].copy()
    mid = o["own"].mean()
    pick = {}
    for w in (.25, .5, 1):
        o["K"] = o["ATR"] * (1 + w * (o["own"] / mid - 1))
        k = np.quantile(o["r"] / o["K"], [.1, .9])
        pick[w] = pinball(o, "K", k).mean(), k
    w = min(pick, key=lambda v: pick[v][0])
    n["K"] = n["ATR"] * (1 + w * (n["own"] / mid - 1))
    base = pinball(n, "ATR", Q_PLAIN)
    g = (base - pinball(n, "K", pick[w][1])).groupby(n["d"].dt.to_period("W")).mean()
    x = inside(n, "K", pick[w][1])
    print(f"#19 own scale: w {w}, quantiles {np.round(pick[w][1], 3).tolist()} | loss {100 * g.mean() / base.mean():+.2f}% better, t {tstat(g):.2f} on {len(g)} weeks, "
          f"held {x:.3f} -> {say(tstat(g) >= 2.5 and .77 <= x <= .83)}")

    states_part(frames, nf)

    import month_range_study as ms  # sets the horizon of range_study to 20 days, so it goes last
    m = ms.rows(nf, ne)
    m = m[m["d"] >= "2021-01-01"]
    x = inside(m, "C", Q_MONTH)
    print(f"D 1-month range: held {x:.3f} on {len(m)} rows -> {say(.77 <= x <= .83)} (horizon {rs.H})")


if __name__ == "__main__":
    main()
