"""Do Fed decisions and the Christmas week change the next 3 trading days? (run by hand, not by the pipeline)

    python scripts/event_study.py --cache prices.pkl  # shares the cache of range_study.py

Protocol, fixed before running (2026-12-23, prediction loop try #8; 4 candidates, so the bar is |t| >= 2.5):
design 2012-2020, one look at 2021-2026, 49 tickers, days with a company report in the window left out.
  fed   = a scheduled FOMC decision falls on one of the next 3 trading days (dates from federalreserve.gov)
  xmas  = at least 2 of the next 3 trading days fall on Dec 24-31
Width: does the flag's own 10%/90% quantiles of r/ATR (design years) beat the plain range? W1 = fed on all tickers,
W2 = fed on the ETFs only, W3 = xmas on all tickers. Ships only when the pinball loss is better on the holdout with
t >= 2.5 (one value per meeting or per Christmas) AND the plain range misses 80% by 3 points or more in both halves,
on the same side. Direction: D1 = mean 3-day return of all tickers with fed ahead minus the other days; needs
|t| >= 2.5 on the design years and the same sign with |t| >= 2 on the holdout.

Result. W1 failed (loss 0.1% better, t 0.9). W2 failed the bar (t 1.8), though the plain range held only 67.5% of fund closes
around the 48 decisions of 2021-2026 (71% before); see try #13 below. D1 failed: +0.14% vs
+0.19% on other days, then +0.02% vs +0.16%; a Fed meeting ahead is no reason for a direction. W3 passed: the plain range
held 88% (design) and 94% (holdout) of Christmas-week closes; quantiles [-0.626, 0.689] lost 12.6% less (t 5.1, but that is
only 5 Christmases).
Checks after the look: S&P 500 1970-2011 shows a weaker effect (plain 84% against 79% on other days, the narrow range only 71%)
and on the 5 funds the narrow range held 69% / 77%, on the 44 stocks 81% / 87%. So the page uses it for single stocks only;
that split was decided after seeing these numbers, and it is the cautious side. Worst years for the narrow range: 2012 (61%)
and 2018 (71%). The chance formula for levels said too much in all six Christmas cells, but scaling ATR did not fix the bull
stop on the design years, so the page only says so in words. A neutral call comes true by chance 49% / 53% of the time then.
Try #13 (fixed before running, 2026-12-23): W2 again with the same quantiles on the 96 decisions of 2000-2011 (--old), funds only,
same bar, and the own range must hold 75-85%. FAILED, and in the other direction: the plain range held 78% (80% on other days),
the wider one 89%, loss 4% worse (t -2.7). The Fed idea is closed: what 2021-2026 hinted at was not there before.
Today's survivors only. It says how far, never which way. Not advice.
"""
import argparse
import pickle

import numpy as np
import pandas as pd

from base_rate_study import ETFS
from range_study import H, NEUTRAL_BAND_MULT, atr_3d, cached, pinball, report_windows
from touch_study import rows as touch_rows

Q_PLAIN = (-0.815, 0.898)  # js/stats.js RANGE_Q
Q_XMAS = (-0.626, 0.689)  # W3, design years
TOUCH = {"support": (1.4903, -2.3803, 0.2224), "resistance": (1.9771, -2.7595, 0.2638), "stop_bull": (0.4718, -1.7533, 0.0832), "stop_bear": (0.7471, -1.8382, 0.0199)}
# Scheduled FOMC decision days (last day of each meeting), from federalreserve.gov/monetarypolicy/fomccalendars.htm
# read on 2026-12-23. Unscheduled and cancelled meetings are left out. The Fed adds the next year around August.
FOMC_DATES = [
    "2012-01-25", "2012-03-13", "2012-04-25", "2012-06-20", "2012-08-01", "2012-09-13", "2012-10-24", "2012-12-12",
    "2013-01-30", "2013-03-20", "2013-05-01", "2013-06-19", "2013-07-31", "2013-09-18", "2013-10-30", "2013-12-18",
    "2014-01-29", "2014-03-19", "2014-04-30", "2014-06-18", "2014-07-30", "2014-09-17", "2014-10-29", "2014-12-17",
    "2015-01-28", "2015-03-18", "2015-04-29", "2015-06-17", "2015-07-29", "2015-09-17", "2015-10-28", "2015-12-16",
    "2016-01-27", "2016-03-16", "2016-04-27", "2016-06-15", "2016-07-27", "2016-09-21", "2016-11-02", "2016-12-14",
    "2017-02-01", "2017-03-15", "2017-05-03", "2017-06-14", "2017-07-26", "2017-09-20", "2017-11-01", "2017-12-13",
    "2018-01-31", "2018-03-21", "2018-05-02", "2018-06-13", "2018-08-01", "2018-09-26", "2018-11-08", "2018-12-19",
    "2019-01-30", "2019-03-20", "2019-05-01", "2019-06-19", "2019-07-31", "2019-09-18", "2019-10-30", "2019-12-11",
    "2020-01-29", "2020-04-29", "2020-06-10", "2020-07-29", "2020-09-16", "2020-11-05", "2020-12-16",
    "2021-01-27", "2021-03-17", "2021-04-28", "2021-06-16", "2021-07-28", "2021-09-22", "2021-11-03", "2021-12-15",
    "2022-01-26", "2022-03-16", "2022-05-04", "2022-06-15", "2022-07-27", "2022-09-21", "2022-11-02", "2022-12-14",
    "2023-02-01", "2023-03-22", "2023-05-03", "2023-06-14", "2023-07-26", "2023-09-20", "2023-11-01", "2023-12-13",
    "2024-01-31", "2024-03-20", "2024-05-01", "2024-06-12", "2024-07-31", "2024-09-18", "2024-11-07", "2024-12-18",
    "2025-01-29", "2025-03-19", "2025-05-07", "2025-06-18", "2025-07-30", "2025-09-17", "2025-10-29", "2025-12-10",
    "2026-01-28", "2026-03-18", "2026-04-29", "2026-06-17", "2026-07-29", "2026-09-16", "2026-10-28", "2026-12-09",
    "2027-01-27", "2027-03-17", "2027-04-28", "2027-06-09", "2027-07-28", "2027-09-15", "2027-10-27", "2027-11-17",
]


def rows(frames, earn, fed=None):
    fed = pd.DatetimeIndex(fed or FOMC_DATES)
    out = []
    for s, df in frames.items():
        idx = df.index.tz_localize(None).normalize()
        c = np.log(df["Close"])
        r = (c.shift(-H) - c).values
        n = len(idx)
        ahead = np.array([[idx[min(t + k, n - 1)] for k in range(1, H + 1)] for t in range(n)], dtype="datetime64[ns]")
        d = pd.DatetimeIndex(ahead.ravel())
        # a decision counts on its own trading day; group = the meeting or the Christmas it belongs to
        hit = np.isin(ahead, fed.values)
        quiet = ((d.month == 12) & (d.day >= 24)).reshape(ahead.shape).sum(axis=1) >= 2
        meeting = np.where(hit.any(axis=1), ahead[np.arange(n), hit.argmax(axis=1)], np.datetime64("NaT", "ns"))
        flag, _, _ = report_windows(idx, c.values, earn.get(s))
        out.append(pd.DataFrame({"t": s, "d": idx, "r": r, "ATR": atr_3d(df).values, "scale": np.nanstd(r), "report": flag,
                                 "fed": hit.any(axis=1), "meeting": meeting, "xmas": quiet}))
    p = pd.concat(out, ignore_index=True)
    return p[p["r"].notna() & (p["ATR"] > 0) & ~p["report"]]


def halves(p):
    return p[p["d"] < "2020-12-22"], p[p["d"] >= "2021-01-01"]


def held(p, q):
    return ((p["r"] >= q[0] * p["ATR"]) & (p["r"] <= q[1] * p["ATR"])).mean()


def tstat(x):
    return x.mean() / (x.std() / len(x) ** .5)


def width(name, p, group):
    a, b = halves(p)
    q = np.quantile(a["r"] / a["ATR"], [.1, .9])
    gain = (pinball(b, "ATR", Q_PLAIN) - pinball(b, "ATR", q)).groupby(group(b)).mean()
    print(f"{name}: rows {len(a)} / {len(b)}, own quantiles {np.round(q, 3).tolist()} (plain {list(Q_PLAIN)})\n"
          f"   plain range held {held(a, Q_PLAIN):.3f} design, {held(b, Q_PLAIN):.3f} holdout | own range held {held(b, q):.3f}"
          f" | loss {100 * gain.mean() / pinball(b, 'ATR', Q_PLAIN).mean():+.2f}% better, t {tstat(gain):.2f} on {len(gain)} events")

FOMC_OLD = [  # 2000-2011, for --old
    "2000-02-02", "2000-03-21", "2000-05-16", "2000-06-28", "2000-08-22", "2000-10-03", "2000-11-15", "2000-12-19",
    "2001-01-31", "2001-03-20", "2001-05-15", "2001-06-27", "2001-08-21", "2001-10-02", "2001-11-06", "2001-12-11",
    "2002-01-30", "2002-03-19", "2002-05-07", "2002-06-26", "2002-08-13", "2002-09-24", "2002-11-06", "2002-12-10",
    "2003-01-29", "2003-03-18", "2003-05-06", "2003-06-25", "2003-08-12", "2003-09-16", "2003-10-28", "2003-12-09",
    "2004-01-28", "2004-03-16", "2004-05-04", "2004-06-30", "2004-08-10", "2004-09-21", "2004-11-10", "2004-12-14",
    "2005-02-02", "2005-03-22", "2005-05-03", "2005-06-30", "2005-08-09", "2005-09-20", "2005-11-01", "2005-12-13",
    "2006-01-31", "2006-03-28", "2006-05-10", "2006-06-29", "2006-08-08", "2006-09-20", "2006-10-25", "2006-12-12",
    "2007-01-31", "2007-03-21", "2007-05-09", "2007-06-28", "2007-08-07", "2007-09-18", "2007-10-31", "2007-12-11",
    "2008-01-30", "2008-03-18", "2008-04-30", "2008-06-25", "2008-08-05", "2008-09-16", "2008-10-29", "2008-12-16",
    "2009-01-28", "2009-03-18", "2009-04-29", "2009-06-24", "2009-08-12", "2009-09-23", "2009-11-04", "2009-12-16",
    "2010-01-27", "2010-03-16", "2010-04-28", "2010-06-23", "2010-08-10", "2010-09-21", "2010-11-03", "2010-12-14",
    "2011-01-26", "2011-03-15", "2011-04-27", "2011-06-22", "2011-08-09", "2011-09-21", "2011-11-02", "2011-12-13",
]


def xmas_flag(idx):
    """True where at least 2 of the next 3 trading days fall on Dec 24-31."""
    q = pd.Series((idx.month == 12) & (idx.day >= 24), index=idx).astype(int)
    return sum(q.shift(-k) for k in range(1, H + 1)).ge(2).values


def xmas_checks(frames, earn, p):
    x = p[p["xmas"]]
    by = x.groupby(x["d"].dt.year)
    print("each Christmas, own range held:", {int(y): round(float(held(g, Q_XMAS)), 2) for y, g in by})
    print("each Christmas, plain range held:", {int(y): round(float(held(g, Q_PLAIN)), 2) for y, g in by})
    for name, half in zip(("design", "holdout"), halves(p)):
        near = np.expm1(half["r"]).abs() <= NEUTRAL_BAND_MULT * half["ATR"]
        print(f"neutral band hit by chance, {name}: Christmas {near[half['xmas']].mean():.3f}, other days {near[~half['xmas']].mean():.3f}")
    import yfinance as yf
    g = yf.download("^GSPC", start="1969-06-01", end="2012-01-10", auto_adjust=False, progress=False, threads=False)
    if isinstance(g.columns, pd.MultiIndex):
        g.columns = g.columns.get_level_values(0)
    c = np.log(g["Close"])
    s = pd.DataFrame({"r": c.shift(-H) - c, "ATR": atr_3d(g), "x": xmas_flag(g.index)}, index=g.index).dropna()
    s = s[s["ATR"] > 0]
    a, b = s[s["x"]], s[~s["x"]]
    print(f"S&P 500 1970-2011, not used to fit: Christmas ({a.index.year.nunique()} years) plain range held {held(a, Q_PLAIN):.3f}, "
          f"own range {held(a, Q_XMAS):.3f} | other days plain {held(b, Q_PLAIN):.3f}, narrower range {held(b, Q_XMAS):.3f}")
    k = (Q_XMAS[1] - Q_XMAS[0]) / (Q_PLAIN[1] - Q_PLAIN[0])
    t = touch_rows(frames, earn)
    t = t[~t["report"]].merge(x[["t", "d"]], on=["t", "d"])
    for kind, b in TOUCH.items():
        for name, half in zip(("design", "holdout"), halves(t[t["kind"] == kind])):
            said = [(1 / (1 + np.exp(-(b[0] + b[1] * z + b[2] * z * z)))).mean() for z in (half["z"].clip(upper=5), (half["z"] / k).clip(upper=5))]
            print(f"{kind} {name}: said {said[0]:.3f}, with ATR x {k:.2f} {said[1]:.3f}, happened {half['y'].mean():.3f}")


def fed_old(path, earn):
    with open(path, "rb") as f:
        p = rows(pickle.load(f), earn, FOMC_OLD)
    p = p[p["t"].isin(ETFS) & (p["d"] >= "2000-01-01") & (p["d"] < "2012-01-01")]
    x, own = p[p["fed"]], (-0.984, 1.069)
    g = (pinball(x, "ATR", Q_PLAIN) - pinball(x, "ATR", own)).groupby(x["meeting"]).mean()
    print(f"#13 funds 2000-2011: plain range held {held(x, Q_PLAIN):.3f} ({held(p[~p['fed']], Q_PLAIN):.3f} on other days), own {held(x, own):.3f}, "
          f"loss {100 * g.mean() / pinball(x, 'ATR', Q_PLAIN).mean():+.2f}% better, t {tstat(g):.2f} on {len(g)} meetings")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache")
    ap.add_argument("--old", help="1998-2011 prices written by month_range_study.py --old (try #13)")
    a = ap.parse_args()
    frames, _, earn = cached(a.cache)
    if a.old:
        return fed_old(a.old, earn)
    p = rows(frames, earn)
    for name, half in zip(("design", "holdout"), halves(p)):
        rest = half[~half["fed"] & ~half["xmas"]]
        print(name, "ordinary days: plain range held", round(float(held(rest, Q_PLAIN)), 3), "rows", len(rest))
    width("W1 fed, all", p[p["fed"]], lambda x: x["meeting"])
    width("W2 fed, ETFs", p[p["fed"] & p["t"].isin(ETFS)], lambda x: x["meeting"])
    width("W3 xmas", p[p["xmas"]], lambda x: x["d"].dt.year)
    for name, half in zip(("design", "holdout"), halves(p)):
        day = half.groupby("d").agg(r=("r", "mean"), fed=("fed", "max"), m=("meeting", "max"))
        ev, other = day[day["fed"]].groupby("m")["r"].mean(), day[~day["fed"]]["r"].mean()
        print(f"D1 {name}: fed ahead {100 * ev.mean():+.2f}% vs {100 * other:+.2f}% on other days, t {tstat(ev - other):.2f} ({len(ev)} meetings)")
    print()
    xmas_checks(frames, earn, p)


if __name__ == "__main__":
    main()
