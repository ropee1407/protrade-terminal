"""Is the evidence the AI cites for a bull call worth anything over the next 3 days? (run by hand, not by the pipeline)

    python scripts/evidence_study.py --cache prices.pkl   # {ticker: daily OHLC, adjusted}; downloads the screener names when missing
    python scripts/evidence_study.py --cache prices.pkl --out data/evidence.json   # what the page and the prompt use

#29. The AI is sent rules_backtest_3d: how the rules baseline did on that same stock over the last ~2 years (share right, average
return above SPY), and prompt rule 4 told it to trust the rule more where that record is good.

Protocol, fixed before running (2027-01-02, prediction try #29). Every day the rules say bull, on every stock with 60+ earlier
signals in the last 440 trading days whose 3-day result was known by then (the live window: 2 years less the warm-up). Two records,
each against the thing it claims to tell: share right -> was the next call right; average excess -> next return above SPY.
Per week: mean of the best third of stocks by record minus the worst third, same days. The record stays in the prompt only when the
gap is above zero with t >= 2.5 on 2012-2020 and t >= 2 on 2021-2026. Also shown: what followed a record of 65%+ right.

#30, fixed before running, after counting what the reasons of the 50 bull calls so far cite: the eight pieces in EVIDENCE.
For each: stocks that have it against stocks that do not, same day, share that rose over 3 days and return above SPY, one value per
week. Nine looks with #29, so a piece counts as telling direction only with t >= 3 on 2012-2020 and t >= 2 with the same sign on 2021-2026.

Result, 164 stocks: everything FAILED. #29: the best third was right 1.6 points more often on 2012-2020 (t 2.9) and 0.4 on 2021-2026
(t 0.6); average excess t 0.7 and 0.6. Stocks the rules had called right 65%+ of the time were then right 54% and 50%, like any other
stock. #30: no piece moved the share that rose by more than 2 points, and none passed. Closest: near support, which beat SPY by 0.13%
on 2012-2020 (t 3.1) and 0.09% on 2021-2026 (t 1.5). So v4.84 stops sending the AI a stock's own record, tells it these pieces
describe a stock but do not tell its next 3 days, and the page says so next to the reasons. Today's largest companies, which
flatters every rate. Not advice.
"""
import argparse
import json
import os
import pickle
import sys

import numpy as np
import pandas as pd

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from backtest import rules_signal_series, wilder_atr_series, wilder_rsi_series  # noqa: E402

H, WINDOW, MIN_N = 3, 440, 60
NAMES = {
    "trend_up": "เทรนด์ขึ้น (ราคาและเส้น 20 วันอยู่เหนือเส้น 50 วัน)", "above_200d": "ราคาอยู่เหนือเส้น 200 วัน",
    "rs20": "แรงกว่า SPY ใน 20 วันที่ผ่านมา", "ret20": "ราคาขึ้นมาใน 20 วันที่ผ่านมา", "ret60": "ราคาขึ้นมาใน 60 วันที่ผ่านมา",
    "rsi_mid": "RSI กลาง ๆ ยังไม่ร้อนเกินไป (45–65)", "macd": "MACD เป็นบวก", "near_support": "ราคาอยู่ใกล้แนวรับ",
    "own_record": "กฎนี้เคยถูกบ่อยกับหุ้นตัวนี้ (65% ขึ้นไป)",
}
# How the page and the pipeline spot a piece in the AI's reasons: words in the text, and what must be true of the stock.
MATCH = {
    "trend_up": ("trend_regime|uptrend|ขาขึ้น|SMA20.{0,40}SMA50", ["features.trend_regime", "is", "up"]),
    "above_200d": ("SMA200|above200", ["features.above_sma200", "is", True]),
    "rs20": ("rs_20d|relative strength|แข็งแกร่งกว่าตลาด|เทียบตลาด", ["features.rs_20d_vs_spy", "over", 0]),
    "ret20": ("ret_20d", ["features.ret_20d", "over", 0]),
    "ret60": ("ret_60d", ["features.ret_60d", "over", 0]),
    "rsi_mid": ("rsi", ["rsi14", "between", 45, 65]),
    "macd": ("macd", ["features.macd_hist_atr", "over", 0]),
    "near_support": ("แนวรับ|support", None),
    "own_record": ("rules_backtest_3d|dir_rate|beat_spy_rate", None),
}
FUNDS = {"SPY", "QQQ", "DIA", "SCHD", "VGT"}


def load(path):
    if path and os.path.exists(path):
        with open(path, "rb") as f:
            return pickle.load(f)
    import yfinance as yf
    with open(os.path.join(os.path.dirname(__file__), "..", "data", "screener_universe.json"), encoding="utf-8") as f:
        names = sorted(set(json.load(f)["tickers"]) | FUNDS)
    d = yf.download(names, start="2010-06-01", interval="1d", auto_adjust=True, progress=False, group_by="ticker")
    out = {s: d[s].dropna(subset=["Close"]) for s in names if s in d.columns.get_level_values(0)}
    if path:
        with open(path, "wb") as f:
            pickle.dump(out, f)
    return out


def bull_days(df):
    """The rules' bull signal for every day; same result as backtest.rules_signal_series, without the slow loop."""
    c = df["Close"].astype(float)
    s20, s50, sd = c.rolling(20).mean(), c.rolling(50).mean(), c.rolling(20).std(ddof=0)
    pctb = ((c - (s20 - 2 * sd)) / (4 * sd)).round(2)
    rsi = wilder_rsi_series(c)
    up = (c > s50) & (s20 > s50)
    down = (c < s50) & (s20 < s50)
    return (up & ~((rsi >= 75) | (pctb > 1.05))) | (~up & ~down & s50.notna() & (rsi <= 35))


def panel(frames):
    spy = frames["SPY"]["Close"]
    out = []
    for s, df in frames.items():
        if s == "SPY":
            continue
        c, m = df["Close"], spy.reindex(df.index)
        r = (c.shift(-H) / c - 1) * 100
        x = r - (m.shift(-H) / m - 1) * 100
        sig = bull_days(df)
        right, exc = (r > 0).astype(float).where(sig & r.notna()), x.where(sig)
        known = {k: v.shift(H).rolling(WINDOW, min_periods=1) for k, v in (("right", right), ("exc", exc))}
        f = pd.DataFrame({"s": s, "right": right, "exc": exc, "n": known["right"].count(),
                          "rec_right": known["right"].mean(), "rec_exc": known["exc"].mean()})
        out.append(f[sig & r.notna() & x.notna() & (f["n"] >= MIN_N)])
    p = pd.concat(out)
    p.index = pd.DatetimeIndex(p.index).tz_localize(None)
    p.index.name = "d"
    return p[p.index >= "2012-01-01"]


# What a bull reason means when it cites the piece of evidence (fields of quant_features.compute_features).
EVIDENCE = {
    "trend_up": lambda c, a, m: (c > c.rolling(50).mean()) & (c.rolling(20).mean() > c.rolling(50).mean()),
    "above_200d": lambda c, a, m: c > c.rolling(200).mean(),
    "rs20": lambda c, a, m: c / c.shift(20) > m / m.shift(20),
    "ret20": lambda c, a, m: c > c.shift(20),
    "ret60": lambda c, a, m: c > c.shift(60),
    "rsi_mid": lambda c, a, m: wilder_rsi_series(c).between(45, 65),
    "macd": lambda c, a, m: _macd_hist(c) > 0,
    "near_support": lambda c, a, m: (c - a["low10"]) <= .5 * a["atr"],
}


def _macd_hist(c):
    line = c.ewm(span=12, adjust=False).mean() - c.ewm(span=26, adjust=False).mean()
    return line - line.ewm(span=9, adjust=False).mean()


def evidence_panel(frames):
    """One row per stock-day: did it rise over 3 days, return above SPY, and which evidence it had at the close."""
    spy = frames["SPY"]["Close"]
    out = []
    for s, df in frames.items():
        if s in FUNDS:
            continue
        c, m = df["Close"].astype(float), spy.reindex(df.index)
        r = (c.shift(-H) / c - 1) * 100
        a = {"low10": df["Low"].rolling(10).min(), "atr": wilder_atr_series(df)}
        f = pd.DataFrame({"s": s, "right": (r > 0).astype(float), "exc": r - (m.shift(-H) / m - 1) * 100})
        for k, has in EVIDENCE.items():
            f[k] = has(c, a, m)
        out.append(f[c.rolling(200).mean().notna() & r.notna() & f["exc"].notna()])
    p = pd.concat(out)
    p.index = pd.DatetimeIndex(p.index).tz_localize(None)
    p.index.name = "d"
    return p[p.index >= "2012-01-01"]


def tval(w):
    return w.mean() / w.std() * len(w) ** .5


def worth(p, k):
    """Share that rose with / without the evidence, and t of the same-day gaps (one value per week)."""
    day = p.groupby(["d", k])[["right", "exc"]].mean().unstack()
    res = {"n": int(p[k].sum()), "p_up": round(float(p.loc[p[k], "right"].mean()), 3), "p_up_all": round(float(p["right"].mean()), 3)}
    for t in ("right", "exc"):
        g = (day[t][True] - day[t][False]).dropna()
        w = g.groupby(g.index.to_period("W")).mean()
        res[t + "_gap"], res[t + "_t"] = round(float(w.mean()), 4), round(float(tval(w)), 1)
    return res


def gap(p, rec, target):
    """Weekly means of (best third - worst third by record, same day) of the target."""
    q = p.groupby("d")[rec].rank(pct=True)
    size = p.groupby("d")[rec].transform("size")
    day = lambda mask: p[mask & (size >= 9)].groupby("d")[target].mean()  # noqa: E731
    d = (day(q > 2 / 3) - day(q <= 1 / 3)).dropna()
    return d.groupby(d.index.to_period("W")).mean()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache")
    ap.add_argument("--out", help="write the table the page and the prompt use")
    args = ap.parse_args()
    frames = load(args.cache)
    probe = frames["WDC"].iloc[-900:]
    slow = rules_signal_series(probe)["bias"].eq("bull").iloc[60:]
    assert (slow == bull_days(probe).iloc[60:]).all(), "the fast signal differs from the live one"
    p = panel(frames)
    items = []
    record = []
    for name, q in (("stocks", p[~p["s"].isin(FUNDS)]), ("funds", p[p["s"].isin(FUNDS)])):
        for lab, h in (("2012-2020", q[q.index < "2021-01-01"]), ("2021-2026", q[q.index >= "2021-01-01"])):
            print(f"{name} {lab}: {len(h)} signals, {h['s'].nunique()} names, right {h['right'].mean():.3f}, excess {h['exc'].mean():+.3f}")
            if name == "funds":
                continue
            for rec, target in (("rec_right", "right"), ("rec_exc", "exc")):
                w = gap(h, rec, target)
                slope = np.polyfit(h[rec], h[target], 1)[0]
                print(f"   {rec}: best - worst third {w.mean():+.4f}, t {w.mean() / w.std() * len(w) ** .5:.1f} ({len(w)} weeks), slope {slope:+.2f}")
            top = h[(h["rec_right"] >= .65) & (h["n"] >= 100)]
            if len(top):
                print(f"   record 65%+: said {top['rec_right'].mean():.3f}, then {top['right'].mean():.3f} "
                      f"({len(top)} signals, {top['s'].nunique()} names), excess said {top['rec_exc'].mean():+.2f} then {top['exc'].mean():+.2f}")
                record.append({"n": len(top), "p_up": round(float(top["right"].mean()), 3), "p_up_all": round(float(h["right"].mean()), 3)})
            b = pd.cut(h["rec_right"], [0, .45, .5, .55, .6, .65, 1])
            print("   by record:", {str(k): (len(g), round(g["right"].mean(), 3), round(g["exc"].mean(), 2)) for k, g in h.groupby(b, observed=True)})
    e = evidence_panel(frames)
    print("\nevidence: share that rose over 3 days with it / all stocks, same-day gap in points and return above SPY (t)")
    for k in EVIDENCE:
        h = [worth(x, k) for x in (e[e.index < "2021-01-01"], e[e.index >= "2021-01-01"])]
        ok = any(abs(h[0][t]) >= 3 and abs(h[1][t]) >= 2 and h[0][t] * h[1][t] > 0 for t in ("right_t", "exc_t"))
        items.append({"id": k, "halves": h, "works": ok})
        print(f"{k:13}", " | ".join(f"n {x['n']:6} {x['p_up']:.3f}/{x['p_up_all']:.3f} gap {x['right_gap'] * 100:+.1f} (t {x['right_t']:+.1f}) "
                                    f"exc {x['exc_gap']:+.3f} (t {x['exc_t']:+.1f})" for x in h), "PASS" if ok else "fail")
    items.append({"id": "own_record", "halves": record, "works": False})
    if args.out:
        rows = [{"id": i["id"], "name": NAMES[i["id"]], "match": MATCH[i["id"]][0], "need": MATCH[i["id"]][1], "works": i["works"],
                 "n": [x["n"] for x in i["halves"]], "p_up": [x["p_up"] for x in i["halves"]], "p_up_all": [x["p_up_all"] for x in i["halves"]]}
                for i in items]
        with open(args.out, "w", encoding="utf-8", newline="\n") as f:
            json.dump({"made": str(frames["SPY"].index[-1].date()), "horizon_days": H, "stocks": int(e["s"].nunique()),
                       "periods": ["2012–2020", "2021–2026"], "items": rows}, f, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
