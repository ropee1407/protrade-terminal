"""Rules-only screener for Nasdaq-100 + S&P 100 (v4.66). No AI and no extra Yahoo calls per name: every column
comes from one batch of dividend-adjusted daily closes. The pick list uses the same rule as the forward-test plan
STOCK_MOM_TREND (12-1 month momentum, names above a 45%/year volatility cap left out, SPY trend filter), so the
table shows what that rule would hold if it were set up today. Education only, not advice."""
import math
from datetime import date

import pandas as pd

from forward_test import VOL_CAP
from quant_features import trend_regime, quant_signal

TOP_N = 10


def _num(x, nd=2):
    return None if x is None or not math.isfinite(x) else round(float(x), nd)


def _rsi(c, period=14):
    d = c.diff()
    g = d.clip(lower=0).ewm(alpha=1 / period, min_periods=period, adjust=False).mean()
    l = (-d.clip(upper=0)).ewm(alpha=1 / period, min_periods=period, adjust=False).mean()
    if pd.isna(g.iloc[-1]) or pd.isna(l.iloc[-1]):
        return None
    return 100.0 if l.iloc[-1] == 0 else float(100 - 100 / (1 + g.iloc[-1] / l.iloc[-1]))


def metrics(ser, asof):
    """Columns for one symbol from its adjusted closes (index ISO dates); None when under 60 days of data."""
    c = ser[[d <= asof for d in ser.index]].astype(float).dropna()
    n = len(c)
    if n < 60:
        return None
    last = float(c.iloc[-1])

    def ret(k):
        return (last / float(c.iloc[-1 - k]) - 1) * 100 if n > k else None

    def sma(w):
        return float(c.iloc[-w:].mean()) if n >= w else None

    sma20, sma50, sma200 = sma(20), sma(50), sma(200)
    sd = float(c.iloc[-20:].std(ddof=0))
    pctb = (last - (sma20 - 2 * sd)) / (4 * sd) if sd > 0 else None
    r = c.pct_change().dropna().iloc[-252:]
    rsi = _rsi(c)
    regime = trend_regime(last, sma20, sma50)
    return {
        "date": c.index[-1],
        "close": _num(last),
        "chg_1d": _num(ret(1)),
        "ret_1m": _num(ret(21), 1),
        "ret_3m": _num(ret(63), 1),
        "mom_12_1": _num((float(c.iloc[-22]) / float(c.iloc[-253]) - 1) * 100, 1) if n >= 253 else None,
        "vol_1y": _num(float(r.std()) * math.sqrt(252) * 100, 1) if len(r) >= 200 else None,
        "from_high": _num((last / float(c.iloc[-252:].max()) - 1) * 100, 1),
        "above_200": None if sma200 is None else last > sma200,
        "trend": regime,
        "rsi": _num(rsi, 0),
        "rule": quant_signal({"trend_regime": regime, "bb_pctb": pctb}, rsi)["bias"],
    }


def spy_trend_ok(ser, asof, months=10):
    """SPY at or above the average of its last 10 month-end closes (the current month counts at today's close)."""
    s = ser[[d <= asof for d in ser.index]].astype(float).dropna()
    s.index = pd.to_datetime(s.index)
    m = s.resample("ME").last().dropna()
    return None if len(m) < months else bool(m.iloc[-1] >= m.iloc[-months:].mean())


def ai_adds(doc, core, asof, n=5, max_age_days=7):
    """Up to n names for the AI layer (v4.67): the momentum rule's picks from the last screener run that are not
    already on the watchlist, in rank order. [] when there is no screener file or it is older than max_age_days."""
    if not doc or not doc.get("rows") or not doc.get("asof") or n <= 0:
        return []
    if (date.fromisoformat(asof) - date.fromisoformat(doc["asof"])).days > max_age_days:
        return []
    rows = {r["s"]: r for r in doc["rows"]}
    out = []
    for s in (doc.get("rule") or {}).get("picks") or []:
        if s in core or s not in rows:
            continue
        r = rows[s]
        out.append({"s": s, "name": r.get("name"), "sector": r.get("sector"), "ex": r.get("ex"),
                    "mom_12_1": r.get("mom_12_1"), "mom_pct": r.get("mom_pct"), "vol_1y": r.get("vol_1y")})
        if len(out) >= n:
            break
    return out


def build(universe, closes, asof, watch=()):
    """universe: data/screener_universe.json; closes: {sym: Series}; -> data/screener.json."""
    names = universe.get("tickers") or {}
    watch = set(watch)
    rows, missing = [], []
    for s, info in names.items():
        m = metrics(closes[s], asof) if s in closes else None
        if m is None:
            missing.append(s)
            continue
        rows.append({"s": s, "name": info.get("name"), "sector": info.get("sector"), "in": info.get("in", []), "ex": info.get("ex"),
                     "w": s in watch, **m})
    spy = metrics(closes["SPY"], asof) if "SPY" in closes else None
    for r in rows:
        r["rs_3m"] = _num(r["ret_3m"] - spy["ret_3m"], 1) if spy and None not in (r["ret_3m"], spy["ret_3m"]) else None
    moms = sorted(r["mom_12_1"] for r in rows if r["mom_12_1"] is not None)
    for r in rows:
        v = r["mom_12_1"]
        r["mom_pct"] = None if v is None or len(moms) < 2 else round(100 * moms.index(v) / (len(moms) - 1))
        r["calm"] = None if r["vol_1y"] is None else r["vol_1y"] <= VOL_CAP * 100
    calm = sorted((r for r in rows if r["calm"] and r["mom_12_1"] is not None), key=lambda r: r["mom_12_1"], reverse=True)
    risk_on = spy_trend_ok(closes["SPY"], asof) if "SPY" in closes else None

    def share(key, val=True):
        xs = [r[key] for r in rows if r[key] is not None]
        return round(100 * sum(x == val for x in xs) / len(xs)) if xs else None

    sectors = {}
    for r in rows:
        sectors.setdefault(r["sector"], []).append(r)
    sector_view = {k: {"n": len(v),
                       "avg_mom": _num(sum(x["mom_12_1"] for x in v if x["mom_12_1"] is not None)
                                       / max(1, sum(x["mom_12_1"] is not None for x in v)), 1),
                       "above_200_pct": round(100 * sum(bool(x["above_200"]) for x in v) / len(v))}
                   for k, v in sorted(sectors.items())}
    rows.sort(key=lambda r: (r["mom_12_1"] is None, -(r["mom_12_1"] or 0)))
    stale = sorted(r["s"] for r in rows if r.pop("date") != asof)
    return {
        "asof": asof,
        "universe_as_of": universe.get("as_of"),
        "sources": universe.get("sources"),
        "count": len(names),
        "priced": len(rows),
        "missing": sorted(missing),
        "stale": stale,
        "vol_cap_pct": round(VOL_CAP * 100),
        "spy": None if spy is None else {k: spy[k] for k in ("close", "chg_1d", "ret_1m", "ret_3m", "mom_12_1", "above_200")},
        "rule": {"plan": "STOCK_MOM_TREND", "top_n": TOP_N, "risk_on": risk_on,
                 "picks": [r["s"] for r in calm[:TOP_N]], "excluded_volatile": sum(r["calm"] is False for r in rows)},
        "breadth": {"above_200_pct": share("above_200"), "uptrend_pct": share("trend", "up"),
                    "rule_bull_pct": share("rule", "bull")},
        "sectors": sector_view,
        "rows": rows,
    }
