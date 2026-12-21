import copy
import math
import os
import sys

import numpy as np
import pandas as pd

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "scripts"))
from forward_test import ETF_SYMBOLS, PLANS, START_EQUITY, COST_BPS, Monthly, plan_weights, update  # noqa: E402

DAYS = [d.strftime("%Y-%m-%d") for d in pd.bdate_range("2024-11-01", "2027-02-26")]
STOCKS = ["AAA", "BBB", "CCC", "MEME"]


def closes(until="2027-02-26", bump=None):
    out = {}
    for k, s in enumerate(ETF_SYMBOLS + STOCKS):
        rng = np.random.default_rng(k)
        vol = 0.06 if s == "MEME" else 0.01
        r = rng.normal(0.0004 * ((k % 5) - 1), vol, len(DAYS))
        px = 100 * np.exp(np.cumsum(r))
        ser = pd.Series(px, index=DAYS)
        if bump and s in bump:
            ser[[d >= bump[s][0] for d in DAYS]] *= bump[s][1]
        out[s] = ser[[d <= until for d in DAYS]]
    return out


def test_first_run_starts_every_plan_and_charges_entry_cost():
    doc = update(None, "2026-12-18", closes(), stocks=STOCKS, log=lambda *_: None)
    assert set(doc["plans"]) == set(PLANS) and doc["started"] == "2026-12-18"
    for p in doc["plans"].values():
        assert len(p["rebalances"]) == 1 and len(p["curve"]) == 1
        assert abs(sum(p["rebalances"][0]["weights"].values()) - 1) < 1e-6
        assert p["curve"][0][1] == round(START_EQUITY * (1 - p["rebalances"][0]["turnover"] * COST_BPS / 1e4), 4)
    assert doc["summary"]["SPY"]["vs_spy_pct"] == 0
    # v4.65: every plan carries its historical tracking error vs SPY (sets how long a record must run)
    import forward_test as F
    assert set(F.TE_PCT) == set(PLANS) and doc["plans"]["SPY"]["te_pct"] == 0.0
    assert all(doc["plans"][k]["te_pct"] == F.TE_PCT[k] > 0 for k in PLANS if k != "SPY")


def test_same_month_does_not_rebalance_and_follows_prices():
    c = closes()
    d1 = update(None, "2026-12-18", c, stocks=STOCKS)
    d2 = update(copy.deepcopy(d1), "2026-12-18", c, stocks=STOCKS)  # same day re-run
    assert d2["plans"]["SPY"]["curve"] == d1["plans"]["SPY"]["curve"]
    d3 = update(copy.deepcopy(d2), "2026-12-22", c, stocks=STOCKS)
    spy = d3["plans"]["SPY"]
    assert len(spy["rebalances"]) == 1 and len(spy["curve"]) == 2
    expect = spy["rebalances"][0]["equity"] * c["SPY"]["2026-12-22"] / c["SPY"]["2026-12-18"]
    assert math.isclose(spy["curve"][-1][1], expect, rel_tol=1e-6)


def test_new_month_rebalances_and_never_rewrites_the_past():
    c = closes()
    d1 = update(None, "2026-12-18", c, stocks=STOCKS)
    d2 = update(copy.deepcopy(d1), "2026-12-31", c, stocks=STOCKS)
    before = copy.deepcopy(d2["plans"])
    d3 = update(copy.deepcopy(d2), "2027-01-04", c, stocks=STOCKS)
    for k, p in d3["plans"].items():
        assert len(p["rebalances"]) == 2 and p["rebalances"][1]["date"] == "2027-01-04"
        assert p["rebalances"][:1] == before[k]["rebalances"] and p["curve"][:2] == before[k]["curve"]
    old = update(copy.deepcopy(d3), "2026-12-29", c, stocks=STOCKS)  # an older day re-run changes nothing
    assert old["plans"] == d3["plans"]


def test_no_look_ahead_inside_the_rebalance_month():
    a = plan_weights("SECTOR_MOM_TREND", Monthly(closes(), "2027-01-15"), STOCKS)
    jump = closes(bump={"XLU": ("2027-01-02", 3.0), "SPY": ("2027-01-02", 0.3)})
    b = plan_weights("SECTOR_MOM_TREND", Monthly(jump, "2027-01-15"), STOCKS)
    assert a == b  # a January move cannot change January's holdings


def test_stock_plan_skips_meme_like_volatility():
    md = Monthly(closes(), "2026-12-18")
    assert md.vol("MEME", 252) > 0.45
    w = plan_weights("STOCK_MOM_TREND", md, STOCKS)
    assert "MEME" not in w
