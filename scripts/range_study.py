"""How wide is a stock's next 3 trading days? Study behind js/stats.js RANGE_Q (run by hand, not by the pipeline).

    python scripts/range_study.py        # ~15 years, watchlist + backtest universe, downloads from Yahoo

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
Close-to-close, today's survivors only, no earnings adjustment. It says how far, never which way. Not advice.
"""
import numpy as np
import pandas as pd

from base_rate_study import load

H = 3
NEUTRAL_BAND_MULT = 0.3
MODELS = {"HAR": ["x1", "x5", "x22"], "HAR+VIX": ["x1", "x5", "x22", "xv"]}


def panel(frames, vix):
    rows = []
    for s, df in frames.items():
        o, h, l, c = (np.log(df[k]) for k in ("Open", "High", "Low", "Close"))
        prev, r1 = df["Close"].shift(), c.diff()
        day = (o - c.shift()) ** 2 + (0.5 * (h - l) ** 2 - (2 * np.log(2) - 1) * (c - o) ** 2).clip(lower=0)
        day = day.clip(lower=1e-7)  # overnight + Garman-Klass variance of one day
        tr = pd.concat([df["High"] - df["Low"], (df["High"] - prev).abs(), (df["Low"] - prev).abs()], axis=1).max(axis=1)
        d = pd.DataFrame({
            "r": c.shift(-H) - c,
            "ATR": tr.ewm(alpha=1 / 14, adjust=False, min_periods=14).mean() / df["Close"] * H ** .5,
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


def main():
    import yfinance as yf
    v = yf.download("^VIX", period="15y", interval="1d", auto_adjust=False, progress=False, threads=False)
    if isinstance(v.columns, pd.MultiIndex):
        v.columns = v.columns.get_level_values(0)
    p = panel(load(15), v["Close"].dropna())
    design, hold = p[p.index < "2020-12-28"].copy(), p[p.index >= "2021-01-01"].copy()
    for m, xs in MODELS.items():
        beta = np.linalg.lstsq(np.column_stack([np.ones(len(design)), design[xs]]), design["y"], rcond=None)[0]
        for df in (design, hold):
            df[m] = np.exp(.5 * (np.column_stack([np.ones(len(df)), df[xs]]) @ beta))
    names = ["ATR", "VOL20", "EWMA", *MODELS]
    q = {m: np.quantile(design["r"] / design[m], [.1, .9]) for m in names}

    def loss(df, m):
        out = 0
        for a, k in zip((.1, .9), q[m]):
            e = df["r"] - k * df[m]
            out = out + np.where(e >= 0, a * e, (a - 1) * e)
        return pd.Series(out / 2 / df["scale"].values, index=df.index)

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
        inside = (hold["r"] >= q[m][0] * hold[m]) & (hold["r"] <= q[m][1] * hold[m])
        by_t = inside.groupby(hold["t"]).mean()
        print(f"{m}: inside {inside.mean():.3f}, tickers {by_t.min():.3f}-{by_t.max():.3f}, by year",
              {int(y): round(float(x), 3) for y, x in inside.groupby(hold.index.year).mean().items()})
    for name, df in (("design", design), ("holdout", hold)):
        print("neutral chance rate", name, round(float((np.expm1(df["r"]).abs() <= NEUTRAL_BAND_MULT * df["ATR"]).mean()), 4))


if __name__ == "__main__":
    main()
