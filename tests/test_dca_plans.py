import copy
import math
import os
import sys

import pandas as pd

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "scripts"))
sys.path.insert(0, os.path.dirname(__file__))
import dca_plans as dca  # noqa: E402
import forward_test as ft  # noqa: E402
from test_forward_test import STOCKS, closes  # noqa: E402

FX = pd.Series([35.0 + 0.01 * i for i in range(len(closes()["SPY"]))], index=closes()["SPY"].index)


def run(days, c=None):
    c = c or closes()
    doc = None
    for d in days:
        doc = ft.update(copy.deepcopy(doc), d, c, stocks=STOCKS, log=lambda *_: None)
        doc = dca.update(doc, d, FX, log=lambda *_: None)
    return doc


def test_first_day_invests_the_initial_amount_in_baht():
    doc = run(["2026-12-17"])
    p = doc["dca"]["plans"]["DCA_SPY"]
    assert p["flows"] == [["2026-12-17", dca.INITIAL_THB]]
    assert math.isclose(p["curve"][0][1], dca.INITIAL_THB, rel_tol=1e-6)  # bought at today's value
    assert set(doc["dca"]["plans"]) == set(dca.DCA_PLANS)
    assert doc["dca"]["summary"]["DCA_SPY"]["vs_dca_spy_thb"] == 0


def test_monthly_contribution_once_per_month_and_fx_counts():
    doc = run(["2026-12-17", "2026-12-30", "2027-01-04", "2027-01-05", "2027-02-01"])
    p = doc["dca"]["plans"]["DCA_SPY"]
    assert [f[1] for f in p["flows"]] == [dca.INITIAL_THB, dca.MONTHLY_THB, dca.MONTHLY_THB]
    spy = doc["plans"]["SPY"]["curve"]
    units = sum(a / FX[d] / dict(spy)[d] for d, a in p["flows"])  # baht -> usd -> SPY-plan units
    assert math.isclose(p["curve"][-1][1], units * spy[-1][1] * FX["2027-02-01"], rel_tol=1e-6)


def test_history_is_never_rewritten():
    doc = run(["2026-12-17", "2027-01-04"])
    before = copy.deepcopy(doc["dca"]["plans"])
    doc2 = dca.update(copy.deepcopy(doc), "2026-12-30", FX)  # an older day
    assert doc2["dca"]["plans"] == before


def test_annual_rebalance_returns_to_target():
    doc = run(["2026-12-17", "2026-12-31", "2027-01-04"])
    p = doc["dca"]["plans"]["DCA_CORE85_LOWVOL15"]
    eq = {k: doc["plans"][k]["curve"][-1][1] for k in p["target"]}
    vals = {k: p["units"][k] * eq[k] for k in p["target"]}
    tot = sum(vals.values())
    assert abs(vals["SPY"] / tot - 0.85) < 1e-6  # rebalanced, then January money added at target too


def test_xirr():
    assert abs(dca.xirr([["2026-01-01", 100.0]], "2027-01-01", 110.0) - 10.0) < 0.05
    assert dca.xirr([["2026-12-01", 100.0]], "2026-12-10", 101.0) is None  # too short to annualise


def test_skips_without_fx_or_component():
    c = closes()
    doc = ft.update(None, "2026-12-17", c, stocks=STOCKS)
    assert dca.update(copy.deepcopy(doc), "2026-12-17", None, log=lambda *_: None)["dca"]["plans"] == {}
    del doc["plans"]["SPY_60_IEF_40"]
    out = dca.update(doc, "2026-12-17", FX, log=lambda *_: None)
    assert "DCA_60_40" not in out["dca"]["plans"] and "DCA_SPY" in out["dca"]["plans"]
