"""v4.12: value-investor valuation (scripts/valuation.py), checked by hand. No network."""
import json
import math
import os
import sys
import types

import pandas as pd
import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

import valuation as v  # noqa: E402


def stock(**kw):
    """100 shares at $10 (market cap 1,000), owner earnings 100 a year, no debt or cash, revenue flat."""
    f = {"quote_type": "EQUITY", "currency": "USD", "financial_currency": "USD", "fx_to_trading": 1.0,
         "market_cap": 1000.0, "price_at_fetch": 10.0, "beta": 1.0,
         "fcf": [110.0, 110.0, 110.0, 110.0], "sbc": [10.0, 10.0, 10.0, 10.0],
         "revenue": [500.0, 500.0, 500.0, 500.0], "net_income": [120.0], "debt": 0.0, "cash": 0.0,
         "equity": 600.0, "shares_hist": [100.0, 100.0, 100.0, 100.0]}
    f.update(kw)
    return f


def test_dcf_at_terminal_growth_is_a_growing_perpetuity():
    # growing at 2.5% every year forever: PV = CF1 / (r - g)
    assert v.dcf_value(100.0, 0.025, 0.10) == pytest.approx(100 * 1.025 / 0.075)
    assert v.dcf_value(100.0, 0.10, 0.10) > v.dcf_value(100.0, 0.05, 0.10)
    with pytest.raises(ValueError):
        v.dcf_value(100.0, 0.05, 0.02)


def test_reverse_dcf_recovers_the_growth_rate():
    pv = v.dcf_value(50.0, 0.12, 0.09)
    g, edge = v.implied_growth(pv, 50.0, 0.09)
    assert g == pytest.approx(0.12, abs=1e-6) and edge is None
    assert v.implied_growth(1.0, 50.0, 0.09)[1] == "below"
    assert v.implied_growth(1e12, 50.0, 0.09)[1] == "above"


def test_cagr_and_verdict():
    assert v.cagr([133.1, 121.0, 110.0, 100.0]) == pytest.approx(0.10)
    assert v.cagr([121.0, 110.0, None]) == pytest.approx(0.10)  # falls back to the oldest usable year
    assert v.cagr([-5.0, 10.0]) is None
    assert [v.verdict(x) for x in (45, 20, 0, -50, None)] == ["undervalued", "slightly_undervalued", "fair", "overvalued", None]


def test_stock_value_by_hand():
    out = v.value_stock(stock(), 10.0, rf=0.05, r_fixed=None)
    # the pre-v4.14 rate: owner earnings 100, flat revenue -> base growth 0%; r = 5% + 1.0 x 5% = 10%
    a = out["assumptions"]
    assert a["discount_pct"] == pytest.approx(10.0) and a["growth_pct"]["base"] == 0.0
    assert a["discount_method"] == "rf_beta" and out["owner_earnings_yield_pct"] == 10.0
    base = v.dcf_value(100.0, 0.0, 0.10) / 100
    assert out["fair_value"]["base"] == pytest.approx(base, abs=0.01)
    assert out["margin_of_safety_pct"] == pytest.approx((base - 10) / base * 100, abs=0.1)
    assert out["epv"] == pytest.approx(100 / 0.10 / 100)  # 10.0: no-growth value
    assert out["graham"] == pytest.approx(math.sqrt(22.5 * 1.2 * 6.0), abs=0.01)
    assert out["p_owner_earnings"] == 10.0 and out["pe"] == pytest.approx(8.3, abs=0.05)
    # the price is 10 = EPV, so the market implies roughly no growth beyond... a small negative stage-1 rate
    assert out["implied_growth_pct"] < 0
    assert out["checks"] == {"roe_15": True, "debt_3y": True, "always_positive": True, "no_dilution": True}
    assert out["sensitivity"]["values"][1][1] == out["fair_value"]["base"]


def test_one_discount_rate_for_every_stock():
    # v4.14: 9% whatever the bond yield or beta
    for rf, beta in ((0.006, 1.0), (0.045, 1.6), (0.045, 0.5)):
        out = v.value_stock(stock(beta=beta), 10.0, rf=rf)
        assert out["assumptions"]["discount_pct"] == 9.0 and out["assumptions"]["discount_method"] == "fixed"
        assert out["fair_value"]["base"] == pytest.approx(v.dcf_value(100.0, 0.0, 0.09) / 100, abs=0.01)
        assert out["sensitivity"]["discount_pct"] == [8.0, 9.0, 10.0]
    assert v.build_valuation({"tickers": {}}, {})["discount_pct"] == 9.0


def test_breakdown_adds_up_to_the_base_value():
    out = v.value_stock(stock(debt=300.0, cash=100.0, revenue=[133.1, 121.0, 110.0, 100.0]), 10.0, rf=0.05)
    b, base = out["breakdown"], out["fair_value"]["base"]
    assert b["pv_years_1_10_ps"] + b["pv_terminal_ps"] + b["net_cash_ps"] == pytest.approx(base, abs=0.02)
    assert b["net_cash_ps"] == -2.0 and b["fcf_ps"] == 1.1 and b["sbc_ps"] == 0.1
    assert (b["revenue_from_bn"], b["revenue_to_bn"], b["revenue_years"]) == (0.0, 0.0, 3)  # tiny test company
    assert b["eps"] == 1.2 and b["bvps"] == 6.0 and 0 < b["terminal_share_pct"] < 100
    assert v.cagr_span([121.0, 110.0, None]) == (pytest.approx(0.10), 1)


def test_debt_lowers_value_and_fx_converts():
    plain = v.value_stock(stock(), 10.0, rf=0.05)["fair_value"]["base"]
    indebted = v.value_stock(stock(debt=500.0), 10.0, rf=0.05)["fair_value"]["base"]
    assert indebted == pytest.approx(plain - 5.0, abs=0.01)  # 500 of debt over 100 shares
    # statements in KRW at 0.001 USD: owner earnings 100,000 KRW = 100 USD, the same company
    krw = stock(financial_currency="KRW", fx_to_trading=0.001, fcf=[110e3] * 4, sbc=[10e3] * 4,
                revenue=[5e5] * 4, net_income=[120e3], equity=6e5)
    assert v.value_stock(krw, 10.0, rf=0.05)["fair_value"]["base"] == pytest.approx(plain, abs=0.01)


def test_cash_burner_is_not_valued_by_dcf():
    out = v.value_stock(stock(fcf=[-50.0, -30.0, -20.0], sbc=[0.0, 0.0, 0.0], cash=300.0), 10.0)
    assert out["kind"] == "na" and "ติดลบ" in out["reason"]
    assert out["owner_earnings_yield_pct"] == -5.0  # -50 over a market cap of 1,000
    assert out["cash_runway_years"] == 6.0  # 300 of cash at the latest year's burn of 50 (faster than the average)


def test_cyclical_flag_and_dilution_check():
    out = v.value_stock(stock(fcf=[110.0, -40.0, 110.0, 110.0], shares_hist=[110.0, 105.0, 100.0, 100.0]), 10.0)
    assert out["cyclical"] is True and out["checks"]["always_positive"] is False
    assert out["quality"]["share_change_3y_pct"] == pytest.approx(10.0)
    assert out["checks"]["no_dilution"] is False


def test_etf_and_build_valuation():
    doc = {"risk_free_pct": 4.0, "tickers": {
        "FUND": {"quote_type": "ETF", "name": "Fund", "pe": 20.0, "yield": 0.02},
        "CO": dict(stock(), name="Co"),
        "BAD": {"quote_type": "EQUITY", "name": "Bad"},
    }}
    out = v.build_valuation(doc, {"CO": 12.0}, "2026-12-11")
    assert out["asof"] == "2026-12-11" and out["risk_free_pct"] == 4.0
    f = out["tickers"]["FUND"]
    assert (f["earnings_yield_pct"], f["dividend_yield_pct"], f["spread_vs_10y_pct"]) == (5.0, 2.0, 1.0)
    assert out["tickers"]["CO"]["price"] == 12.0  # re-priced with the close passed in
    assert out["tickers"]["BAD"]["kind"] == "na"


def test_fetch_parses_statements_and_converts_currency():
    cols = [pd.Timestamp("2025-12-31"), pd.Timestamp("2024-12-31")]
    frame = lambda rows: pd.DataFrame({c: [r[i] for r in rows.values()] for i, c in enumerate(cols)}, index=list(rows))  # noqa: E731
    hist = lambda x: pd.DataFrame({"Close": [x]})  # noqa: E731

    class T:
        def __init__(self, sym):
            self.sym = sym
            self.info = {"KRW": {"quoteType": "EQUITY", "currency": "USD", "financialCurrency": "KRW", "marketCap": 1e9,
                                 "currentPrice": 10.0, "beta": 1.2, "longName": "Korea Co"},
                         "ETF": {"quoteType": "ETF", "currency": "USD", "trailingPE": 25.0, "yield": 0.01}}.get(sym, {})
            self.cashflow = frame({"Free Cash Flow": [2e12, 1e12], "Stock Based Compensation": [1e11, float("nan")]})
            self.financials = frame({"Operating Revenue": [9e12, 8e12], "Net Income": [3e12, 2e12]})
            self.balance_sheet = frame({"Total Debt": [1e12, 1e12], "Cash And Cash Equivalents": [5e11, 4e11],
                                        "Stockholders Equity": [6e12, 5e12], "Ordinary Shares Number": [7e8, 7e8]})

        def history(self, period):
            return hist({"KRWUSD=X": 0.00075, "^TNX": 4.5}.get(self.sym, float("nan")))

    out, rf = v.fetch_fundamentals(["KRW", "ETF", "BROKEN"], ticker_factory=T, log=lambda *_: None)
    k = out["KRW"]
    assert k["fx_to_trading"] == 0.00075 and k["fcf"] == [2e12, 1e12] and k["sbc"] == [1e11, None]
    assert k["revenue"] == [9e12, 8e12] and k["cash"] == 5e11 and k["years"] == ["2025-12", "2024-12"]
    assert out["ETF"]["pe"] == 25.0 and rf == 4.5
    assert "BROKEN" in out and out["BROKEN"].get("quote_type") is None  # empty info: kept, valued as n/a later


def test_repo_files_are_consistent():
    path = os.path.join(ROOT, "data", "valuation.json")
    if not os.path.exists(path):
        pytest.skip("no valuation.json yet")
    doc = json.load(open(path, encoding="utf-8"))
    wl = json.load(open(os.path.join(ROOT, "data", "watchlist.json"), encoding="utf-8"))["default"]
    assert set(doc["tickers"]) <= set(wl)
    for x in doc["tickers"].values():
        assert x["kind"] in ("stock", "etf", "na")
        if x["kind"] == "stock":
            fv = x["fair_value"]
            assert fv["bear"] <= fv["base"] <= fv["bull"]


def test_growth_capex_split_greenwald():
    # PP&E / sales = 0.5; sales rose 100 then 50 -> growth capex 50 and 25, capped at the capex spent
    gcx, k = v.growth_capex([80.0, 20.0, 30.0], [300.0, 250.0, 225.0], [600.0, 500.0, 450.0])
    assert k == pytest.approx(0.5) and gcx == pytest.approx([50.0, 20.0, 0.0])  # oldest year: rise unknown
    assert v.growth_capex([80.0], [], [600.0]) == (None, None)
    gcx, _ = v.growth_capex([80.0, 20.0], [300.0, 250.0], [400.0, 500.0])  # shrinking: no growth capex
    assert gcx == [0.0, 0.0]


def test_dcf_growth_capital_fades_with_growth():
    # c = 0 is the old DCF; with c the growth years pay c x earnings x growth, the terminal years c x tg
    assert v.dcf_value(100.0, 0.10, 0.09, c=0.0) == v.dcf_value(100.0, 0.10, 0.09)
    flat = v.dcf_value(100.0, 0.0, 0.09, tg=0.0)
    assert v.dcf_value(100.0, 0.0, 0.09, tg=0.0, c=2.0) == pytest.approx(flat)  # no growth, nothing to fund
    pv, term = v.dcf_parts(100.0, 0.10, 0.09, c=1.0)
    assert pv < v.dcf_parts(100.0, 0.10, 0.09)[0] and term < v.dcf_parts(100.0, 0.10, 0.09)[1]
    # year 1 by hand: earnings 110, minus 1.0 x 100 x 10% = 100
    assert v.dcf_parts(100.0, 0.10, 0.09, stage1=1, stage2=0, c=1.0)[0] == pytest.approx(100.0 / 1.09)


def test_owner_earnings_methods():
    # sales 500 -> 600 (+20% a year over 1 year), PP&E/sales 0.5, capex 80 of which 50 paid for growth
    f = stock(fcf=[30.0, 110.0, 110.0, 110.0], capex=[80.0, 20.0, 20.0, 20.0], ppe=[300.0, 250.0, 250.0, 250.0],
              revenue=[600.0, 500.0, 500.0, 500.0])
    fcf, maint, funded = (v.value_stock(f, 10.0, oe_method=m) for m in ("fcf", "maint", "funded"))
    assert fcf["assumptions"]["owner_earnings_ps"] == 0.2 and fcf["assumptions"]["oe_method"] == "fcf"
    assert maint["assumptions"]["owner_earnings_ps"] == 0.7 and maint["breakdown"]["growth_capex_ps"] == 0.5
    assert maint["assumptions"]["ppe_to_sales"] == pytest.approx(0.5)
    assert fcf["fair_value"]["base"] < funded["fair_value"]["base"] < maint["fair_value"]["base"]
    assert funded["breakdown"]["reinvest_ps"] > 0 and maint["breakdown"]["reinvest_ps"] is None
    # no capex/PP&E data: both fall back to plain FCF
    assert v.value_stock(stock(), 10.0, oe_method="funded")["assumptions"]["oe_method"] == "fcf"
    assert v.value_stock(stock(), 10.0, oe_method="maint")["fair_value"] == v.value_stock(stock(), 10.0)["fair_value"]
