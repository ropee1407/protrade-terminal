"""Has today's report already come out by the close? (run by hand, not by the pipeline)

    python scripts/report_time_study.py --cache prices.pkl   # shares the cache of range_study.py

The calendar gives a report date without a time, so on the report day itself (day 0) the pipeline treats every report as still
to come: wide 3-day range, confidence cap, a warning on the page. For a company that reports before the open that is wrong,
the news is already in the close.

Protocol, fixed before running (2026-12-23, prediction loop try #12). Guess the time from the stock's own last <= 8 reports:
"before the open" when at least 4 of them have a known time and 75% or more came before the open. Ships only when on 2021-2026
  1. the guess "before the open" was right at least 95% of the time, and
  2. on those day-0 closes the plain 3-day range held 75-85% while the report range held more than 85%.
2012-2020 is printed too but decides nothing: no number is fitted here.

Result: PASS. Right 99.7% of 600 guesses (26 stocks); the plain range held 75.0%, just on the bar, the report range 93.8%. So a
report that came before today's open is no longer treated as ahead (events.reported_before_open, v4.76). Seen on the way, not
fixed: on day 0 of a report still to come after the close the report range held 72.5%, so it is a little narrow there.
"""
import argparse

import numpy as np
import pandas as pd

from range_study import H, atr_3d, cached

Q_PLAIN, Q_EARN = (-0.815, 0.898), (-1.073, 1.174)  # js/stats.js


def day0(frames, earn):
    out = []
    for s, e in earn.items():
        if e is None or not len(e):
            continue
        df = frames[s]
        idx, c, atr = df.index.tz_localize(None).normalize(), np.log(df["Close"]).values, atr_3d(df).values
        past, last = [], None  # (before the open?, |move|)
        for ts in e[e["Reported EPS"].notna()].sort_index().index:
            d = pd.Timestamp(ts.date())
            i = idx.searchsorted(d)
            if (last is not None and (d - last).days < 20) or i >= len(idx) or idx[i] != d:
                continue
            last = d
            bmo = None if (ts.hour, ts.minute) == (0, 0) else ts.hour < 12
            known = [b for b, _ in past[-8:] if b is not None]
            a, b = (i - 1, i) if bmo else (i, i + 1)
            if len(known) >= 4 and bmo is not None and i + H < len(idx) and atr[i] > 0:
                out.append({"t": s, "y": d.year, "bmo": bmo, "guess": np.mean(known) >= .75, "r": c[i + H] - c[i], "ATR": atr[i],
                            "m": np.mean([x for _, x in past[-8:]])})
            if a >= 0 and b < len(idx):
                past.append((bmo, abs(c[b] - c[a])))
    return pd.DataFrame(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache")
    frames, _, earn = cached(ap.parse_args().cache)
    p = day0(frames, earn)
    w = np.hypot(p["ATR"], p["m"])
    p["plain"] = (p["r"] >= Q_PLAIN[0] * p["ATR"]) & (p["r"] <= Q_PLAIN[1] * p["ATR"])
    p["wide"] = (p["r"] >= Q_EARN[0] * w) & (p["r"] <= Q_EARN[1] * w)
    for name, x in (("2012-2020", p[p["y"] <= 2020]), ("2021-2026", p[p["y"] >= 2021])):
        g, o = x[x["guess"]], x[~x["guess"]]
        print(f"{name}: {len(x)} report days, {x['bmo'].mean():.0%} before the open | guessed before the open {len(g)} ({g['t'].nunique()} stocks), "
              f"right {g['bmo'].mean():.3f} | plain range held {g['plain'].mean():.3f}, report range {g['wide'].mean():.3f}")
        print(f"   not guessed: {len(o)}, before the open anyway {o['bmo'].mean():.3f} | plain range held {o['plain'].mean():.3f}, report range {o['wide'].mean():.3f}")
    g = p[(p["y"] >= 2021) & p["guess"]]
    ok = g["bmo"].mean() >= .95 and .75 <= g["plain"].mean() <= .85 and g["wide"].mean() > .85
    print("->", "PASS" if ok else "FAIL")


if __name__ == "__main__":
    main()
