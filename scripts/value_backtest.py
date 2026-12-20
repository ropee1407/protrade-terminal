#!/usr/bin/env python3
"""Does the value-investor method work? A point-in-time backtest of scripts/valuation.py (v4.13).

Every year on 1 April, 2010-2025, each stock is valued with valuation.value_stock() - the same code as the Value
tab - using only what was known that day:
- annual figures from SEC XBRL filings (10-K) filed before that day, as last reported by then;
- shares from the cover page of the latest 10-K or 10-Q filed before that day, adjusted for later splits;
- the 10-year Treasury yield that day and the 5-year monthly beta vs SPY up to that day.
Then it checks what happened next: total return over 1, 3 and 5 years vs SPY, whether the price reached the value,
and the revenue growth that was actually delivered (for the reverse DCF).
v4.14: every stock-year is also valued with other discount rates (RATE_VARIANTS, including the pre-v4.14 10-year
yield + beta x 5%), and plain owner-earnings yield is tested in bands, so the choices can be compared.

Universe: today's S&P 500 without Financials and Real Estate (a bank's cash flow is not owner earnings), each stock only
from the day it joined the index (Wikipedia "Date added"). Known bias: companies that left the index (bankrupt,
bought, shrunk) are missing. That flatters cheap stocks most, because the cheap ones that died are not here.
SEC XBRL starts with 2009 filings, so the first valuation is April 2010, using statements back to fiscal 2007:
about 20 years of data, 16 yearly valuations.

Usage: python scripts/value_backtest.py [--cache DIR]   (network: Wikipedia, data.sec.gov, Yahoo; about 10 minutes)
Writes data/value_backtest.json (summary for the dashboard). The per-stock rows go to DIR/records.csv.
"""
import argparse
import gzip
import io
import json
import math
import os
import sys
import time
import urllib.request
from datetime import date, datetime, timedelta, timezone

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import valuation as V  # noqa: E402

UA = "ProTrade-Terminal research tool"
SP500_URL = "https://en.wikipedia.org/wiki/List_of_S%26P_500_companies"
FACTS_URL = "https://data.sec.gov/api/xbrl/companyfacts/CIK{cik:010d}.json"
EXCLUDED_SECTORS = {"Financials", "Real Estate"}
FORMATION_YEARS = range(2010, 2026)
FORMATION_DAY = (4, 1)  # 1 April: December year-end 10-Ks are filed by early March
HORIZONS = (1, 3, 5)
# v4.14: the same valuation with other discount rates (the main columns use valuation.DISCOUNT_RATE):
# rf_beta = that day's 10-year yield + beta x 5% (the method until v4.13); norm = a fixed 4.5% yield + beta x 5%
OE_VARIANTS = {"oe_" + m: {"oe_method": m} for m in ("fcf", "maint", "funded")}  # v4.64: owner-earnings definitions
RATE_VARIANTS = {"rf_beta": {"r_fixed": None}, "fixed10": {"r_fixed": 0.10}, "norm": {"r_fixed": None, "rf": 0.045}}
MAIN_RATE = f"fixed{round(V.DISCOUNT_RATE * 100)}"
FCF_BANDS = [("≥ 8%", 0.08, 1e9), ("5 ถึง 8%", 0.05, 0.08), ("3 ถึง 5%", 0.03, 0.05), ("0 ถึง 3%", 0.0, 0.03),
             ("ติดลบ", -1e9, 0.0)]

# XBRL concepts per field, in order of preference (revenue: the largest of them, since firms split it differently)
CONCEPTS = {
    "ocf": ["NetCashProvidedByUsedInOperatingActivities", "NetCashProvidedByUsedInOperatingActivitiesContinuingOperations"],
    "capex": ["PaymentsToAcquirePropertyPlantAndEquipment", "PaymentsToAcquireProductiveAssets"],
    "sbc": ["ShareBasedCompensation", "AllocatedShareBasedCompensationExpense"],
    "revenue": ["Revenues", "RevenueFromContractWithCustomerExcludingAssessedTax",
                "RevenueFromContractWithCustomerIncludingAssessedTax", "SalesRevenueNet", "SalesRevenueGoodsNet",
                "SalesRevenueServicesNet"],
    "ni": ["NetIncomeLoss", "ProfitLoss"],
    "dil_shares": ["WeightedAverageNumberOfDilutedSharesOutstanding"],
    "eps_dil": ["EarningsPerShareDiluted"],
    "equity": ["StockholdersEquity", "StockholdersEquityIncludingPortionAttributableToNoncontrollingInterest"],
    "cash": ["CashCashEquivalentsAndShortTermInvestments", "CashAndCashEquivalentsAtCarryingValue",
             "CashCashEquivalentsRestrictedCashAndRestrictedCashEquivalents", "Cash"],
    "sti": ["ShortTermInvestments", "MarketableSecuritiesCurrent", "AvailableForSaleSecuritiesDebtSecuritiesCurrent",
            "AvailableForSaleSecuritiesCurrent"],
    "debt_total": ["DebtLongtermAndShorttermCombinedAmount", "LongTermDebt",
                   "LongTermDebtAndCapitalLeaseObligationsIncludingCurrentMaturities"],
    "debt_nc": ["LongTermDebtNoncurrent", "LongTermDebtAndCapitalLeaseObligations"],
    "debt_cur": ["LongTermDebtCurrent", "DebtCurrent", "LongTermDebtAndCapitalLeaseObligationsCurrent"],
    "stb": ["ShortTermBorrowings", "CommercialPaper"],
    "ppe": ["PropertyPlantAndEquipmentNet",
            "PropertyPlantAndEquipmentAndFinanceLeaseRightOfUseAssetAfterAccumulatedDepreciationAndAmortization"],
}
DURATION = {"ocf", "capex", "sbc", "revenue", "ni", "dil_shares", "eps_dil"}
UNITS = {"dil_shares": "shares", "eps_dil": "USD/shares"}


def _get(url, tries=4):
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Encoding": "gzip"})
            with urllib.request.urlopen(req, timeout=60) as r:
                raw = r.read()
                return gzip.decompress(raw) if r.headers.get("Content-Encoding") == "gzip" else raw
        except Exception as e:  # noqa: PERF203
            if i == tries - 1:
                raise
            time.sleep(2 * (i + 1))
            last = e  # noqa: F841


def sp500():
    import pandas as pd
    t = pd.read_html(io.StringIO(_get(SP500_URL).decode("utf-8")), attrs={"id": "constituents"})[0]
    out = []
    for _, row in t.iterrows():
        added = pd.to_datetime(row.get("Date added"), errors="coerce")
        out.append({"sym": str(row["Symbol"]).replace(".", "-"), "name": row["Security"], "sector": row["GICS Sector"],
                    "cik": int(row["CIK"]), "added": None if pd.isna(added) else added.date().isoformat()})
    return out


def compact_facts(doc):
    """Keep only the concepts above (USD or shares), annual forms for statements, plus dei shares outstanding."""
    keep = {}
    gaap = (doc.get("facts") or {}).get("us-gaap") or {}
    for field, names in CONCEPTS.items():
        for n in names:
            units = (gaap.get(n) or {}).get("units") or {}
            rows = units.get(UNITS.get(field, "USD")) or []
            rows = [{k: r.get(k) for k in ("start", "end", "val", "filed", "accn", "form")}
                    for r in rows if (r.get("form") or "").startswith("10-K")]
            if rows:
                keep[n] = rows
    dei = ((doc.get("facts") or {}).get("dei") or {}).get("EntityCommonStockSharesOutstanding") or {}
    keep["_shares_out"] = [{k: r.get(k) for k in ("end", "val", "filed", "accn", "form")}
                           for r in (dei.get("units") or {}).get("shares") or []]
    return keep


def load_facts(cik, cache):
    path = os.path.join(cache, "facts", f"{cik}.json.gz")
    if os.path.exists(path):
        with gzip.open(path, "rt", encoding="utf-8") as fh:
            return json.load(fh)
    doc = json.loads(_get(FACTS_URL.format(cik=cik)))
    facts = compact_facts(doc)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with gzip.open(path, "wt", encoding="utf-8") as fh:
        json.dump(facts, fh)
    time.sleep(0.15)  # stay well under SEC's 10 requests a second
    return facts


def _d(s):
    return date.fromisoformat(s)


def _by_end(rows, asof, duration):
    """{end: value} as last reported in a filing on or before asof; annual periods only for flows."""
    best = {}
    for r in rows:
        if r.get("val") is None or r.get("filed") is None or _d(r["filed"]) > asof:
            continue
        if duration:
            if not r.get("start"):
                continue
            days = (_d(r["end"]) - _d(r["start"])).days
            if not 330 <= days <= 400:
                continue
        elif r.get("start"):
            continue
        e = r["end"]
        if e not in best or r["filed"] >= best[e][1]:
            best[e] = (float(r["val"]), r["filed"], r.get("accn"))
    return best


def field_series(facts, field, asof):
    """{end: (value, accn)} merged across the field's concepts (first preference wins; revenue: largest)."""
    merged = {}
    for n in CONCEPTS[field]:
        for e, (v, _, accn) in _by_end(facts.get(n) or [], asof, field in DURATION).items():
            if e not in merged:
                merged[e] = (v, accn)
            elif field == "revenue" and v > merged[e][0]:
                merged[e] = (v, accn)
    return merged


def _near(series, fy_end, before=100, after=10):
    """Value at the fiscal year end (or the closest instant just before it)."""
    if not series:
        return None
    best = None
    for e, (v, _) in series.items():
        gap = (fy_end - _d(e)).days
        if -after <= gap <= before and (best is None or gap < best[0]):
            best = (gap, v)
    return best[1] if best else None


def shares_outstanding(facts, asof):
    """(shares, cover date) from the latest 10-K/10-Q filed on or before asof; share classes summed."""
    rows = [r for r in facts.get("_shares_out") or [] if r.get("filed") and _d(r["filed"]) <= asof and r.get("val")]
    if not rows:
        # Alphabet and Meta give cover-page shares per class only (not in companyfacts): use the latest 10-K's
        # diluted share count instead, dated at its filing so later splits are still applied
        dil = [r for r in facts.get("WeightedAverageNumberOfDilutedSharesOutstanding") or []
               if r.get("filed") and _d(r["filed"]) <= asof and r.get("val") and r.get("start")
               and 330 <= (_d(r["end"]) - _d(r["start"])).days <= 400]
        if dil:
            last = max(dil, key=lambda r: (r["filed"], r["end"]))
            return float(last["val"]), _d(last["filed"])
        # Alphabet also splits the diluted count by class; diluted EPS is the same for every class, so shares = NI / EPS
        eps, ni = (_by_end(sum((facts.get(n) or [] for n in CONCEPTS[k]), []), asof, True) for k in ("eps_dil", "ni"))
        common = sorted(set(eps) & set(ni), reverse=True)
        if not common or not eps[common[0]][0]:
            return None, None
        e = common[0]
        return ni[e][0] / eps[e][0], _d(max(eps[e][1], ni[e][1]))
    latest = max(r["filed"] for r in rows)
    pick = [r for r in rows if r["filed"] == latest]
    accn = pick[0]["accn"]
    pick = [r for r in pick if r["accn"] == accn]
    end = max(r["end"] for r in pick)
    return float(sum(r["val"] for r in pick if r["end"] == end)), _d(end)


def fundamentals_asof(facts, asof):
    """The fundamentals.json-shaped entry valuation.value_stock() expects, from filings known on asof."""
    ocf = field_series(facts, "ocf", asof)
    if not ocf:
        return None, "no cash flow statement"
    ends = sorted(ocf, reverse=True)[:5]
    fy_end = _d(ends[0])
    if (asof - fy_end).days > 460:
        return None, "no recent 10-K"
    capex, sbc, rev, ni = (field_series(facts, k, asof) for k in ("capex", "sbc", "revenue", "ni"))
    if not capex:
        return None, "no capex line"
    fcf = [ocf[e][0] - capex[e][0] if e in capex else None for e in ends]
    if fcf[0] is None:  # e.g. NVIDIA 2013-2021 used its own tag for capex, which companyfacts does not carry
        return None, "capex under a company-specific tag"
    sbc_l = [sbc[e][0] if e in sbc else 0.0 for e in ends]

    def near_end(series, e, days=20):
        hit = [(abs((_d(k) - _d(e)).days), v[0]) for k, v in series.items() if abs((_d(k) - _d(e)).days) <= days]
        return min(hit)[1] if hit else None
    revenue = [near_end(rev, e) for e in ends]
    ppe_s = field_series(facts, "ppe", asof)
    ppe = [near_end(ppe_s, e) for e in ends]
    net_income = [near_end(ni, e) for e in ends]
    inst = {k: field_series(facts, k, asof) for k in ("equity", "cash", "sti", "debt_total", "debt_nc", "debt_cur", "stb")}
    both = _by_end(facts.get("CashCashEquivalentsAndShortTermInvestments") or [], asof, False)
    cash_and_sti = _near({e: (v, a) for e, (v, _, a) in both.items()}, fy_end)
    if cash_and_sti is not None:  # one line already holds cash plus short-term investments
        cash = cash_and_sti
    else:
        cash = (_near(inst["cash"], fy_end) or 0.0) + (_near(inst["sti"], fy_end) or 0.0)
    total = _near(inst["debt_total"], fy_end)
    if total is None:
        total = (_near(inst["debt_nc"], fy_end) or 0.0) + (_near(inst["debt_cur"], fy_end) or 0.0)
    debt = total + (_near(inst["stb"], fy_end) or 0.0)
    # dilution: diluted share counts from the latest 10-K only (one filing = one share basis, before later splits)
    dil = field_series(facts, "dil_shares", asof)
    last_accn = ocf[ends[0]][1]
    sh_hist = [dil[e][0] for e in sorted(dil, reverse=True) if dil[e][1] == last_accn][:4]
    return {"quote_type": "EQUITY", "currency": "USD", "financial_currency": "USD", "fx_to_trading": 1.0,
            "fcf": fcf, "sbc": sbc_l, "revenue": revenue, "net_income": net_income,
            "capex": [capex[e][0] if e in capex else None for e in ends], "ppe": ppe,
            "debt": debt, "cash": cash, "equity": _near(inst["equity"], fy_end), "shares_hist": sh_hist,
            "years": [e[:7] for e in ends], "fy_end": ends[0]}, None


def realised_growth(facts, fy_end, years=5):
    """Revenue growth per year actually delivered from fy_end to the fiscal year `years` later (latest filings)."""
    rev = field_series(facts, "revenue", date.today())
    r0 = [v for e, (v, _) in rev.items() if abs((_d(e) - fy_end).days) <= 20]
    target = fy_end + timedelta(days=round(365.25 * years))
    r5 = [v for e, (v, _) in rev.items() if abs((_d(e) - target).days) <= 20]
    if r0 and r5 and r0[0] > 0 and r5[0] > 0:
        return (r5[0] / r0[0]) ** (1 / years) - 1
    return None


# ---------------------------------------------------------------- prices
def load_prices(symbols, cache):
    import pandas as pd
    path = os.path.join(cache, "prices.pkl")
    if os.path.exists(path):
        return pd.read_pickle(path)
    import yfinance as yf
    df = yf.download(symbols + ["SPY", "^TNX"], start="2004-01-01", auto_adjust=False, actions=True,
                     progress=False, threads=True, group_by="column")
    df.to_pickle(path)
    return df


def _asof_val(series, d):
    s = series.loc[:str(d)].dropna()
    return (float(s.iloc[-1]), s.index[-1]) if len(s) else (None, None)


def monthly_beta(adj, spy, d):
    import pandas as pd
    a = adj.loc[str(d - timedelta(days=5 * 366)):str(d)].resample("ME").last().pct_change()
    b = spy.loc[str(d - timedelta(days=5 * 366)):str(d)].resample("ME").last().pct_change()
    j = pd.concat([a, b], axis=1).dropna()
    if len(j) < 24:
        return None
    return float(j.iloc[:, 0].cov(j.iloc[:, 1]) / j.iloc[:, 1].var())


# ---------------------------------------------------------------- the backtest
def build_records(universe, prices, cache, log=print):
    import pandas as pd
    close, adj, splits = prices["Close"], prices["Adj Close"], prices["Stock Splits"]
    spy_adj, tnx = adj["SPY"], close["^TNX"]
    last_day = adj["SPY"].dropna().index[-1].date()
    recs, skipped = [], {}
    for i, u in enumerate(universe):
        sym = u["sym"]
        if sym not in close.columns or close[sym].dropna().empty:
            skipped["no prices"] = skipped.get("no prices", 0) + 1
            continue
        try:
            facts = load_facts(u["cik"], cache)
        except Exception as e:
            skipped["SEC fetch failed"] = skipped.get("SEC fetch failed", 0) + 1
            log(f"  {sym}: SEC failed {str(e)[:60]}")
            continue
        sp = splits[sym].fillna(0)
        sp = sp[sp > 0]
        for y in FORMATION_YEARS:
            T = date(y, *FORMATION_DAY)
            if u["added"] and _d(u["added"]) > T:
                continue
            price, pday = _asof_val(close[sym], T)
            if price is None or (T - pday.date()).days > 7:
                continue
            f, why = fundamentals_asof(facts, T)
            shares, cover = shares_outstanding(facts, T)
            if f is None or not shares:
                skipped[why or "no share count"] = skipped.get(why or "no share count", 0) + 1
                continue
            factor = float(sp[sp.index.date > cover].prod()) if len(sp) else 1.0
            f.update({"market_cap": shares * factor * price, "price_at_fetch": price,
                      "beta": monthly_beta(adj[sym], spy_adj, T)})
            rf = (_asof_val(tnx, T)[0] or 4.5) / 100
            try:
                v = V.value_stock(f, price, rf)
            except Exception as e:
                skipped["valuation error"] = skipped.get("valuation error", 0) + 1
                log(f"  {sym} {y}: {str(e)[:60]}")
                continue
            p0 = _asof_val(adj[sym], T)[0]
            s0 = _asof_val(spy_adj, T)[0]
            row = {"sym": sym, "year": y, "sector": u["sector"], "kind": v["kind"], "price": price,
                   "mcap_bn": f["market_cap"] / 1e9, "rf": rf}
            oe0 = f["fcf"][0] - f["sbc"][0] if f["fcf"][0] is not None else None
            row["fcf_yield"] = oe0 / f["market_cap"] if oe0 is not None else None
            ni0 = f["net_income"][0]
            row["earn_yield"] = ni0 / f["market_cap"] if ni0 is not None else None
            if v["kind"] == "stock":
                a = v["assumptions"]
                row.update({"mos": v["margin_of_safety_pct"], "verdict": v["verdict"], "base": v["fair_value"]["base"],
                            "bear": v["fair_value"]["bear"], "bull": v["fair_value"]["bull"], "epv": v["epv"],
                            "implied_g": v["implied_growth_pct"], "implied_edge": v["implied_growth_edge"],
                            "past_g": a["revenue_growth_3y_pct"], "discount": a["discount_pct"],
                            "quality": sum(1 for ok in v["checks"].values() if ok), "cyclical": v["cyclical"],
                            "terminal_share": v["breakdown"]["terminal_share_pct"]})
                row["real_g5"] = realised_growth(facts, _d(f["fy_end"]))
                for name, kw in {**RATE_VARIANTS, **OE_VARIANTS}.items():
                    vv = V.value_stock(f, price, **{"rf": rf, **kw})
                    if vv["kind"] == "stock":
                        row[f"mos_{name}"] = vv["margin_of_safety_pct"]
                        row[f"base_{name}"] = vv["fair_value"]["base"]
            for h in HORIZONS:
                end = date(y + h, *FORMATION_DAY)
                if end > last_day:
                    continue
                p1, s1 = _asof_val(adj[sym], end)[0], _asof_val(spy_adj, end)[0]
                if p1 and p0 and s0 and s1:
                    row[f"ret{h}"] = p1 / p0 - 1
                    row[f"spy{h}"] = s1 / s0 - 1
                if v["kind"] == "stock" and h in (3, 5):
                    path = close[sym].loc[str(T):str(end)].dropna()
                    if len(path):
                        row[f"reach{h}"] = bool(path.max() >= v["fair_value"]["base"])
                        row[f"fall{h}"] = bool(path.min() <= v["fair_value"]["base"])
                        row[f"pmax{h}"], row[f"pmin{h}"] = float(path.max()), float(path.min())
            recs.append(row)
        if (i + 1) % 50 == 0:
            log(f"  {i + 1}/{len(universe)} companies, {len(recs)} stock-years")
    return pd.DataFrame(recs), skipped


# ---------------------------------------------------------------- statistics
def _excess_ann(df, h):
    return ((1 + df[f"ret{h}"]) / (1 + df[f"spy{h}"])) ** (1 / h) - 1


def _r(x, nd=2):
    return round(float(x), nd) if x is not None and isinstance(x, (int, float)) and math.isfinite(x) else None


def ic_by_year(df, col, h):
    """Spearman rank correlation between col and the following h-year return vs SPY, one value per year."""
    out = {}
    for y, g in df.dropna(subset=[col, f"ret{h}"]).groupby("year"):
        if len(g) >= 20:
            out[int(y)] = float(g[col].rank().corr(_excess_ann(g, h).rank()))
    return out


def ic_summary(ics, h):
    vals = list(ics.values())
    if len(vals) < 3:
        return None
    m = sum(vals) / len(vals)
    sd = (sum((v - m) ** 2 for v in vals) / (len(vals) - 1)) ** 0.5
    eff_n = max(len(vals) / h, 1.0)  # overlapping 3- and 5-year windows are not independent
    return {"mean": _r(m, 3), "years": len(vals), "positive_years": sum(v > 0 for v in vals),
            "t_stat": _r(m / (sd / eff_n ** 0.5), 2) if sd > 0 else None,
            "by_year": {str(k): _r(v, 3) for k, v in ics.items()}}


MOS_BUCKETS = [("≥ 30%", 30, 1e9), ("10 ถึง 30%", 10, 30), ("−10 ถึง 10%", -10, 10), ("−50 ถึง −10%", -50, -10),
               ("< −50%", -1e9, -50)]


def bucket_table(df, h, col="mos", buckets=MOS_BUCKETS):
    d = df[df["kind"] == "stock"] if col.startswith("mos") else df
    d = d.dropna(subset=[col, f"ret{h}"]).copy()
    d["ex"] = _excess_ann(d, h)
    rows = []
    for label, lo, hi in buckets:
        g = d[(d[col] >= lo) & (d[col] < hi)]
        if not len(g):
            rows.append({"bucket": label, "n": 0})
            continue
        per_year = g.groupby("year")["ex"].mean()
        rows.append({"bucket": label, "n": int(len(g)), "years": int(g["year"].nunique()),
                     "excess_ann_pct": _r(per_year.mean() * 100, 1), "median_excess_ann_pct": _r(g["ex"].median() * 100, 1),
                     "beat_spy_pct": _r((g["ex"] > 0).mean() * 100, 0)})
    return rows


def quintiles(df, col, h):
    d = df.dropna(subset=[col, f"ret{h}"]).copy()
    d["ex"] = _excess_ann(d, h)
    by_q = {q: [] for q in range(5)}
    for _, g in d.groupby("year"):
        if len(g) < 25:
            continue
        q = (g[col].rank(method="first") * 5 / (len(g) + 1)).astype(int).clip(0, 4)
        for k in range(5):
            by_q[k].append(g.loc[q == k, "ex"].mean())
    return [_r(sum(v) / len(v) * 100, 1) if v else None for v in by_q.values()]  # cheapest-by-col is quintile 5


def summarize(df, skipped, universe_n):
    stocks = df[df["kind"] == "stock"]
    out = {
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "universe": f"S&P 500 วันนี้ ไม่รวมการเงินและอสังหา ({universe_n} บริษัท) นับเฉพาะหลังเข้าดัชนี",
        "formation": "ทุกวันที่ 1 เมษายน 2010-2025 ใช้เฉพาะงบที่ยื่น SEC แล้ว ณ วันนั้น",
        "n_stock_years": int(len(df)), "n_valued": int(len(stocks)),
        "n_not_valued": int((df["kind"] == "na").sum()), "skipped": skipped,
        "first_year": int(df["year"].min()), "last_year": int(df["year"].max()),
        "horizons": {},
    }
    for h in HORIZONS:
        hh = {"ic": {}, "quintiles": {}}
        for col, label in (("mos", "margin_of_safety"), ("fcf_yield", "fcf_yield"), ("earn_yield", "earnings_yield")):
            base = stocks if col == "mos" else df
            hh["ic"][label] = ic_summary(ic_by_year(base, col, h), h)
            hh["quintiles"][label] = quintiles(base, col, h)
        hh["buckets"] = bucket_table(df, h)
        d = stocks.dropna(subset=[f"ret{h}"])
        hh["n"] = int(len(d))
        hh["spy_ann_pct"] = _r(((1 + d.groupby("year")[f"spy{h}"].first()) ** (1 / h) - 1).mean() * 100, 1) if len(d) else None
        out["horizons"][str(h)] = hh

    # did the price get to the value?
    reach = {}
    for h in (3, 5):
        u = stocks[(stocks["mos"] >= 30)].dropna(subset=[f"reach{h}"])
        o = stocks[(stocks["mos"] < -50)].dropna(subset=[f"fall{h}"])
        reach[str(h)] = {"undervalued_n": int(len(u)), "undervalued_reached_value_pct": _r(u[f"reach{h}"].mean() * 100, 0) if len(u) else None,
                         "overvalued_n": int(len(o)), "overvalued_fell_to_value_pct": _r(o[f"fall{h}"].mean() * 100, 0) if len(o) else None}
    out["reach"] = reach

    # reverse DCF: the growth the price implied vs the growth delivered
    r = stocks.dropna(subset=["implied_g", "real_g5"])
    r = r[r["implied_edge"].isna()]
    if len(r) >= 30:
        diff = r["implied_g"] - r["real_g5"] * 100
        out["reverse_dcf"] = {
            "n": int(len(r)), "median_implied_pct": _r(r["implied_g"].median(), 1),
            "median_realised_pct": _r(r["real_g5"].median() * 100, 1),
            "median_gap_pts": _r(diff.median(), 1),
            "market_too_optimistic_pct": _r((diff > 0).mean() * 100, 0),
            "rank_corr": _r(r["implied_g"].rank().corr(r["real_g5"].rank()), 2),
        }
    sig = stocks.dropna(subset=["implied_g", "past_g", "ret5"]).copy()
    if len(sig) >= 30:
        sig["ex"] = _excess_ann(sig, 5)
        low = sig[sig["implied_g"] < sig["past_g"]]
        high = sig[sig["implied_g"] > sig["past_g"] + 5]
        out["implied_vs_past"] = {
            "below_past": {"n": int(len(low)), "excess_ann_pct": _r(low.groupby("year")["ex"].mean().mean() * 100, 1),
                           "beat_spy_pct": _r((low["ex"] > 0).mean() * 100, 0)},
            "far_above_past": {"n": int(len(high)), "excess_ann_pct": _r(high.groupby("year")["ex"].mean().mean() * 100, 1),
                               "beat_spy_pct": _r((high["ex"] > 0).mean() * 100, 0)}}
    q = stocks.dropna(subset=["quality", "ret5"]).copy()
    if len(q):
        q["ex"] = _excess_ann(q, 5)
        out["quality_5y"] = [{"score": lbl, "n": int(len(g)), "excess_ann_pct": _r(g.groupby("year")["ex"].mean().mean() * 100, 1),
                              "beat_spy_pct": _r((g["ex"] > 0).mean() * 100, 0)}
                             for lbl, g in (("4/4", q[q["quality"] == 4]), ("3/4", q[q["quality"] == 3]),
                                            ("0-2/4", q[q["quality"] <= 2])) if len(g)]
    share = stocks.groupby("year").apply(lambda g: (g["mos"] >= 30).mean() * 100, include_groups=False)
    out["share_undervalued_by_year"] = {str(int(k)): _r(v, 0) for k, v in share.items()}
    out["rf_by_year"] = {str(int(k)): _r(v * 100, 2) for k, v in df.groupby("year")["rf"].first().items()}
    out["median_terminal_share_pct"] = _r(stocks["terminal_share"].median(), 0)

    # v4.14: the same test with other discount rates, and plain cash-flow yield bands
    out["rate_variants"] = {name: rate_variant(stocks, col, base) for name, col, base in
                            [(MAIN_RATE, "mos", "base")] + [(n, f"mos_{n}", f"base_{n}") for n in RATE_VARIANTS]
                            if col in stocks.columns}
    out["main_rate"] = MAIN_RATE
    # v4.64: the same test for each owner-earnings definition (FCF, Greenwald maintenance, maintenance + funded growth)
    out["oe_variants"] = {n: rate_variant(stocks, f"mos_{n}", f"base_{n}") for n in OE_VARIANTS if f"mos_{n}" in stocks.columns}
    out["oe_method"] = V.OE_METHOD
    out["fcf_bands"] = {str(h): bucket_table(df, h, "fcf_yield", FCF_BANDS) for h in HORIZONS}
    return out


def _corr(a, b):
    import pandas as pd
    return _r(pd.Series(a, dtype=float).corr(pd.Series(b, dtype=float)), 2)


def rate_variant(stocks, col, base):
    """How one discount-rate choice does: ranking power, MoS buckets, reach rates and dependence on the 10-year yield."""
    s = stocks.dropna(subset=[col])
    out = {"ic": {str(h): ic_summary(ic_by_year(s, col, h), h) for h in HORIZONS},
           "quintiles_5y": quintiles(s, col, 5),
           "buckets": {str(h): bucket_table(s, h, col) for h in HORIZONS}}
    share = s.groupby("year")[col].apply(lambda m: (m >= 30).mean() * 100)
    rf = s.groupby("year")["rf"].first()
    out["share_undervalued_by_year"] = {str(int(k)): _r(v, 0) for k, v in share.items()}
    out["share_vs_rf_corr"] = _corr(share.values, rf.reindex(share.index).values)
    out["median_mos"] = _r(s[col].median(), 0)
    if "pmax5" in s.columns:
        u = s[s[col] >= 30].dropna(subset=["pmax5", base])
        o = s[s[col] < -50].dropna(subset=["pmin5", base])
        out["reach5"] = {"undervalued_n": int(len(u)), "undervalued_reached_value_pct": _r((u["pmax5"] >= u[base]).mean() * 100, 0) if len(u) else None,
                         "overvalued_n": int(len(o)), "overvalued_fell_to_value_pct": _r((o["pmin5"] <= o[base]).mean() * 100, 0) if len(o) else None}
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", default=os.path.join(os.path.expanduser("~"), ".protrade_value_backtest"))
    ap.add_argument("--out", default=os.path.join("data", "value_backtest.json"))
    args = ap.parse_args()
    os.makedirs(args.cache, exist_ok=True)
    uni_path = os.path.join(args.cache, "universe.json")
    if os.path.exists(uni_path):
        universe = json.load(open(uni_path, encoding="utf-8"))
    else:
        universe = sp500()
        json.dump(universe, open(uni_path, "w", encoding="utf-8"))
    seen = set()  # one row per company: GOOGL/GOOG, FOXA/FOX, NWSA/NWS share one set of filings
    universe = [u for u in universe if u["sector"] not in EXCLUDED_SECTORS and not (u["cik"] in seen or seen.add(u["cik"]))]
    print(f"[ValueBT] {len(universe)} companies; prices...")
    prices = load_prices([u["sym"] for u in universe], args.cache)
    print("[ValueBT] valuing each stock every April from SEC filings...")
    df, skipped = build_records(universe, prices, args.cache)
    df.to_csv(os.path.join(args.cache, "records.csv"), index=False)
    out = summarize(df, skipped, len(universe))
    with open(args.out, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(out, fh, ensure_ascii=False, indent=1)
    print(f"[ValueBT] {out['n_stock_years']} stock-years ({out['n_valued']} valued) -> {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
