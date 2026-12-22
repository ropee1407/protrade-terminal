"""Do calendar effects help a 3-day call on the market?  By hand, not in the daily run:
    python scripts/season_study.py        # S&P 500 closes since 1970 from Yahoo, a few seconds

Protocol, fixed before the first run (try #6 of the prediction loop). A signal at a close belongs to a period when the next
3 sessions all fall inside it (pre-holiday: when one of them is the last session before a weekday market holiday).
  TOM       turn of the month: last session of a month and the first 3 of the next (Lakonishok & Smidt 1988)
  SANTA     last 5 sessions of a year and the first 2 of the next (Hirsch 1972)
  PREHOL    pre-holiday sessions (Ariel 1990)
  LATEDEC   December 15 to the end of the year
Edge = mean 3-day return in the period minus the mean on the days outside all four. t over events (one mean per month,
year or holiday), so the overlapping days of one event count once. Design 1970-2005, holdout 2006-2026.
Two holdout looks: the best design candidate, and SANTA because the AI cites it. Pass = design t >= 2 and holdout t >= 2.24
(two looks) and more up-windows than outside days in both halves.

Result: nothing passed, so no call or base rate uses the calendar.
  LATEDEC  design +0.45% (t 3.9, 36 years) -> holdout +0.36%, t 1.4 on 21 years: not settled either way
  SANTA    design +0.44% (t 2.6) -> holdout +0.07%, t 0.3; up in 52% of windows against 57% of the outside days
  TOM (t 3.8) and PREHOL (t 2.8) looked good on design, holdout not opened here; long_research.py had already found the
  turn of the month gone after 2005 (+0.01% a day).
v4.71 tells the AI not to use these as reasons. Price index without dividends. Not advice.
"""
import numpy as np
import pandas as pd

H = 3


def periods(idx):
    """-> {name: event label per signal day, or None when the day is not in that period}"""
    n = len(idx)
    ym = np.array([d.year * 12 + d.month for d in idx])
    first = np.flatnonzero(np.r_[True, ym[1:] != ym[:-1]])
    tom, santa = np.full(n, -1), np.full(n, -1)
    for i in first[1:]:
        tom[i - 1:i + 3] = ym[i]
        if idx[i].month == 1:
            santa[max(0, i - 5):i + 2] = idx[i].year
    late = np.array([d.year if d.month == 12 and d.day >= 15 else -1 for d in idx])
    pre = np.full(n, -1)
    for i in range(n - 1):
        if np.busday_count(idx[i].date(), idx[i + 1].date()) > 1:
            pre[i] = i
    out = {}
    for name, x in (("TOM", tom), ("SANTA", santa), ("LATEDEC", late)):
        out[name] = [x[t + 1] if t + H < n and x[t + 1] >= 0 and all(x[t + 1:t + H + 1] == x[t + 1]) else None for t in range(n)]
    out["PREHOL"] = [next((pre[k] for k in range(t + 1, t + H + 1) if pre[k] >= 0), None) if t + H < n else None for t in range(n)]
    return out


def main():
    import yfinance as yf
    c = yf.download("^GSPC", start="1969-12-01", interval="1d", auto_adjust=False, progress=False, threads=False)["Close"]
    c = (c.iloc[:, 0] if isinstance(c, pd.DataFrame) else c).dropna()
    r = (np.log(c.shift(-H)) - np.log(c)) * 100
    p = periods(c.index)
    outside = np.array([all(p[k][t] is None for k in p) for t in range(len(c))])
    halves = {"design": (c.index >= "1970-01-01") & (c.index < "2005-12-28"), "holdout": c.index >= "2006-01-01"}

    def stat(name, half):
        ok = halves[half] & r.notna().values
        inside = ok & np.array([x is not None for x in p[name]])
        base = r[ok & outside]
        ev = r[inside].groupby(np.array(p[name], dtype=object)[inside].astype(int)).mean() - base.mean()
        return {"events": len(ev), "edge": round(ev.mean(), 3), "t": round(ev.mean() / (ev.std() / len(ev) ** .5), 2),
                "up": round((r[inside] > 0).mean(), 3), "up_outside": round((base > 0).mean(), 3)}

    design = {k: stat(k, "design") for k in p}
    for k, v in design.items():
        print("design ", k, v)
    best = max(design, key=lambda k: design[k]["t"])
    for k in dict.fromkeys([best, "SANTA"]):
        h, d = stat(k, "holdout"), design[k]
        ok = d["t"] >= 2 and h["t"] >= 2.24 and h["up"] > h["up_outside"] and d["up"] > d["up_outside"]
        print("HOLDOUT", k, h, "->", "PASS" if ok else "FAIL")


if __name__ == "__main__":
    main()
