"""v4.13: the value-method backtest (scripts/value_backtest.py) on synthetic SEC facts. No network."""
import json
import os
import sys
from datetime import date

import pandas as pd
import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

import value_backtest as B  # noqa: E402


def fact(end, val, filed, start=None, accn="a1", form="10-K"):
    return {"start": start, "end": end, "val": val, "filed": filed, "accn": accn, "form": form}


def year(end_year, val, filed, accn="a1"):
    return fact(f"{end_year}-12-31", val, filed, start=f"{end_year}-01-01", accn=accn)


def company():
    """Three fiscal years (2012-2014) as reported in the 10-K filed 2015-02-15 (accn k14)."""
    f15, k = "2015-02-15", "k14"
    return {
        "NetCashProvidedByUsedInOperatingActivities": [year(y, v, f15, k) for y, v in ((2014, 150.0), (2013, 130.0), (2012, 120.0))],
        "PaymentsToAcquirePropertyPlantAndEquipment": [year(y, v, f15, k) for y, v in ((2014, 30.0), (2013, 25.0), (2012, 20.0))],
        "ShareBasedCompensation": [year(y, 10.0, f15, k) for y in (2014, 2013, 2012)],
        "Revenues": [year(y, v, f15, k) for y, v in ((2014, 1210.0), (2013, 1100.0), (2012, 1000.0))],
        "SalesRevenueNet": [year(2014, 1200.0, f15, k)],  # a smaller sub-total: the larger line wins
        "NetIncomeLoss": [year(2014, 100.0, f15, k)],
        "WeightedAverageNumberOfDilutedSharesOutstanding": [year(y, v, f15, k) for y, v in ((2014, 100.0), (2013, 99.0), (2012, 98.0))],
        "StockholdersEquity": [fact("2014-12-31", 600.0, f15, accn=k)],
        "CashAndCashEquivalentsAtCarryingValue": [fact("2014-12-31", 50.0, f15, accn=k)],
        "ShortTermInvestments": [fact("2014-12-31", 25.0, f15, accn=k)],
        "LongTermDebt": [fact("2014-12-31", 200.0, f15, accn=k)],
        "ShortTermBorrowings": [fact("2014-12-31", 20.0, f15, accn=k)],
        "_shares_out": [fact("2015-02-01", 60.0, f15, accn=k), fact("2015-02-01", 40.0, f15, accn=k),  # two classes
                        fact("2014-10-20", 95.0, "2014-10-30", accn="q3")],
    }


def test_only_figures_filed_before_the_date_count():
    rows = [year(2014, 100.0, "2015-02-15"), year(2014, 90.0, "2016-02-15", accn="k15"),  # restated a year later
            fact("2014-12-31", 25.0, "2015-02-15", start="2014-10-01")]  # a quarter: not annual
    assert B._by_end(rows, date(2015, 4, 1), True)["2014-12-31"][0] == 100.0
    assert B._by_end(rows, date(2016, 4, 1), True)["2014-12-31"][0] == 90.0
    assert B._by_end(rows, date(2015, 1, 1), True) == {}


def test_fundamentals_as_of_a_date():
    f, why = B.fundamentals_asof(company(), date(2015, 4, 1))
    assert why is None
    assert f["fcf"] == [120.0, 105.0, 100.0] and f["sbc"] == [10.0, 10.0, 10.0]
    assert f["revenue"] == [1210.0, 1100.0, 1000.0] and f["net_income"][0] == 100.0
    assert f["cash"] == 75.0 and f["debt"] == 220.0 and f["equity"] == 600.0
    assert f["shares_hist"] == [100.0, 99.0, 98.0] and f["years"][0] == "2014-12"
    assert B.shares_outstanding(company(), date(2015, 4, 1)) == (100.0, date(2015, 2, 1))  # classes summed
    assert B.shares_outstanding(company(), date(2014, 12, 1)) == (95.0, date(2014, 10, 20))  # the 10-Q before
    no_cover = dict(company(), _shares_out=[])  # share classes only, like Alphabet: diluted count, dated when filed
    assert B.shares_outstanding(no_cover, date(2015, 4, 1)) == (100.0, date(2015, 2, 15))
    by_class = dict(no_cover, WeightedAverageNumberOfDilutedSharesOutstanding=[],
                    EarningsPerShareDiluted=[year(2014, 0.8, "2015-02-15", "k14")])  # Alphabet: NI 100 / EPS 0.8
    assert B.shares_outstanding(by_class, date(2015, 4, 1)) == (125.0, date(2015, 2, 15))


def test_stale_or_missing_data_is_skipped_not_guessed():
    assert B.fundamentals_asof(company(), date(2015, 1, 1)) == (None, "no cash flow statement")
    assert B.fundamentals_asof(company(), date(2016, 6, 1))[1] == "no recent 10-K"
    c = company()
    c["PaymentsToAcquirePropertyPlantAndEquipment"] = c["PaymentsToAcquirePropertyPlantAndEquipment"][1:]
    assert B.fundamentals_asof(c, date(2015, 4, 1)) == (None, "capex under a company-specific tag")


def test_realised_growth_uses_later_filings():
    c = company()
    c["Revenues"].append(year(2019, 1210.0 * 1.1 ** 5, "2020-02-15", accn="k19"))
    assert B.realised_growth(c, date(2014, 12, 31)) == pytest.approx(0.10)
    assert B.realised_growth(company(), date(2014, 12, 31)) is None


def test_ic_summary_by_hand():
    s = B.ic_summary({2010: 0.1, 2011: 0.2, 2012: 0.3}, 1)
    assert s["mean"] == 0.2 and s["positive_years"] == 3 and s["t_stat"] == pytest.approx(3.46, abs=0.01)
    assert B.ic_summary({2010: 0.1, 2011: 0.2, 2012: 0.3}, 3)["t_stat"] == pytest.approx(2.0)  # 3 overlapping years = 1


def test_rankings_and_buckets_on_a_perfect_signal():
    rows = []
    for y in (2010, 2011, 2012):
        for i in range(50):
            mos = -100 + i * 4  # -100 .. 96
            rows.append({"year": y, "kind": "stock", "mos": mos, "fcf_yield": i / 100, "ret1": mos / 1000, "spy1": 0.0})
    df = pd.DataFrame(rows)
    assert B.ic_summary(B.ic_by_year(df, "mos", 1), 1)["mean"] == pytest.approx(1.0)
    q = B.quintiles(df, "mos", 1)
    assert q == sorted(q) and q[4] > 0 > q[0]
    top = B.bucket_table(df, 1)[0]
    assert top["bucket"] == "≥ 30%" and top["beat_spy_pct"] == 100 and top["n"] == 3 * 17


def test_repo_summary_is_consistent():
    path = os.path.join(ROOT, "data", "value_backtest.json")
    if not os.path.exists(path):
        pytest.skip("no value_backtest.json yet")
    doc = json.load(open(path, encoding="utf-8"))
    assert doc["first_year"] >= 2010 and doc["n_valued"] <= doc["n_stock_years"]
    for h in ("1", "3", "5"):
        hz = doc["horizons"][h]
        assert set(hz["ic"]) == {"margin_of_safety", "fcf_yield", "earnings_yield"}
        assert len(hz["buckets"]) == 5
