"""Monthly-savings (DCA) plans in Thai baht (v4.20), built on the forward-test plans.

Each savings plan puts a fixed baht amount to work every month into a fixed mix of forward-test plans
(scripts/forward_test.py), so the comparison is what a Thai saver would actually see: contributions over
time, the USD/THB rate, and an annual rebalance back to target. Same rules as the forward test: it only
starts on the day it is added, records are never rewritten, and nothing is back-filled.

The amounts are a generic example, not anyone's real savings. Scaling every contribution by the same
factor scales every plan's value by that factor, so the ranking and the money-weighted return do not
depend on the amount. Not advice: a paper record.
"""
from datetime import date

INITIAL_THB = 10000.0
MONTHLY_THB = 1000.0
REBALANCE_MONTH = "01"     # back to target once a year, at the January contribution
COST_BPS = 10.0            # per side on what the annual rebalance moves between plans
FX_SYMBOL = "THB=X"        # Yahoo: Thai baht per US dollar

SATS = ["LOWVOL_SECTORS", "SECTOR_MOM_TREND", "STOCK_MOM_TREND", "DUAL_MOMENTUM", "LOWVOL_SECTORS_TREND"]
DCA_PLANS = {
    "DCA_SPY": ({"SPY": 1.0}, "ออมเข้า SPY 100% ทุกเดือน (ตัวเทียบ)"),
    "DCA_60_40": ({"SPY_60_IEF_40": 1.0}, "ออมเข้า SPY 60% + พันธบัตร 40%"),
    "DCA_CORE85_LOWVOL15": ({"SPY": 0.85, "LOWVOL_SECTORS": 0.15}, "แกน SPY 85% + ส่วนเสริมกลุ่มผันผวนต่ำ 15%"),
    "DCA_CORE85_SECTMOM15": ({"SPY": 0.85, "SECTOR_MOM_TREND": 0.15}, "แกน SPY 85% + ส่วนเสริมกลุ่มวิ่งแรง 15%"),
    "DCA_CORE85_STOCKMOM15": ({"SPY": 0.85, "STOCK_MOM_TREND": 0.15}, "แกน SPY 85% + ส่วนเสริมหุ้นใหญ่วิ่งแรง 15%"),
    "DCA_CORE85_MIX15": ({"SPY": 0.85, **{s: 0.03 for s in SATS}}, "แกน SPY 85% + ส่วนเสริม 5 แผนรวมกัน (แผนละ 3%)"),
}


def _eq_today(fw, plan, asof):
    c = (fw.get("plans", {}).get(plan) or {}).get("curve") or []
    return c[-1][1] if c and c[-1][0] == asof else None


def _fx(fx_series, asof):
    if fx_series is None:
        return None
    s = fx_series[[d <= asof for d in fx_series.index]].dropna()
    return float(s.iloc[-1]) if len(s) else None


def xirr(flows, when, value):
    """Annual money-weighted return: flows = [[date, thb paid in]], value = baht at `when`. None if too short."""
    if not flows or value is None:
        return None
    d_end = date.fromisoformat(when)
    pts = [(-(date.fromisoformat(d) - d_end).days / 365.25, a) for d, a in flows]
    if max(t for t, _ in pts) < 30 / 365.25:
        return None  # under a month: an annual rate would be noise blown up

    def gap(r):
        return sum(a * (1 + r) ** t for t, a in pts) - value

    lo, hi = -0.99, 10.0
    if gap(lo) * gap(hi) > 0:
        return None
    for _ in range(200):
        mid = (lo + hi) / 2
        if gap(lo) * gap(mid) <= 0:
            hi = mid
        else:
            lo = mid
    return round(mid * 100, 2)


def update(fw, asof, fx_series, log=print):
    """Adds/updates fw["dca"] in place and returns fw. fw = the forward-test doc already updated for asof."""
    fx = _fx(fx_series, asof)
    dca = fw.setdefault("dca", {"initial_thb": INITIAL_THB, "monthly_thb": MONTHLY_THB, "plans": {}})
    dca.update({"initial_thb": INITIAL_THB, "monthly_thb": MONTHLY_THB, "fx_symbol": FX_SYMBOL})
    if fx is None:
        log("  [DCA] no USD/THB rate: skipped today")
        return fw
    dca["fx"] = [asof, round(fx, 4)]
    for key, (target, desc) in DCA_PLANS.items():
        eq = {p: _eq_today(fw, p, asof) for p in target}
        if any(v is None for v in eq.values()):
            log(f"  [DCA] {key}: a component has no value for {asof} yet")
            continue
        p = dca["plans"].setdefault(key, {"started": asof, "units": {}, "flows": [], "curve": [], "ratio_curve": []})
        p["desc"], p["target"] = desc, target
        if p["curve"] and asof < p["curve"][-1][0]:
            continue  # an older day re-run: never rewrite history
        value_usd = sum(p["units"].get(k, 0.0) * eq[k] for k in target)
        if not p["flows"] or p["flows"][-1][0][:7] != asof[:7]:
            if p["flows"] and asof[5:7] == REBALANCE_MONTH and value_usd > 0:
                traded = sum(abs(p["units"].get(k, 0.0) * eq[k] - target[k] * value_usd) for k in target)
                value_usd -= traded * COST_BPS / 10000.0
                p["units"] = {k: target[k] * value_usd / eq[k] for k in target}
            thb = INITIAL_THB if not p["flows"] else MONTHLY_THB
            usd = thb / fx
            for k, w in target.items():
                p["units"][k] = p["units"].get(k, 0.0) + usd * w / eq[k]
            p["flows"].append([asof, thb])
            value_usd += usd
        value_thb = value_usd * fx
        paid = sum(a for _, a in p["flows"])
        for name, val in (("curve", round(value_thb, 2)), ("ratio_curve", round(value_thb / paid * 100, 4))):
            if p[name] and p[name][-1][0] == asof:
                p[name][-1] = [asof, val]
            else:
                p[name].append([asof, val])
    dca["summary"] = summarize(dca, asof)
    return fw


def summarize(dca, asof):
    out = {}
    base = (dca.get("plans", {}).get("DCA_SPY") or {}).get("curve") or []
    base_val = base[-1][1] if base and base[-1][0] == asof else None
    for key, p in dca.get("plans", {}).items():
        if not p.get("curve"):
            continue
        val = p["curve"][-1][1]
        paid = sum(a for _, a in p["flows"])
        out[key] = {"from": p["started"], "to": p["curve"][-1][0], "paid_thb": round(paid, 2), "value_thb": val,
                    "gain_pct": round((val / paid - 1) * 100, 2), "irr_pct": xirr(p["flows"], p["curve"][-1][0], val),
                    "vs_dca_spy_thb": round(val - base_val, 2) if base_val is not None and p["started"] == dca["plans"]["DCA_SPY"]["started"] else None}
    return out
