#!/usr/bin/env python3
"""Value-investor view of each stock (v4.12): what the business is worth from its own cash flows, vs the price.

All values are per share in the trading currency (statements in KRW/CAD are converted at the latest FX rate;
the share count is market cap / price, so ADRs come out per ADR).
- Owner earnings = free cash flow - stock-based compensation (paying staff in new shares is a real cost to owners).
- DCF, two stages: years 1-5 grow at g, years 6-10 fade in a straight line to 2.5%, then 2.5% forever.
  Starting point = the latest year's owner earnings. g (base) = 3-year revenue growth per year, clamped to
  [-5%, 20%]; bear = g - 5 points, bull = g + 5 points (max 25%). Discount rate = 9% for every stock (v4.14).
  Equity = present value + cash - all debt (conservative).
  Until v4.13 the rate was the 10-year Treasury yield + beta x 5% (beta clamped to [0.8, 1.6]). The 2010-2025
  backtest (scripts/value_backtest.py) showed that made the verdict follow bond yields (74% of stocks "cheap" in
  2020, 10% in 2025) and ranked stocks worse than one fixed rate; r_fixed=None still gives the old formula.
- Reverse DCF: the growth rate (years 1-5) the current price implies, same structure.
- EPV (earnings power value): 3-year average owner earnings / discount rate + cash - debt; no growth at all.
- Graham number: sqrt(22.5 x EPS x book value per share).
- Quality: ROE, cash conversion (FCF / net income), net debt in years of owner earnings, share count change.
A margin of safety of 30% or more below the base value is the classic value-investor bar.

fetch_fundamentals() is the only network call (yfinance); .github/workflows/protrade_value.yml runs it weekly and
writes data/fundamentals.json. build_valuation() is pure: the daily run re-prices it with each day's close.
"""
import json
import math
import os
import sys
from datetime import datetime, timezone

ERP = 0.05                 # equity risk premium over the 10-year Treasury
RF_FALLBACK = 0.045        # when ^TNX cannot be read
TERMINAL_G = 0.025
BETA_RANGE = (0.8, 1.6)
G_RANGE = (-0.05, 0.20)
G_SPREAD = 0.05            # bear / bull = base -/+ 5 points
G_BULL_MAX = 0.25
STAGE1, STAGE2 = 5, 5
MOS_BAR = 30.0             # margin of safety a value investor wants, in %
DISCOUNT_RATE = 0.09       # v4.14: one required return for every stock (see the docstring)
OE_METHOD = "fcf"          # v4.64: owner earnings = "fcf" (FCF - SBC), "maint" or "funded" (see owner_earnings())
OE_METHODS = ("fcf", "maint", "funded")
REVENUE_ROWS = ("Total Revenue", "Operating Revenue")


def _num(x):
    return isinstance(x, (int, float)) and not isinstance(x, bool) and math.isfinite(x)


def _clamp(x, lo, hi):
    return max(lo, min(hi, x))


def _r(x, nd=2):
    return round(x, nd) if _num(x) else None


# ---------------------------------------------------------------- pure math
def dcf_parts(oe0, g, r, tg=TERMINAL_G, stage1=STAGE1, stage2=STAGE2, c=0.0):
    """(present value of years 1..stage1+stage2, present value of everything after) for owner earnings oe0 that
    grow g for stage1 years, fade in a straight line to tg over stage2 years, then grow tg forever.
    c (v4.64): capital the growth needs, per unit of growth, as a multiple of owner earnings; each year pays
    c x last year's owner earnings x that year's growth (none when shrinking), so it fades with growth."""
    if r <= tg:
        raise ValueError("discount rate must exceed terminal growth")
    pv, cf = 0.0, oe0
    n = stage1 + stage2
    for t in range(1, n + 1):
        gt = g if t <= stage1 else g + (tg - g) * (t - stage1) / stage2
        paid = cf * (1 + gt - c * max(gt, 0.0))
        cf *= 1 + gt
        pv += paid / (1 + r) ** t
    return pv, cf * (1 + tg - c * tg) / (r - tg) / (1 + r) ** n


def dcf_value(oe0, g, r, tg=TERMINAL_G, stage1=STAGE1, stage2=STAGE2, c=0.0):
    """Present value of owner earnings growing g for stage1 years, fading to tg over stage2 years, then tg forever."""
    explicit, terminal = dcf_parts(oe0, g, r, tg, stage1, stage2, c)
    return explicit + terminal


def implied_growth(target_pv, oe0, r, tg=TERMINAL_G, lo=-0.30, hi=0.60):
    """Stage-1 growth that makes dcf_value equal target_pv; ('below', lo) / ('above', hi) outside the range."""
    if oe0 <= 0:
        return None, None
    if dcf_value(oe0, lo, r, tg) > target_pv:
        return lo, "below"
    if dcf_value(oe0, hi, r, tg) < target_pv:
        return hi, "above"
    for _ in range(80):
        mid = (lo + hi) / 2
        if dcf_value(oe0, mid, r, tg) < target_pv:
            lo = mid
        else:
            hi = mid
    return (lo + hi) / 2, None


def growth_capex(capex, ppe, revenue, n_ratio=3):
    """Greenwald's split of capital spending (v4.64): the part that paid for growth = (net PP&E / sales, averaged over
    the latest n_ratio years) x the rise in sales that year, capped at that year's capex. Newest first, aligned with
    capex (0.0 where the rise in sales is unknown). (None, None) without PP&E or capex."""
    ratios = [p / s for p, s in zip(ppe or [], revenue or []) if _num(p) and _num(s) and s > 0 and p >= 0][:n_ratio]
    if not ratios or not capex:
        return None, None
    k = sum(ratios) / len(ratios)
    out = []
    for i, c in enumerate(capex):
        if not _num(c):
            out.append(None)
            continue
        s0 = revenue[i] if i < len(revenue) else None
        s1 = revenue[i + 1] if i + 1 < len(revenue) else None
        rise = s0 - s1 if _num(s0) and _num(s1) else 0.0
        out.append(_clamp(k * max(0.0, rise), 0.0, abs(c)))
    return out, k


def cagr_span(series, years=3):
    """(growth per year, years back used) from the value `years` back (or the oldest usable) to the latest;
    newest first. (None, None) when it cannot be computed."""
    vals = list(series[: years + 1])
    if not vals or not _num(vals[0]) or vals[0] <= 0:
        return None, None
    for back in range(min(years, len(vals) - 1), 0, -1):
        if _num(vals[back]) and vals[back] > 0:
            return (vals[0] / vals[back]) ** (1 / back) - 1, back
    return None, None


def cagr(series, years=3):
    return cagr_span(series, years)[0]


def verdict(mos_pct):
    if not _num(mos_pct):
        return None
    if mos_pct >= MOS_BAR:
        return "undervalued"
    if mos_pct >= 10:
        return "slightly_undervalued"
    if mos_pct >= -10:
        return "fair"
    return "overvalued"


def value_stock(f, price, rf=RF_FALLBACK, r_fixed=DISCOUNT_RATE, oe_method=None):
    """The valuation (see _value_stock). With the plain-FCF definition, companies with capex and PP&E data also get
    alt_funded: the "funded" value, shown beside the main one. The 2010-2025 backtest ranked stocks worse with it
    (MoS >= 30% beat SPY by 0.8%/yr over 5 years vs 1.6% for FCF), so it explains, it does not decide (v4.64)."""
    out = _value_stock(f, price, rf, r_fixed, oe_method)
    if (oe_method or OE_METHOD) == "fcf" and out.get("kind") in ("stock", "na") and f.get("capex") and f.get("ppe"):
        alt = _value_stock(f, price, rf, r_fixed, "funded")
        if alt.get("kind") == "stock" and alt["assumptions"]["oe_method"] == "funded":
            out["alt_funded"] = {"base": alt["fair_value"]["base"], "mos": alt["margin_of_safety_pct"],
                                 "owner_earnings_ps": alt["assumptions"]["owner_earnings_ps"],
                                 "growth_capex_ps": alt["breakdown"]["growth_capex_ps"],
                                 "ppe_to_sales": alt["assumptions"]["ppe_to_sales"]}
    return out


def _value_stock(f, price, rf=RF_FALLBACK, r_fixed=DISCOUNT_RATE, oe_method=None):
    """f: one entry of fundamentals.json (statements newest first, in the financial currency).
    r_fixed: the discount rate for every stock; None = the pre-v4.14 rf + beta x ERP.
    oe_method (v4.64): "fcf" = FCF - SBC; "maint" = FCF + growth capex - SBC (Greenwald: only the capex that keeps
    the business as it is counts as a cost); "funded" = "maint", but the DCF then pays for its own growth: each
    year pays net PP&E/sales x that year's rise in sales (fading with growth to the 2.5% terminal rate). Without capex/PP&E
    data "maint"/"funded" fall back to "fcf"."""
    method = oe_method or OE_METHOD
    mcap, p0 = f.get("market_cap"), f.get("price_at_fetch")
    if not (_num(mcap) and _num(p0) and p0 > 0 and _num(price) and price > 0):
        return {"kind": "na", "reason": "ไม่มีข้อมูลมูลค่าตลาด/ราคา"}
    shares = mcap / p0
    fx = f.get("fx_to_trading") or 1.0
    per_share = lambda x: x * fx / shares  # noqa: E731

    fcf, sbc = f.get("fcf") or [], f.get("sbc") or []
    oe = [(v - (sbc[i] if i < len(sbc) and _num(sbc[i]) else 0.0)) if _num(v) else None for i, v in enumerate(fcf)]
    gcx, ppe_k = growth_capex(f.get("capex"), f.get("ppe"), f.get("revenue")) if method != "fcf" else (None, None)
    if gcx is None:
        method = "fcf"
    else:
        oe = [v + (gcx[i] if i < len(gcx) and _num(gcx[i]) else 0.0) if _num(v) else None for i, v in enumerate(oe)]
    oe_known = [v for v in oe[:4] if _num(v)]
    debt = f.get("debt") if _num(f.get("debt")) else 0.0
    cash = f.get("cash") if _num(f.get("cash")) else 0.0
    equity = f.get("equity")
    ni = (f.get("net_income") or [None])[0]
    pb = price / per_share(equity) if _num(equity) and equity > 0 else None

    if not oe_known or not _num(oe[0]) or oe[0] <= 0:
        # runway at the faster of the latest year's burn and the 3-year average (burn usually speeds up)
        avg_burn = -sum(oe_known[:3]) / len(oe_known[:3]) if oe_known else 0.0
        last_burn = -oe[0] if _num(oe[0]) else 0.0
        burn = max(avg_burn, last_burn) if max(avg_burn, last_burn) > 0 else None
        return {"kind": "na", "price": price,
                "owner_earnings_yield_pct": _r(per_share(oe[0]) / price * 100, 1) if _num(oe[0]) else None,
                "reason": "กระแสเงินสดของเจ้าของติดลบ ประเมินด้วย DCF ไม่ได้ (ยังเผาเงินสด)" if oe_known else "ไม่มีงบกระแสเงินสด",
                "cash_runway_years": _r(cash / burn, 1) if burn else None,
                "pb": _r(pb), "owner_earnings": [_r(per_share(v)) if _num(v) else None for v in oe[:4]]}

    beta_used = _clamp(f["beta"], *BETA_RANGE) if _num(f.get("beta")) else 1.0
    r = r_fixed if _num(r_fixed) else rf + beta_used * ERP
    rev = f.get("revenue") or []
    rev_g, rev_back = cagr_span(rev, 3)
    g_base = _clamp(rev_g, *G_RANGE) if _num(rev_g) else 0.05
    g_bear = max(g_base - G_SPREAD, -0.10)
    g_bull = min(g_base + G_SPREAD, G_BULL_MAX)
    net_cash = cash - debt
    rev0 = rev[0] if rev and _num(rev[0]) else 0.0
    c = ppe_k * rev0 / oe[0] if method == "funded" else 0.0  # capex per unit of growth, in years of owner earnings
    iv = lambda g, rr=r: per_share(dcf_value(oe[0], g, rr, c=c) + net_cash)  # noqa: E731
    bear, base, bull = iv(g_bear), iv(g_base), iv(g_bull)

    # what growth is the market paying for at today's price?
    target = price * shares / fx - net_cash
    g_imp, edge = implied_growth(target, oe[0], r) if target > 0 else (None, "below")

    avg3 = sum(oe_known[:3]) / len(oe_known[:3])
    epv = per_share(avg3 / r + net_cash) if avg3 > 0 else None
    eps = per_share(ni) if _num(ni) else None
    bvps = per_share(equity) if _num(equity) else None
    graham = math.sqrt(22.5 * eps * bvps) if _num(eps) and _num(bvps) and eps > 0 and bvps > 0 else None

    sh_hist = [v for v in (f.get("shares_hist") or []) if _num(v) and v > 0]
    share_chg = (sh_hist[0] / sh_hist[min(3, len(sh_hist) - 1)] - 1) * 100 if len(sh_hist) >= 2 else None
    roe = ni / equity * 100 if _num(ni) and _num(equity) and equity > 0 else None
    conv = fcf[0] / ni if _num(fcf[0]) and _num(ni) and ni > 0 else None
    nd_years = (debt - cash) / oe[0]
    pos = sum(1 for v in oe_known if v > 0)
    mos = (base - price) / base * 100 if base > 0 else None

    pv_explicit, pv_terminal = dcf_parts(oe[0], g_base, r, c=c)
    sbc0 = sbc[0] if sbc and _num(sbc[0]) else 0.0
    rs = [r - 0.01, r, r + 0.01]
    gs = [g_bear, g_base, g_bull]
    return {
        "kind": "stock", "price": _r(price), "currency": f.get("currency"),
        "fair_value": {"bear": _r(bear), "base": _r(base), "bull": _r(bull)},
        "margin_of_safety_pct": _r(mos, 1),
        "verdict": verdict(mos),
        "implied_growth_pct": _r(g_imp * 100, 1) if _num(g_imp) else None,
        "implied_growth_edge": edge,
        "epv": _r(epv),
        "graham": _r(graham),
        "pe": _r(price / eps, 1) if _num(eps) and eps > 0 else None,
        "p_owner_earnings": _r(price / per_share(oe[0]), 1),
        "owner_earnings_yield_pct": _r(per_share(oe[0]) / price * 100, 1),
        "pb": _r(pb),
        "cyclical": pos < len(oe_known),
        "sensitivity": {"discount_pct": [_r(x * 100, 1) for x in rs], "growth_pct": [_r(x * 100, 1) for x in gs],
                        "values": [[_r(iv(g, rr)) for g in gs] for rr in rs]},
        "quality": {
            "roe_pct": _r(roe, 1),
            "cash_conversion": _r(conv),
            "net_debt_years": _r(nd_years, 1),
            "share_change_3y_pct": _r(share_chg, 1),
            "owner_earnings_positive_years": pos, "owner_earnings_years": len(oe_known),
        },
        "checks": {
            "roe_15": bool(_num(roe) and roe >= 15),
            "debt_3y": bool(nd_years <= 3),
            "always_positive": pos == len(oe_known),
            "no_dilution": bool(_num(share_chg) and share_chg <= 2),
        },
        "assumptions": {
            "owner_earnings_ps": _r(per_share(oe[0])), "owner_earnings_avg3_ps": _r(per_share(avg3)),
            "revenue_growth_3y_pct": _r(rev_g * 100, 1) if _num(rev_g) else None,
            "growth_assumed": not _num(rev_g),
            "growth_pct": {"bear": _r(g_bear * 100, 1), "base": _r(g_base * 100, 1), "bull": _r(g_bull * 100, 1)},
            "discount_pct": _r(r * 100, 2), "discount_method": "fixed" if _num(r_fixed) else "rf_beta",
            "beta_used": _r(beta_used), "terminal_growth_pct": TERMINAL_G * 100,
            "financial_currency": f.get("financial_currency"), "fx_to_trading": f.get("fx_to_trading"),
            "statement_years": f.get("years"),
            "oe_method": method,
            "ppe_to_sales": _r(ppe_k, 3),
        },
        # every number the dashboard's step-by-step card needs; base = years 1-10 + after year 10 + net cash
        "breakdown": {
            "fcf_ps": _r(per_share(fcf[0])), "sbc_ps": _r(per_share(sbc0)),
            "growth_capex_ps": _r(per_share(gcx[0])) if gcx and _num(gcx[0]) else None,
            "reinvest_ps": _r(per_share(c * oe[0] * max(g_base, 0.0))) if method == "funded" else None,
            "pv_years_1_10_ps": _r(per_share(pv_explicit)), "pv_terminal_ps": _r(per_share(pv_terminal)),
            "net_cash_ps": _r(per_share(net_cash)),
            "terminal_share_pct": _r(pv_terminal / (pv_explicit + pv_terminal) * 100, 0),
            "eps": _r(eps), "bvps": _r(bvps), "beta_raw": _r(f.get("beta")),
            "revenue_to_bn": _r(rev[0] * fx / 1e9) if _num(rev_g) else None,
            "revenue_from_bn": _r(rev[rev_back] * fx / 1e9) if _num(rev_g) else None,
            "revenue_years": rev_back,
            "risk_free_pct": _r(rf * 100, 2), "erp_pct": ERP * 100,
        },
    }


def value_fund(f, rf):
    pe = f.get("pe")
    ey = 100 / pe if _num(pe) and pe > 0 else None
    return {"kind": "etf", "pe": _r(pe, 1), "earnings_yield_pct": _r(ey),
            "dividend_yield_pct": _r(f["yield"] * 100) if _num(f.get("yield")) else None,
            "spread_vs_10y_pct": _r(ey - rf * 100) if _num(ey) else None}


def build_valuation(fund_doc, prices, asof=None):
    """fund_doc: data/fundamentals.json; prices: {ticker: close} (today's close when called by the daily run)."""
    rf = (fund_doc.get("risk_free_pct") or RF_FALLBACK * 100) / 100
    out = {}
    for sym, f in (fund_doc.get("tickers") or {}).items():
        try:
            if f.get("quote_type") == "ETF":
                out[sym] = value_fund(f, rf)
            else:
                out[sym] = value_stock(f, prices.get(sym) or f.get("price_at_fetch"), rf)
            out[sym]["name"] = f.get("name")
        except Exception as e:  # one bad statement must not lose the others
            out[sym] = {"kind": "na", "reason": f"คำนวณไม่ได้: {str(e)[:80]}", "name": f.get("name")}
    return {
        "asof": asof, "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "fundamentals_fetched_at": fund_doc.get("fetched_at"),
        "risk_free_pct": _r(rf * 100), "erp_pct": ERP * 100, "terminal_growth_pct": TERMINAL_G * 100,
        "discount_pct": _r(DISCOUNT_RATE * 100, 1),
        "mos_bar_pct": MOS_BAR,
        "tickers": out,
    }


# ---------------------------------------------------------------- fetching (network)
def _series(df, names):
    """A statement row, newest first, as floats (None for gaps); [] when the row is missing."""
    if df is None or getattr(df, "empty", True):
        return []
    for n in names:
        if n in df.index:
            return [float(v) if v is not None and v == v else None for v in df.loc[n].tolist()]
    return []


def fetch_fundamentals(symbols, ticker_factory=None, log=print):
    """{sym: fundamentals} from Yahoo via yfinance, plus the 10-year Treasury yield. Best effort per ticker."""
    if ticker_factory is None:
        import yfinance as yf
        ticker_factory = yf.Ticker
    fx_cache = {}

    def fx(src, dst):
        if not src or not dst or src == dst:
            return 1.0
        if (src, dst) not in fx_cache:
            h = ticker_factory(f"{src}{dst}=X").history(period="5d")
            fx_cache[(src, dst)] = float(h["Close"].iloc[-1]) if h is not None and not h.empty else None
        return fx_cache[(src, dst)]

    out = {}
    for sym in symbols:
        try:
            t = ticker_factory(sym)
            info = t.info or {}
            price = info.get("currentPrice") or info.get("regularMarketPrice") or info.get("navPrice")
            entry = {"name": info.get("longName") or info.get("shortName"), "quote_type": info.get("quoteType"),
                     "currency": info.get("currency"), "price_at_fetch": price}
            if info.get("quoteType") == "ETF":
                entry.update({"pe": info.get("trailingPE"), "yield": info.get("yield")})
            else:
                cf, inc, bs = t.cashflow, t.financials, t.balance_sheet
                fin_cur = info.get("financialCurrency") or info.get("currency")
                debt, cash, eq = (_series(bs, ("Total Debt",)), _series(bs, ("Cash Cash Equivalents And Short Term Investments",
                                  "Cash And Cash Equivalents")), _series(bs, ("Stockholders Equity",)))
                entry.update({
                    "market_cap": info.get("marketCap"), "beta": info.get("beta"),
                    "financial_currency": fin_cur, "fx_to_trading": fx(fin_cur, info.get("currency")),
                    "years": [str(c)[:7] for c in getattr(cf, "columns", [])],
                    "fcf": _series(cf, ("Free Cash Flow",)), "sbc": _series(cf, ("Stock Based Compensation",)),
                    "capex": [abs(v) if _num(v) else None for v in _series(cf, ("Capital Expenditure",))],
                    "ppe": _series(bs, ("Net PPE",)),
                    "revenue": _series(inc, REVENUE_ROWS), "net_income": _series(inc, ("Net Income",)),
                    "debt": debt[0] if debt else None, "cash": cash[0] if cash else None,
                    "equity": eq[0] if eq else None, "shares_hist": _series(bs, ("Ordinary Shares Number",)),
                })
                if entry["fx_to_trading"] is None:
                    raise ValueError(f"no FX rate {fin_cur}->{info.get('currency')}")
            out[sym] = entry
            log(f"  [Value] {sym}: {entry.get('quote_type')} {entry.get('name')}")
        except Exception as e:
            log(f"  [Value] {sym}: fetch failed ({str(e)[:100]})")
    rf = None
    try:
        h = ticker_factory("^TNX").history(period="5d")
        rf = round(float(h["Close"].iloc[-1]), 3) if h is not None and not h.empty else None
    except Exception as e:
        log(f"  [Value] ^TNX failed ({str(e)[:80]})")
    return out, rf


def latest_closes(data_dir):
    """{ticker: close} from the newest day in data/prices."""
    folder = os.path.join(data_dir, "prices")
    files = sorted(f for f in os.listdir(folder) if f.startswith("prices_")) if os.path.isdir(folder) else []
    if not files:
        return {}, None
    with open(os.path.join(folder, files[-1]), encoding="utf-8") as fh:
        days = json.load(fh)
    d = max(days)
    return {t: v[1] for t, v in days[d].items() if v and len(v) > 1}, d


def main(data_dir="data"):
    with open(os.path.join(data_dir, "watchlist.json"), encoding="utf-8") as fh:
        symbols = json.load(fh).get("default", [])
    path = os.path.join(data_dir, "fundamentals.json")
    old = {}
    if os.path.exists(path):
        with open(path, encoding="utf-8") as fh:
            old = json.load(fh)
    print(f"[Value] fetching fundamentals for {len(symbols)} tickers...")
    fetched, rf = fetch_fundamentals(symbols)
    # keep last week's entry for any ticker that failed this time
    tickers = {s: fetched.get(s) or (old.get("tickers") or {}).get(s) for s in symbols}
    doc = {"fetched_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
           "risk_free_pct": rf or old.get("risk_free_pct"),
           "source": "Yahoo Finance via yfinance (annual statements)",
           "tickers": {s: v for s, v in tickers.items() if v}}
    if not doc["tickers"]:
        print("[Value] nothing fetched; keeping the old files", file=sys.stderr)
        return 1
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(doc, fh, ensure_ascii=False, indent=1)
    closes, day = latest_closes(data_dir)
    with open(os.path.join(data_dir, "valuation.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(build_valuation(doc, closes, day), fh, ensure_ascii=False, indent=1)
    print(f"[Value] wrote fundamentals.json ({len(doc['tickers'])} tickers) and valuation.json (prices of {day})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
