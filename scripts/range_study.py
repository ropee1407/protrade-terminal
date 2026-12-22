"""How wide is a stock's next 3 trading days? Study behind js/stats.js RANGE_Q (run by hand, not by the pipeline).

    python scripts/range_study.py                     # both parts, ~15 years, watchlist + backtest universe
    python scripts/range_study.py --cache prices.pkl  # keep the downloads for a quick re-run

Protocol, fixed before running (2026-12-22, prediction loop try #2): an 80% interval for r = ln(C[t+3]/C[t]) is
[q10, q90 of r/sigma on the design years] x sigma(t). Loss = mean pinball at 10%/90%, divided by the ticker's std of r.
Baseline = ATR14/close x sqrt(3). Challengers, chosen on the design years (2012-2020) only: 20-day volatility,
EWMA 0.94, HAR on 1/5/22-day OHLC variance, HAR + VIX (needs a 1% better design loss than HAR). One look at 2021-2026.

Result (49 tickers, 106,585 design rows, 73,136 holdout rows): HAR won the design years by 0.2% and then lost the
holdout by 0.9% (t -3.3), so it was rejected. The ATR baseline itself held up: 79.2% of closes inside an 80% range,
78-80% in every year, 75-85% for every ticker, 75% when VIX >= 30. A fixed width per ticker covered only 52-85%.
Live ProTrade calls 2026-11-25..12-16: 73% of 173 (14 signal days, so consistent with 80%).
Also measured: a neutral call counts as a hit when |move| <= 0.3 x ATR x sqrt(3); any stock on any day does that
36.6% (design) / 35.3% (holdout) of the time, so ~36% is the chance rate a neutral call has to beat.

Part 2, reports (try #3, protocol fixed before running): stock-days with a report 0-3 trading days ahead (the live
earnings_in_window flag) and at least 4 earlier reports; 44 stocks, 5,440 design and 4,109 holdout rows (1,007 reports).
Candidates: E1 = ATR with its own quantiles; E2 = sqrt(ATR_3d^2 + m^2), m = mean |move| on the last <= 8 reports.
Result: the plain ATR range held only 52% there. E2 won the design years and the one holdout look: 80.4% held, loss 16%
lower (t 9.0 on weekly clusters), 75-84% every year; E1 is the fallback when a stock has too little report history.
Days with no report ahead: the plain range held 80.8% of the 2021-2026 closes.
Close-to-close, today's survivors only. It says how far, never which way. Not advice.
"""
import argparse
import os
import pickle
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import pandas as pd

from base_rate_study import ETFS, load

H = 3
NEUTRAL_BAND_MULT = 0.3
MODELS = {"HAR": ["x1", "x5", "x22"], "HAR+VIX": ["x1", "x5", "x22", "xv"]}


def download():
    import yfinance as yf
    v = yf.download("^VIX", period="15y", interval="1d", auto_adjust=False, progress=False, threads=False)
    if isinstance(v.columns, pd.MultiIndex):
        v.columns = v.columns.get_level_values(0)
    frames = load(15)
    with ThreadPoolExecutor(4) as ex:
        dates = list(ex.map(lambda s: yf.Ticker(s).get_earnings_dates(limit=68), [s for s in frames if s not in ETFS]))
    return frames, v["Close"].dropna(), dict(zip([s for s in frames if s not in ETFS], dates))


def atr_3d(df):
    prev = df["Close"].shift()
    tr = pd.concat([df["High"] - df["Low"], (df["High"] - prev).abs(), (df["Low"] - prev).abs()], axis=1).max(axis=1)
    return tr.ewm(alpha=1 / 14, adjust=False, min_periods=14).mean() / df["Close"] * H ** .5


def pinball(df, m, q):
    out = 0
    for a, k in zip((.1, .9), q):
        e = df["r"] - k * df[m]
        out = out + np.where(e >= 0, a * e, (a - 1) * e)
    return pd.Series(out / 2 / df["scale"].values, index=df.index)


def inside(df, m, q):
    return (df["r"] >= q[0] * df[m]) & (df["r"] <= q[1] * df[m])


def panel(frames, vix):
    rows = []
    for s, df in frames.items():
        o, h, l, c = (np.log(df[k]) for k in ("Open", "High", "Low", "Close"))
        r1 = c.diff()
        day = (o - c.shift()) ** 2 + (0.5 * (h - l) ** 2 - (2 * np.log(2) - 1) * (c - o) ** 2).clip(lower=0)
        day = day.clip(lower=1e-7)  # overnight + Garman-Klass variance of one day
        d = pd.DataFrame({
            "r": c.shift(-H) - c,
            "ATR": atr_3d(df),
            "VOL20": r1.rolling(20).std() * H ** .5,
            "EWMA": ((r1 ** 2).ewm(alpha=.06, adjust=False, min_periods=40).mean() * H) ** .5,
            "x1": np.log(day), "x5": np.log(day.rolling(5).mean()), "x22": np.log(day.rolling(22).mean()),
            "xv": np.log((vix.reindex(df.index) / 100) ** 2 / 252),
            "y": np.log(sum(day.shift(-k) for k in range(1, H + 1))),
        })
        d["t"] = s
        rows.append(d.dropna())
    p = pd.concat(rows)
    p = p[(p[["ATR", "VOL20", "EWMA"]] > 0).all(axis=1)].copy()
    p["scale"] = p.groupby("t")["r"].transform("std")
    return p


def report_windows(idx, lc, e):
    """idx = trading days, lc = log closes, e = get_earnings_dates() -> (day has a report 0-3 trading days ahead,
    mean |move| on the last <= 8 earlier reports or NaN with fewer than 4, [(first close after the report, |move|)])."""
    n = len(idx)
    flag, m, last, done = np.zeros(n, bool), np.full(n, np.nan), None, []
    for ts in (e[e["Reported EPS"].notna()].sort_index().index if e is not None and len(e) else []):
        d = pd.Timestamp(ts.date())
        i = idx.searchsorted(d)
        if (last is not None and (d - last).days < 20) or i >= n or (i == 0 and idx[0] != d):
            continue
        last = d
        a, b = (i, i + 1) if ts.hour >= 12 and idx[i] == d else (i - 1, i)
        past = [x for _, x in done][-8:]
        w = slice(max(0, i - H), i + int(idx[i] == d))
        flag[w] = True
        m[w] = np.mean(past) if len(past) >= 4 else np.nan
        if a >= 0 and b < n:
            done.append((b, abs(lc[b] - lc[a])))
    return flag, m, done


def report_rows(frames, earn, q_plain):
    """-> (rows with a report 0-3 trading days ahead, {period: share of the other days inside the plain range})."""
    rows, quiet = [], []
    for s, df in frames.items():
        c, atr = np.log(df["Close"]), atr_3d(df).values
        r, lc = (c.shift(-H) - c).values, c.values
        idx = df.index.tz_localize(None).normalize()
        flag, m, _ = report_windows(idx, lc, earn.get(s))
        seen = ~np.isnan(r) & ~np.isnan(atr)
        rows += [(s, idx[t], r[t], atr[t], m[t], np.nanstd(r)) for t in np.flatnonzero(flag & seen & ~np.isnan(m))]
        ok = ~flag & seen
        quiet.append(pd.DataFrame({"y": idx[ok].year, "in": (r[ok] >= q_plain[0] * atr[ok]) & (r[ok] <= q_plain[1] * atr[ok])}))
    p = pd.DataFrame(rows, columns=["t", "d", "r", "ATR", "m", "scale"])
    p["E1"], p["E2"] = p["ATR"], np.hypot(p["ATR"], p["m"])
    z = pd.concat(quiet)
    return p, {"design": z[z["y"] <= 2020]["in"].mean(), "holdout": z[z["y"] >= 2021]["in"].mean()}


def reports_part(frames, earn, q_plain):
    p, quiet = report_rows(frames, earn, q_plain)
    design, hold = p[p["d"] < "2020-12-28"], p[p["d"] >= "2021-01-01"]
    q = {"ATR": q_plain, **{m: np.quantile(design["r"] / design[m], [.1, .9]) for m in ("E1", "E2")}}
    on_design = {m: pinball(design, m, q[m]).mean() for m in q}
    win = min(("E1", "E2"), key=on_design.get)
    gain = (pinball(hold, "ATR", q["ATR"]) - pinball(hold, win, q[win])).groupby(hold["d"].dt.to_period("W")).mean()
    print("\nREPORT WITHIN 3 DAYS: rows", len(design), len(hold), "quantiles", {m: np.round(x, 3).tolist() for m, x in q.items()})
    print("design loss", {m: round(float(x), 5) for m, x in on_design.items()}, "->", win,
          f"| holdout weekly t {gain.mean() / (gain.std() / len(gain) ** .5):.2f}")
    print("holdout inside", {m: round(float(inside(hold, m, q[m]).mean()), 3) for m in q},
          "| no report ahead, plain range", {k: round(float(x), 3) for k, x in quiet.items()})


def cached(path):
    if path and os.path.exists(path):
        with open(path, "rb") as f:
            return pickle.load(f)
    data = download()
    if path:
        with open(path, "wb") as f:
            pickle.dump(data, f)
    return data


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", help="pickle file for the downloads (read when it exists)")
    frames, vix, earn = cached(ap.parse_args().cache)
    p = panel(frames, vix)
    design, hold = p[p.index < "2020-12-28"].copy(), p[p.index >= "2021-01-01"].copy()
    for m, xs in MODELS.items():
        beta = np.linalg.lstsq(np.column_stack([np.ones(len(design)), design[xs]]), design["y"], rcond=None)[0]
        for df in (design, hold):
            df[m] = np.exp(.5 * (np.column_stack([np.ones(len(df)), df[xs]]) @ beta))
    names = ["ATR", "VOL20", "EWMA", *MODELS]
    q = {m: np.quantile(design["r"] / design[m], [.1, .9]) for m in names}

    def loss(df, m):
        return pinball(df, m, q[m])

    on_design = {m: loss(design, m).mean() for m in names}
    win = min(("VOL20", "EWMA", "HAR"), key=on_design.get)
    if on_design["HAR+VIX"] < min(.99 * on_design["HAR"], on_design[win]):
        win = "HAR+VIX"
    print("quantiles of r/sigma", {m: x.round(3).tolist() for m, x in q.items()})
    print("design loss", {m: round(float(x), 5) for m, x in on_design.items()}, "-> challenger", win)
    gain = (loss(hold, "ATR") - loss(hold, win)).groupby(level=0).mean()
    t = gain.mean() / (gain.std() / np.sqrt(len(gain) / H))
    print(f"holdout: {win} better than ATR by {100 * gain.mean() / loss(hold, 'ATR').mean():.2f}% (t {t:.2f})")
    for m in ("ATR", win):
        ok = inside(hold, m, q[m])
        by_t = ok.groupby(hold["t"]).mean()
        print(f"{m}: inside {ok.mean():.3f}, tickers {by_t.min():.3f}-{by_t.max():.3f}, by year",
              {int(y): round(float(x), 3) for y, x in ok.groupby(hold.index.year).mean().items()})
    for name, df in (("design", design), ("holdout", hold)):
        print("neutral chance rate", name, round(float((np.expm1(df["r"]).abs() <= NEUTRAL_BAND_MULT * df["ATR"]).mean()), 4))
    reports_part(frames, earn, q["ATR"])


if __name__ == "__main__":
    main()
