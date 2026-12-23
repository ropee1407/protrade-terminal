"""Should the 3-day range around a report depend on when the news reaches the price? (run by hand, not by the pipeline)

    python scripts/report_day_study.py --cache prices.pkl --new new.pkl   # caches of range_study.py and new_names_study.py

Since v4.69 every day with a report 0-3 trading days ahead gets one wide range. But a report after the close of day 3 moves the
price on day 4, outside the window, and those days sit in the same average as the days that do contain the move. Day 0 of an
after-close report held only 72.5% (seen in report_time_study.py, not fixed then).

Protocol, fixed before running (2026-12-23, prediction loop try #22, one candidate). k = trading days until the first close that
holds the news. OLD = the live rule: RANGE_Q_EARN on hypot(ATR, usual report move) for every such day. NEW:
  k = 1..3  own 10%/90% quantiles on the same width, set on the first 44 stocks in 2012-2020
  k = 4     the plain range (the news comes after the window)
Days with k = 0 are left out: they already use the plain range (v4.76). 4+ earlier reports needed. Judged on the 121 names of
new_names_study.py. Ships only when
  1. pinball loss over all these days is lower on 2021-2026 with t >= 2.5 (one value per week), and also lower on 2012-2020
  2. on 2021-2026 NEW holds 77-83% for k = 1..3, and 75-85% for k = 4
The level chances follow the same split (k = 4 plain, k = 1..3 with the factor NEW quantiles / plain quantiles instead of 1.31)
only when, on 2021-2026, no level gets a worse Brier score and no tenth is more than 5 points off.

#23, fixed after #22 and before running: the live level chances were up to 11 points too high for resistance around reports, and
the split above did not cure it (9). A report moves the price in one jump, not step by step, so k = 1..3 gets its own curve per
level, fitted on the first 44 stocks in 2012-2020 with distance / (width of NEW / sqrt 3); k = 4 uses the plain curve. A level
takes it only when, on the 121 names in 2012-2020 and in 2021-2026 alike, no tenth of all these days is more than 5 points off
and the Brier score is lower than the live one.

Result. #22 range: PASS, live since v4.80. On the 121 names the loss is 4.4% lower on 2021-2026 (t 7.7) and 3.7% on 2012-2020
(t 7.3). k = 1..3 held 78.9% (live rule 73.7%), k = 4 held 78.1% with the plain range (live rule 97.4%). The time of day is a guess
from past reports; "after the close" was right 97.5% of 1,618 times (bar 95%, set before counting). #22 levels: FAIL, resistance
was still 9 points off. #23: only stop_bear passed; support, resistance and stop_bull missed by 1, 2 and 0.3 points. So support and
the stops keep the live curve (at most 5.5 points off here) and the page shows no chance for resistance around a report. Not advice.
"""
import argparse
import pickle

import numpy as np
import pandas as pd

from base_rate_study import ETFS
from event_study import Q_PLAIN, tstat
from new_names_study import Q_REPORT, TOUCH
from range_study import H, atr_3d, cached, pinball, report_windows
from touch_study import N, STOP, design_matrix, fit as fit_curve, next3

OLD_K = 1.31


def rows(frames, earn):
    out = []
    for s, df in frames.items():
        if s in ETFS:
            continue
        idx = df.index.tz_localize(None).normalize()
        close, lc, a3 = df["Close"], np.log(df["Close"]), atr_3d(df)
        flag, m, done = report_windows(idx, lc.values, earn.get(s))
        k = np.full(len(idx), 9)
        for b, _ in done:
            for j in range(0, H + 2):
                if b - j >= 0 and flag[b - j]:
                    k[b - j] = j
        r = lc.shift(-H) - lc
        atr = a3 / H ** .5 * close
        sup, res = df["Low"].rolling(N).min(), df["High"].rolling(N).max()
        oc = df[["Open", "Close"]]
        d = pd.DataFrame({"t": s, "d": idx, "k": k, "r": r.values, "ATR": a3.values, "W": np.hypot(a3.values, m), "scale": np.nanstd(r)})
        for kind, level, far, down in (("support", sup, next3(df["Low"], "min"), True), ("resistance", res, next3(df["High"], "max"), False),
                                       ("stop_bull", sup - STOP * atr, next3(oc.min(axis=1), "min"), True),
                                       ("stop_bear", res + STOP * atr, next3(oc.max(axis=1), "max"), False)):
            d["z_" + kind] = np.abs(np.log(level / close)).values
            d["y_" + kind] = ((far <= level) if down else (far >= level)).values.astype(float)
        out.append(d[flag & (k >= 1) & (k <= H + 1)])
    return pd.concat(out, ignore_index=True).dropna()


def after_close_guess(earn, since="2021-01-01"):
    """How often "after the close" is right when 75%+ of a stock's last <= 8 reports (4+ known) came then: (right, guesses, reports)."""
    right = n = total = 0
    for e in earn.values():
        if e is None or not len(e):
            continue
        amc = [(ts, ts.hour >= 12) for ts in e[e["Reported EPS"].notna()].sort_index().index if ts.hour or ts.minute]
        for i, (ts, late) in enumerate(amc):
            past = [x for _, x in amc[max(0, i - 8):i]]
            if ts.tz_localize(None) >= pd.Timestamp(since) and len(past) >= 4:
                total += 1
                if sum(past) / len(past) >= .75:
                    n, right = n + 1, right + late
    return right, n, total


def loss(p, new):
    """Pinball loss per row of the live rule and of the new one."""
    late = (p["k"] == H + 1).values
    return pinball(p, "W", Q_REPORT), pd.Series(np.where(late, pinball(p, "ATR", Q_PLAIN), pinball(p, "W", new)), p.index)


def held(p, col, q):
    return float(((p["r"] >= q[0] * p[col]) & (p["r"] <= q[1] * p[col])).mean())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache")
    ap.add_argument("--new")
    a = ap.parse_args()
    frames, _, earn = cached(a.cache)
    first = rows(frames, earn)
    with open(a.new, "rb") as f:
        names = rows(*pickle.load(f))
    fit = first[(first["d"] < "2020-12-22") & (first["k"] <= H)]
    q = np.quantile(fit["r"] / fit["W"], [.1, .9])
    factor = float(np.mean(np.abs(q) / np.abs(Q_PLAIN)))
    print(f"NEW quantiles for k = 1..3: {np.round(q, 3).tolist()} (live {list(Q_REPORT)}), level factor {factor:.2f} (live {OLD_K}), set on {len(fit)} rows")
    gains = {}
    for label, p in (("121 names 2012-2020", names[names["d"] < "2020-12-22"]), ("121 names 2021-2026", names[names["d"] >= "2021-01-01"]),
                     ("first 44 2021-2026 (information)", first[first["d"] >= "2021-01-01"])):
        o, n = loss(p, q)
        g = (o - n).groupby(p["d"].dt.to_period("W")).mean()
        near, late = p[p["k"] <= H], p[p["k"] == H + 1]
        gains[label] = g.mean(), tstat(g), held(near, "W", q), held(late, "ATR", Q_PLAIN)
        print(f"{label}: {len(near)} + {len(late)} rows, loss {100 * g.mean() / o.mean():+.2f}% better, t {tstat(g):.2f} | "
              f"k 1-3 held {held(near, 'W', Q_REPORT):.3f} live, {held(near, 'W', q):.3f} new | k 4 held {held(late, 'W', Q_REPORT):.3f} live, {held(late, 'ATR', Q_PLAIN):.3f} plain")
        print("   new range by day:", {f"k{j}": round(held(p[p['k'] == j], "W", q), 3) for j in range(1, H + 1)})
    late = gains["121 names 2021-2026"]
    ok = late[1] >= 2.5 and gains["121 names 2012-2020"][0] > 0 and .77 <= late[2] <= .83 and .75 <= late[3] <= .85
    with open(a.new, "rb") as f:
        r, n, total = after_close_guess({**earn, **pickle.load(f)[1]})
    print(f"guess 'after the close' from past times: right {r} of {n} ({100 * r / n:.1f}%, bar 95%), {total} reports in all")
    print("RANGE ->", "PASS" if ok else "FAIL")

    p = names[names["d"] >= "2021-01-01"]
    far = (p["k"] == H + 1).values
    good = True
    for kind, b in TOUCH.items():
        y = p["y_" + kind].values
        said = {}
        for name, w in (("live", OLD_K * p["W"].values), ("new", np.where(far, p["ATR"], factor * p["W"]))):
            z = np.minimum(5, p["z_" + kind].values / (w / H ** .5))
            said[name] = 1 / (1 + np.exp(-design_matrix(z) @ np.array(b)))
        t = pd.DataFrame({"p": said["new"], "y": y}).groupby(pd.qcut(said["new"], 10, duplicates="drop"), observed=True).mean()
        gap, brier = float((t["p"] - t["y"]).abs().max()), {k: float(np.mean((v - y) ** 2)) for k, v in said.items()}
        good &= gap <= .05 and brier["new"] <= brier["live"]
        print(f"   {kind}: happened {y.mean():.3f}, said {said['live'].mean():.3f} live, {said['new'].mean():.3f} new | Brier {brier['live']:.5f} -> {brier['new']:.5f}, largest gap {gap:.3f}")
    print("LEVELS ->", "PASS" if good else "FAIL")

    chance = lambda dist, w, b: 1 / (1 + np.exp(-design_matrix(np.minimum(5, dist / (w / H ** .5))) @ np.array(b)))
    for kind, plain in TOUCH.items():
        b = fit_curve(np.minimum(5, fit["z_" + kind].values / (fit["W"].values / H ** .5)), fit["y_" + kind].values)
        ok, txt = True, []
        for x in (names[names["d"] < "2020-12-22"], names[names["d"] >= "2021-01-01"]):
            y, dist = x["y_" + kind].values, x["z_" + kind].values
            new = np.where(x["k"] == H + 1, chance(dist, x["ATR"].values, plain), chance(dist, x["W"].values, b))
            live = chance(dist, OLD_K * x["W"].values, plain)
            t = pd.DataFrame({"p": new, "y": y}).groupby(pd.qcut(new, 10, duplicates="drop"), observed=True).mean()
            gap, gain = float((t["p"] - t["y"]).abs().max()), float(np.mean((live - y) ** 2) - np.mean((new - y) ** 2))
            ok &= gap <= .05 and gain > 0
            txt.append(f"said {new.mean():.3f}, happened {y.mean():.3f}, largest gap {gap:.3f}, Brier {gain:+.5f} better")
        print(f"#23 {kind}: b {np.round(b, 4).tolist()} | {' | '.join(txt)} -> {'PASS' if ok else 'FAIL'}")


if __name__ == "__main__":
    main()
