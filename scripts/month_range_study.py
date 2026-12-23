"""How wide is the next month? Study behind quant_features.month_range (run by hand, not by the pipeline).

    python scripts/month_range_study.py --cache prices.pkl   # shares the cache of range_study.py

Protocol, fixed before running (2026-12-23, prediction loop try #10): an 80% range for r = ln(C[t+20]/C[t]), 49 tickers, quantiles
from 2012-2020, one look at 2021-2026. All widths are per 20 trading days (x sqrt(20)).
  A = ATR14/close, as in the 3-day range
  B = root mean square of A and its own 1-year average (volatility drifts back to normal within a month)
  C = B, plus the stock's average past report move (root of squares) when a report is 0-20 trading days ahead
The design years pick the lowest pinball loss. The winner replaces A only when it beats A on the holdout with t >= 2 (one value
per calendar month). Whatever is left goes on the page only when the holdout range held 77-83% overall, 70-90% in every
year, and 75-85% for funds and for stocks taken apart. Otherwise nothing is shown.

Result: C won the design years and beat A on the holdout (loss 1.1% lower, t 2.6), but its range held 76.8% of closes, 0.2 points
under the bar -> nothing is shown. Years 71% (2026) to 82% (2021), funds 78.9%, stocks 76.6%. A held 77.5% and would have met the
coverage bar, but the rule had already replaced it, and going back after seeing this would make the bar meaningless.
Do not refit on 2021-2026. A new try needs data nobody has looked at: closes after 2026-12-23, or years before 2012.

Second try (#11, fixed before the older prices were downloaded, 2026-12-23): C with its 2012-2020 quantiles exactly as they are, on
the same tickers in 2000-2011 (--old). Report dates go back to about 2009, so C is mostly B there. It goes on the page only when
it held 77-83% of all closes, 75-85% for funds and for stocks, 70-90% in at least 10 of the 12 years and never under 60%. The
page must then quote the share held in both unseen periods together (2000-2011 and 2021-2026), not the target.

Result: PASS, 81.8% of 118,550 closes held (funds 80.3%, stocks 81.9%), 76% in 2008, 11 of 12 years inside 70-90% (2009: 92.5%).
With 2021-2026 it is 79.9%; the page quotes the two periods side by side. 43 tickers that still exist today, so real life was
harsher. It says how far, never which way. Not advice.
"""
import argparse
import os
import pickle
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import pandas as pd

import range_study as rs
from base_rate_study import ETFS

DAYS = 20
rs.H = DAYS  # atr_3d and report_windows then work on 20 days


def rows(frames, earn):
    out = []
    for s, df in frames.items():
        idx = df.index.tz_localize(None).normalize()
        c = np.log(df["Close"])
        a = rs.atr_3d(df)
        b = np.sqrt((a ** 2 + a.rolling(252, min_periods=200).mean() ** 2) / 2)
        flag, m, _ = rs.report_windows(idx, c.values, earn.get(s))
        known = flag & ~np.isnan(m)
        r = (c.shift(-DAYS) - c).values
        out.append(pd.DataFrame({"t": s, "d": idx, "r": r, "A": a.values, "B": b.values, "scale": np.nanstd(r), "known": known,
                                 "C": np.where(known, np.hypot(b.values, np.nan_to_num(m)), b.values)}))
    p = pd.concat(out, ignore_index=True).dropna()
    return p[p["A"] > 0]


def old_prices(symbols, path):
    if os.path.exists(path):
        with open(path, "rb") as f:
            return pickle.load(f)
    import yfinance as yf

    def one(s):
        try:
            return s, yf.Ticker(s).history(start="1998-06-01", end="2012-02-10", auto_adjust=True)[["Open", "High", "Low", "Close"]].dropna()
        except Exception as e:
            print("no old prices for", s, e)
            return s, None
    with ThreadPoolExecutor(6) as ex:
        out = {s: df for s, df in ex.map(one, symbols) if df is not None and len(df) > 300}
    with open(path, "wb") as f:
        pickle.dump(out, f)
    return out


def verdict_old(o, h, q):
    ok, fund = rs.inside(o, "C", q), o["t"].isin(ETFS)
    by_y = ok.groupby(o["d"].dt.year).mean()
    both = pd.concat([ok, rs.inside(h, "C", q)]).mean()
    good = (.77 <= ok.mean() <= .83 and all(.75 <= x <= .85 for x in (ok[fund].mean(), ok[~fund].mean()))
            and by_y.between(.70, .90).sum() >= 10 and by_y.min() >= .60)
    print(f"2000-2011: {len(o)} rows, {o['t'].nunique()} tickers, C held {ok.mean():.3f} | funds {ok[fund].mean():.3f}, stocks {ok[~fund].mean():.3f}",
          f"| below {(o['r'] < q[0] * o['C']).mean():.3f}, above {(o['r'] > q[1] * o['C']).mean():.3f} | with 2021-2026 {both:.3f} -> {'PASS' if good else 'FAIL'}")
    print("by year", {int(y): round(float(x), 3) for y, x in by_y.items()})


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache")
    ap.add_argument("--old", help="pickle file for the 1998-2011 prices (try #11)")
    a = ap.parse_args()
    frames, _, earn = rs.cached(a.cache)
    p = rows(frames, earn)
    d, h = p[p["d"] < "2020-12-01"], p[p["d"] >= "2021-01-01"]
    q = {m: np.quantile(d["r"] / d[m], [.1, .9]) for m in "ABC"}
    on_design = {m: rs.pinball(d, m, q[m]).mean() for m in q}
    win = min(q, key=on_design.get)
    print("rows", len(d), len(h), "quantiles", {m: x.round(3).tolist() for m, x in q.items()})
    print("design loss", {m: round(float(x), 5) for m, x in on_design.items()}, "->", win)
    if win != "A":
        g = (rs.pinball(h, "A", q["A"]) - rs.pinball(h, win, q[win])).groupby(h["d"].dt.to_period("M")).mean()
        print(f"holdout: {win} better than A by {100 * g.mean() / rs.pinball(h, 'A', q['A']).mean():.2f}%, t {g.mean() / (g.std() / len(g) ** .5):.2f} on {len(g)} months")
    for m in dict.fromkeys(("A", win)):
        ok = rs.inside(h, m, q[m])
        fund = h["t"].isin(ETFS)
        by_t = ok.groupby(h["t"]).mean()
        print(f"{m}: held {ok.mean():.3f} | funds {ok[fund].mean():.3f}, stocks {ok[~fund].mean():.3f} | tickers {by_t.min():.2f}-{by_t.max():.2f} | by year",
              {int(y): round(float(x), 3) for y, x in ok.groupby(h["d"].dt.year).mean().items()},
              f"| below {(h['r'] < q[m][0] * h[m]).mean():.3f}, above {(h['r'] > q[m][1] * h[m]).mean():.3f}")
    if a.old:
        o = rows(old_prices(sorted(frames), a.old), earn)
        verdict_old(o[(o["d"] >= "2000-01-01") & (o["d"] < "2012-01-01")], h, q["C"])


if __name__ == "__main__":
    main()
