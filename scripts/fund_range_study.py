"""Do the ranges and level chances hold for funds? (run by hand, not by the pipeline)

    python scripts/fund_range_study.py --cache prices.pkl --funds funds.pkl   # price cache of range_study.py; funds.pkl is made here

5 of the 13 watchlist names are funds, but 44 of the 49 tickers behind every formula were single stocks.

Protocol, fixed before any of these prices was downloaded (2026-12-23, prediction loop try #25). 25 US stock funds no study had
used (broad, style, sector, dividend) and the 5 watchlist funds (SPY QQQ DIA SCHD VGT). Christmas week left out.
Step 1, live formulas on the 25 funds, 2021-2026:
  A  3-day range held 77-83%      C  no tenth of the level chances more than 5 points off      D  1-month range held 77-83%
Step 2, only for the parts that fail: the same formula with its own numbers from the 25 funds in 2012-2020 (A and D: the 10%/90%
quantiles, C: the three curve numbers per level), judged on the 5 watchlist funds in 2021-2026. They replace the live ones on
funds only when
  A, D  the pinball loss is lower with t >= 2.5 (one value per week; D per 4 weeks) and the range holds 75-85%
  C     the Brier score is lower and no tenth is more than 5 points off, for each level on its own

#26, fixed after #25 and before running: the own curves for support and stop_bull missed that bar by 0.2 and 0.5 points on five
funds that move together. The same curves, frozen, are judged on two larger sets they have not met: the 25 funds in 2021-2026,
and every fund of the 30 with prices in 2000-2011. A level takes its own curve on funds only when on both sets no tenth is more
than 5 points off and the Brier score is lower than the live one.

Result. #25: A 77.4% (76.1% on the watchlist funds, stocks 81%), D 79.2%, resistance and stop_bear pass; support (8 points off, 12 on
the watchlist funds) and stop_bull (10) FAIL, and their own curves just missed on the five. #26: support PASS (2.1 and 3.7 points
off), live on funds since v4.81. stop_bull FAIL by 0.4 points (5.4 and 1.3), so the page shows no number for it on funds. Funds
fall to a level more often than a stock at the same distance in ATRs. Not advice.
"""
import argparse
import os
import pickle
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import pandas as pd

from base_rate_study import ETFS
import range_study as rs
from event_study import Q_PLAIN, tstat
from new_names_study import Q_MONTH, TOUCH, inside, rows
from range_study import cached, pinball
from touch_study import design_matrix, fit, rows as level_rows

FUNDS = "IWM MDY VTI RSP OEF VUG VTV IWF IWD VYM DVY VIG SDY XLB XLE XLF XLI XLK XLP XLU XLV XLY SMH IBB IYR".split()


def prices(path):
    if path and os.path.exists(path):
        return pd.read_pickle(path)
    import yfinance as yf
    with ThreadPoolExecutor(6) as ex:
        got = ex.map(lambda s: (s, yf.Ticker(s).history(period="15y", auto_adjust=True)[["Open", "High", "Low", "Close"]].dropna()), FUNDS)
        out = {s: df for s, df in got if len(df) > 300}
    if path:
        pd.to_pickle(out, path)
    return out


def early(p):
    return p[p["d"] < "2020-12-22"]


def late(p):
    return p[p["d"] >= "2021-01-01"]


def curve(z, b):
    return 1 / (1 + np.exp(-design_matrix(np.minimum(5, z)) @ np.array(b)))


def gap(said, y):
    t = pd.DataFrame({"p": said, "y": y}).groupby(pd.qcut(said, 10, duplicates="drop"), observed=True).mean()
    return float((t["p"] - t["y"]).abs().max())


def range_part(name, f, w, col, q, step):
    x = inside(late(f), col, q)
    ok = .77 <= x <= .83
    print(f"{name}: live range held {x:.3f} on the 25 funds 2021-2026 ({inside(early(f), col, q):.3f} on 2012-2020), "
          f"{inside(late(w), col, q):.3f} on the 5 watchlist funds -> {'PASS' if ok else 'FAIL'}")
    if ok:
        return
    e, h = early(f), late(w)
    own = np.quantile(e["r"] / e[col], [.1, .9])
    base, new = pinball(h, col, q), pinball(h, col, own)
    g = (base - new).groupby(h["d"].dt.to_period("W").dt.start_time.astype("int64") // (step * 7 * 86400 * 10 ** 9)).mean()
    y = inside(h, col, own)
    print(f"   own quantiles {np.round(own, 3).tolist()} (live {list(q)}): loss {100 * g.mean() / base.mean():+.2f}% better, t {tstat(g):.2f} on {len(g)} periods, "
          f"held {y:.3f} -> {'REPLACE' if tstat(g) >= 2.5 and .75 <= y <= .85 else 'keep the live range'}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache")
    ap.add_argument("--funds", help="pickle file for the 25 funds (read when it exists)")
    ap.add_argument("--old", help="pickle file for the 1998-2011 prices of all 30 (made when missing)")
    a = ap.parse_args()
    watch = {s: f for s, f in cached(a.cache)[0].items() if s in ETFS}
    funds = prices(a.funds)
    f, w = rows(funds, {}), rows(watch, {})
    print(len(funds), "funds,", len(f), "rows; watchlist funds", sorted(watch))
    range_part("A 3-day", f[~f["xmas"]], w[~w["xmas"]], "ATR", Q_PLAIN, 1)

    lf, lw = level_rows(funds, {}), level_rows(watch, {})
    for kind, b in TOUCH.items():
        x, y = lf[lf["kind"] == kind], lw[lw["kind"] == kind]
        h = late(x)
        said = curve(h["z"].values, b)
        off = gap(said, h["y"].values)
        print(f"C {kind}: said {said.mean():.3f}, happened {h['y'].mean():.3f} on the 25 funds, largest gap {off:.3f} -> {'PASS' if off <= .05 else 'FAIL'}")
        if off > .05:
            own = fit(np.minimum(5, early(x)["z"].values), early(x)["y"].values)
            v = late(y)
            live, new = curve(v["z"].values, b), curve(v["z"].values, own)
            gain = float(np.mean((live - v["y"]) ** 2) - np.mean((new - v["y"]) ** 2))
            print(f"   own curve {np.round(own, 4).tolist()} on the 5: happened {v['y'].mean():.3f}, live {live.mean():.3f} (gap {gap(live, v['y'].values):.3f}), "
                  f"own {new.mean():.3f} (gap {gap(new, v['y'].values):.3f}), Brier {gain:+.5f} better -> "
                  f"{'REPLACE' if gain > 0 and gap(new, v['y'].values) <= .05 else 'keep the live curve'}")

    import month_range_study as ms
    rs.H = 3  # month_range_study sets it to 20
    lo = level_rows(ms.old_prices(sorted(FUNDS + list(ETFS)), a.old), {}) if a.old else None
    for kind in ("support", "stop_bull") if a.old else ():
        x = lf[lf["kind"] == kind]
        own, ok, txt = fit(np.minimum(5, early(x)["z"].values), early(x)["y"].values), True, []
        o = lo[(lo["kind"] == kind) & (lo["d"] >= "2000-01-01") & (lo["d"] < "2012-01-01")]
        for name, v in (("25 funds 2021-2026", late(x)), (f"{o['t'].nunique()} funds 2000-2011", o)):
            y, live, new = v["y"].values, curve(v["z"].values, TOUCH[kind]), curve(v["z"].values, own)
            gain = float(np.mean((live - y) ** 2) - np.mean((new - y) ** 2))
            ok &= gap(new, y) <= .05 and gain > 0
            txt.append(f"{name}: happened {y.mean():.3f}, live {live.mean():.3f} (gap {gap(live, y):.3f}), own {new.mean():.3f} (gap {gap(new, y):.3f}), Brier {gain:+.5f} better")
        print(f"#26 {kind} {np.round(own, 4).tolist()} | {' | '.join(txt)} -> {'PASS' if ok else 'FAIL'}")

    rs.H = ms.DAYS  # sets the horizon of range_study to 20 days, so it goes last
    range_part("D 1-month", ms.rows(funds, {}), ms.rows(watch, {}), "C", Q_MONTH, 4)


if __name__ == "__main__":
    main()
