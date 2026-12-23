"""Does a model that weighs many signals at once call the next 3 days better than the base rate? (run by hand)

    python scripts/model_study.py --cache prices.pkl   # shares the cache of range_study.py

Protocol, fixed before running (2026-12-23, prediction loop try #16). 18 price signals known at the close, 49 tickers.
Targets: UP = close higher in 3 days; BEAT = return above SPY's in 3 days (SPY left out).
Models: L = ridge logistic regression, G = the same on tenths of every signal (so bends and thresholds can show up).
Fit on 2012-2017, pick model and ridge strength on 2018-2020 (log loss), refit on 2012-2020, one look at 2021-2026 per target.
Ships only when the Brier score beats the base rate (UP: the state rate the page shows, from the same years; BEAT: the average)
on the holdout with t >= 2.5 (one value per week).

Result: both FAIL. The plain ridge model won on 2018-2020 for both targets. UP on 2021-2026: Brier 0.24927 against 0.24960 for
the base rate (t 0.8), AUC 0.517; the top tenth said 62% and 57% came true, the bottom tenth 52% and 50%. BEAT: 0.25006
against 0.25013 (t 0.5), AUC 0.506. So price signals known at the close, weighed together, add next to nothing over the base
rate at 3 days. An AI reading the same numbers should not be expected to do much better. Today's survivors only. Not advice.
"""
import argparse

import numpy as np
import pandas as pd

from base_rate_study import ETFS
from range_study import H, atr_3d, cached


def signals(frames, vix):
    spy = np.log(frames["SPY"]["Close"])
    v = np.log(vix)
    out = []
    for s, df in frames.items():
        c = np.log(df["Close"])
        a = atr_3d(df) / H ** .5
        sp, vx = spy.reindex(c.index), v.reindex(c.index).ffill()
        d = c.diff()
        up, dn = d.clip(lower=0).ewm(alpha=1 / 14, adjust=False).mean(), (-d.clip(upper=0)).ewm(alpha=1 / 14, adjust=False).mean()
        macd = c.ewm(span=12, adjust=False).mean() - c.ewm(span=26, adjust=False).mean()
        x = {f"ret{k}": c.diff(k) / a / k ** .5 for k in (1, 5, 20, 60)}
        x |= {f"dist{k}": (c - c.rolling(k).mean()) / a for k in (20, 50, 200)}
        x |= {"rsi": 100 - 100 / (1 + up / dn), "pctb": (c - c.rolling(20).mean()) / c.rolling(20).std(),
              "macdh": (macd - macd.ewm(span=9, adjust=False).mean()) / a, "high52": (c - c.rolling(252).max()) / a,
              "mom": (c.shift(21) - c.shift(252)) / a, "atr": np.log(a), "vix": vx, "vix5": vx.diff(5),
              "spy5": sp.diff(5), "spy200": sp - sp.rolling(200).mean(), "rs20": (c.diff(20) - sp.diff(20)) / a}
        f = pd.DataFrame(x)
        r, m = c.shift(-H) - c, sp.shift(-H) - sp
        f["UP"], f["BEAT"], f["t"], f["d"] = (r > 0).astype(float), (r > m).astype(float), s, c.index.tz_localize(None).normalize()
        zone = np.where(f["rsi"] <= 30, "lo", np.where(f["rsi"] >= 70, "hi", "mid"))
        f["state"] = np.where(f["dist200"] > 0, "above/", "below/") + pd.Series(zone, f.index)
        out.append(f[r.notna() & m.notna()].dropna())
    return pd.concat(out, ignore_index=True), list(x)


def design(train, names, kind):
    mu, sd = train[names].mean(), train[names].std()
    cuts = {n: np.unique(np.quantile(train[n], np.arange(.1, 1, .1))) for n in names}

    def make(p):
        if kind == "L":
            z = ((p[names] - mu) / sd).clip(-4, 4).values
        else:
            z = np.column_stack([np.eye(len(cuts[n]) + 1)[np.searchsorted(cuts[n], p[n].values)] for n in names])
        return np.column_stack([np.ones(len(p)), z])
    return make


def fit(x, y, ridge):
    b, pen = np.zeros(x.shape[1]), np.r_[0, np.full(x.shape[1] - 1, ridge)]
    for _ in range(8):
        q = 1 / (1 + np.exp(-x @ b))
        b = b + np.linalg.solve((x * (q * (1 - q))[:, None]).T @ x + np.diag(pen + 1e-6), x.T @ (y - q) - pen * b)
    return b


def prob(x, b):
    return 1 / (1 + np.exp(-x @ b))


def auc(p, y):
    r = pd.Series(p).rank().values
    n = y.sum()
    return (r[y == 1].sum() - n * (n + 1) / 2) / (n * (len(y) - n))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache")
    frames, vix, _ = cached(ap.parse_args().cache)
    p, names = signals(frames, vix)
    print(len(names), "signals,", len(p), "rows")
    for target in ("UP", "BEAT"):
        q = p if target == "UP" else p[p["t"] != "SPY"]
        a, b = q[q["d"] < "2017-12-22"], q[(q["d"] >= "2018-01-01") & (q["d"] < "2020-12-22")]
        val = {}
        for kind in "LG":
            make = design(a, names, kind)
            xa, xb = make(a), make(b)
            for ridge in (1e2, 1e3, 1e4):
                g = prob(xb, fit(xa, a[target].values, ridge))
                val[kind, ridge] = -np.mean(np.where(b[target] == 1, np.log(g), np.log(1 - g)))
        kind, ridge = min(val, key=val.get)
        d, h = q[q["d"] < "2020-12-22"], q[q["d"] >= "2021-01-01"]
        make = design(d, names, kind)
        coef = fit(make(d), d[target].values, ridge)
        g, y = prob(make(h), coef), h[target].values
        base = h["state"].map(d.groupby("state")["UP"].mean()).values if target == "UP" else np.full(len(h), d[target].mean())
        gain = pd.Series((base - y) ** 2 - (g - y) ** 2).groupby(h["d"].dt.to_period("W").values).mean()
        t = gain.mean() / (gain.std() / len(gain) ** .5)
        top, low = g >= np.quantile(g, .9), g <= np.quantile(g, .1)
        print(f"{target}: picked {kind} ridge {ridge:.0f} on 2018-2020 (log loss {val[kind, ridge]:.5f}, coin at the average rate "
              f"{-np.mean(np.where(b[target] == 1, np.log(a[target].mean()), np.log(1 - a[target].mean()))):.5f})")
        print(f"   2021-2026: Brier {np.mean((g - y) ** 2):.5f} vs base rate {np.mean((base - y) ** 2):.5f}, t {t:.2f} on {len(gain)} weeks -> {'PASS' if t >= 2.5 else 'FAIL'}"
              f" | AUC {auc(g, y):.3f} (design {auc(prob(make(d), coef), d[target].values):.3f}) | top tenth said {g[top].mean():.3f}, true {y[top].mean():.3f}; bottom {g[low].mean():.3f}, {y[low].mean():.3f}")


if __name__ == "__main__":
    main()
