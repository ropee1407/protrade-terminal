"""Forward test (v4.19): rule plans judged only on days that had not happened when they were written down.

Backtests can be searched until one wins by luck (see scripts/base_rate_study.py and the beat-SPY protocol
in the README). Here each plan's holdings are recorded at the first daily run of every month, using only
month-end prices up to the end of the previous month, and from then on the plan is valued with real later
closes. Past rebalances and past curve points are never rewritten, so the record can only grow.

Plans are fixed. A new plan may be added later, but it starts its own record on the day it is added;
it never gets a back-filled history. Not advice: a paper record of simple rules against SPY.
"""
import math

import pandas as pd

COST_BPS = 10.0          # per side on traded weight
VOL_CAP = 0.45           # stock plan: skip names whose 12-month daily volatility is above 45% a year (no meme-like names)
START_EQUITY = 100.0
SECTORS = ["XLK", "XLF", "XLE", "XLV", "XLY", "XLP", "XLI", "XLB", "XLU"]
ETF_SYMBOLS = ["SPY"] + SECTORS + ["EFA", "IEF", "SHY"]

# v4.65: tracking error vs SPY (std of the monthly return gap x sqrt(12), % a year), 2006-01..2026-11, these
# plan_weights rebalanced monthly from month-end data before each rebalance (study of 2026-12-21). It sets how long
# a record must run before skill can show: a plan that truly beats SPY by e% a year needs (2 x TE / e)^2 years
# to reach t = 2, and after d trading days pure luck alone moves it about +/- 2 x TE x sqrt(d / 252) from SPY.
TE_PCT = {"SPY": 0.0, "EW_SECTORS": 4.2, "LOWVOL_SECTORS": 9.3, "LOWVOL_SECTORS_TREND": 13.3,
          "SECTOR_MOM_TREND": 12.8, "DUAL_MOMENTUM": 10.4, "STOCK_MOM_TREND": 14.1, "SPY_60_IEF_40": 6.7}

# Backtest results from the 2026-12-18 protocol (design 2006-2017 / holdout 2018-2026, CAGR % a year,
# 10 bps cost). Shown next to the forward record so the reader sees how each plan did before it was frozen.
PRIOR = {
    "SPY": {"design": 8.75, "holdout": 13.66},
    "EW_SECTORS": {"design": 9.19, "holdout": None},
    "LOWVOL_SECTORS": {"design": 10.58, "holdout": 10.41},
    "LOWVOL_SECTORS_TREND": {"design": 11.70, "holdout": 6.29},
    "SECTOR_MOM_TREND": {"design": 8.94, "holdout": 7.14},
    "DUAL_MOMENTUM": {"design": 7.59, "holdout": None},
    "STOCK_MOM_TREND": {"design": None, "holdout": None},
    "SPY_60_IEF_40": {"design": 7.52, "holdout": 8.69},
}


# ---------------------------------------------------------------- monthly data, as known at the rebalance
class Monthly:
    """Month-end closes strictly before the rebalance month (no look-ahead), plus trailing daily volatility."""

    def __init__(self, closes, asof):
        first_of_month = asof[:7] + "-01"
        self.daily = {}
        for s, ser in closes.items():
            ser = ser[[d < first_of_month for d in ser.index]].dropna()
            if len(ser) > 0:
                self.daily[s] = ser
        self.m = {s: _month_ends(ser) for s, ser in self.daily.items()}

    def mom(self, sym, a, b=0):
        m = self.m.get(sym)
        if m is None or len(m) < a + 1:
            return None
        return float(m.iloc[-1 - b] / m.iloc[-1 - a] - 1)

    def vol(self, sym, days):
        ser = self.daily.get(sym)
        if ser is None or len(ser) < int(days * 0.8):
            return None
        r = ser.astype(float).pct_change().dropna().iloc[-days:]
        return float(r.std() * math.sqrt(252)) if len(r) > 2 else None

    def trend_ok(self, sym="SPY", n=10):
        m = self.m.get(sym)
        if m is None or len(m) < n:
            return None
        return bool(m.iloc[-1] >= m.iloc[-n:].mean())


def _month_ends(ser):
    s = ser.copy()
    s.index = pd.to_datetime(s.index)
    return s.resample("ME").last().dropna()


def _ew(names):
    names = [n for n in names if n]
    return {n: 1 / len(names) for n in names} if names else {}


def _ranked(values, n, reverse):
    vals = [(k, v) for k, v in values.items() if v is not None]
    return [k for k, _ in sorted(vals, key=lambda kv: kv[1], reverse=reverse)[:n]]


def _trend_or_bonds(md, weights):
    ok = md.trend_ok()
    if ok is None:
        return {}
    return weights if ok else {"IEF": 1.0}


def plan_weights(key, md, stocks=()):
    if key == "SPY":
        return {"SPY": 1.0}
    if key == "EW_SECTORS":
        return _ew([s for s in SECTORS if s in md.m])
    if key == "LOWVOL_SECTORS":
        return _ew(_ranked({s: md.vol(s, 126) for s in SECTORS}, 3, reverse=False))
    if key == "LOWVOL_SECTORS_TREND":
        return _trend_or_bonds(md, plan_weights("LOWVOL_SECTORS", md))
    if key == "SECTOR_MOM_TREND":
        return _trend_or_bonds(md, _ew(_ranked({s: md.mom(s, 12, 1) for s in SECTORS}, 3, reverse=True)))
    if key == "DUAL_MOMENTUM":
        m = {s: md.mom(s, 12) for s in ("SPY", "EFA", "SHY")}
        if m["SPY"] is None or m["EFA"] is None:
            return {}
        best = "SPY" if m["SPY"] >= m["EFA"] else "EFA"
        return {best: 1.0} if m[best] > (m["SHY"] or 0.0) else {"IEF": 1.0}
    if key == "SPY_60_IEF_40":
        return {"SPY": 0.6, "IEF": 0.4}
    if key == "STOCK_MOM_TREND":
        calm = {s: md.mom(s, 12, 1) for s in stocks if (md.vol(s, 252) or 9) <= VOL_CAP}
        return _trend_or_bonds(md, _ew(_ranked(calm, 10, reverse=True)))
    raise KeyError(key)


PLANS = {
    "SPY": "ถือ SPY อย่างเดียว (ตัวเทียบ)",
    "EW_SECTORS": "9 กลุ่มอุตสาหกรรม (SPDR) ถือเท่ากัน",
    "LOWVOL_SECTORS": "3 กลุ่มอุตสาหกรรมที่ผันผวนต่ำสุด 6 เดือน",
    "LOWVOL_SECTORS_TREND": "3 กลุ่มผันผวนต่ำ แต่ถือพันธบัตร IEF เมื่อ SPY ต่ำกว่าเส้นเฉลี่ย 10 เดือน",
    "SECTOR_MOM_TREND": "3 กลุ่มที่วิ่งแรงสุด 12 เดือน (ไม่นับเดือนล่าสุด) + ตัวกรองแนวโน้มเดียวกัน",
    "DUAL_MOMENTUM": "SPY หรือหุ้นต่างประเทศ EFA ตัวที่แรงกว่าใน 12 เดือน ถ้าแพ้เงินสด (SHY) ถือ IEF",
    "STOCK_MOM_TREND": "หุ้นใหญ่ 10 ตัวที่วิ่งแรงสุด 12 เดือน (ตัดตัวผันผวนเกิน 45%/ปี) + ตัวกรองแนวโน้ม",
    "SPY_60_IEF_40": "SPY 60% + พันธบัตร IEF 40% ปรับกลับทุกเดือน (พอร์ตคลาสสิก)",
}


# ---------------------------------------------------------------- valuation
def _price(closes, sym, d):
    ser = closes.get(sym)
    if ser is None:
        return None
    ser = ser[[x <= d for x in ser.index]].dropna()
    return float(ser.iloc[-1]) if len(ser) else None


def _grow(weights, closes, d0, d1):
    """Value of 1.0 held from d0 to d1 at `weights`; a name with no price counts as cash. Also drifted weights."""
    total, drifted = 0.0, {}
    for s, w in weights.items():
        p0, p1 = _price(closes, s, d0), _price(closes, s, d1)
        g = w * (p1 / p0) if (p0 and p1) else w
        drifted[s] = g
        total += g
    if total <= 0:
        return 1.0, dict(weights)
    return total / (sum(weights.values()) or 1.0), {s: g / total for s, g in drifted.items()}


def update(doc, asof, closes, stocks=(), log=print):
    """doc: previous forward_test.json content (or None). closes: {sym: Series of adjusted closes, index ISO date}.
    Returns the new doc. Only the current day's curve point may be replaced; nothing older is touched."""
    doc = dict(doc or {})
    doc.setdefault("started", asof)
    doc.setdefault("plans", {})
    doc["cost_bps"] = COST_BPS
    doc["asof"] = max(asof, doc.get("asof") or asof)
    for key, desc in PLANS.items():
        p = doc["plans"].setdefault(key, {"started": asof, "rebalances": [], "curve": []})
        p["desc"], p["prior_cagr_pct"], p["te_pct"] = desc, PRIOR.get(key), TE_PCT.get(key)
        if p["curve"] and asof < p["curve"][-1][0]:
            continue  # an older day re-run: never rewrite history
        last = p["rebalances"][-1] if p["rebalances"] else None
        if last:
            g, drifted = _grow(last["weights"], closes, last["date"], asof)
            equity = last["equity"] * g
        else:
            equity, drifted = START_EQUITY, {}
        if last is None or last["date"][:7] != asof[:7]:
            w = plan_weights(key, Monthly(closes, asof), stocks)
            if w:
                turnover = sum(abs(w.get(s, 0) - drifted.get(s, 0)) for s in set(w) | set(drifted))
                cost = turnover * COST_BPS / 10000.0
                equity *= (1 - cost)
                p["rebalances"].append({"date": asof, "weights": w, "equity": round(equity, 4),
                                        "turnover": round(turnover, 3), "cost_pct": round(cost * 100, 3)})
                drifted = dict(w)
            elif last is None:
                log(f"  [Forward] {key}: not enough history to start yet")
                continue
        point = [asof, round(equity, 4)]
        if p["curve"] and p["curve"][-1][0] == asof:
            p["curve"][-1] = point
        else:
            p["curve"].append(point)
        p["holdings"] = {s: round(v, 4) for s, v in sorted(drifted.items(), key=lambda kv: -kv[1])}
    doc["summary"] = summarize(doc)
    return doc


def summarize(doc):
    plans = doc.get("plans", {})

    def ret_between(curve, d0):
        pts = [v for d, v in curve if d >= d0]
        return (pts[-1] / pts[0] - 1) * 100 if len(pts) > 1 else 0.0

    spy = plans.get("SPY", {}).get("curve", [])
    out = {}
    for key, p in plans.items():
        c = p.get("curve", [])
        if not c:
            continue
        r = (c[-1][1] / START_EQUITY - 1) * 100
        if not spy:
            spy_same = None
        elif spy[0][0] == c[0][0]:  # started together: both records include their own entry cost
            spy_same = (spy[-1][1] / START_EQUITY - 1) * 100
        else:  # a plan added later: SPY over the same days
            spy_same = ret_between(spy, c[0][0])
        out[key] = {"from": c[0][0], "to": c[-1][0], "days": len(c), "return_pct": round(r, 2),
                    "spy_return_pct": round(spy_same, 2) if spy_same is not None else None,
                    "vs_spy_pct": round(r - spy_same, 2) if spy_same is not None else None,
                    "rebalances": len(p.get("rebalances", []))}
    return out
