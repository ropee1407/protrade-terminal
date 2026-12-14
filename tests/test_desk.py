"""v4.11.0: desk math for the prompts (scripts/desk.py), checked by hand and against desk.js."""
import json
import math
import os
import shutil
import subprocess
import sys

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

import desk  # noqa: E402


def synthetic_prices(n=81):
    """SPY follows a fixed pattern; TWIN = SPY; LEV = 2x SPY; IND moves on its own."""
    px = {"SPY": 100.0, "TWIN": 50.0, "LEV": 20.0, "IND": 30.0}
    out = {}
    for i in range(n):
        if i:
            s = 0.01 * math.sin(i * 1.3)
            px["SPY"] *= 1 + s
            px["TWIN"] *= 1 + s
            px["LEV"] *= 1 + 2 * s
            px["IND"] *= 1 + 0.01 * math.cos(i * 2.9 + 0.4)
        out[f"2026-01-{i:03d}"] = {t: [c, c] for t, c in px.items()}
    return out


PRICES = synthetic_prices()
RETS = desk.daily_returns(PRICES, ["SPY", "TWIN", "LEV", "IND"], 60)


def test_returns_beta_and_correlation():
    assert len(RETS["SPY"]) == 60
    assert desk.beta(RETS, "LEV") == pytest.approx(2.0)
    assert desk.beta(RETS, "SPY") == 1.0
    assert desk.pair_stats(RETS["LEV"], RETS["SPY"])["corr"] == pytest.approx(1.0)
    assert desk.pair_stats(RETS["SPY"], {}, 20) is None


def test_copies_of_the_market_are_one_bet():
    c = desk.concentration(RETS, ["SPY", "TWIN", "LEV"])
    assert c["avg_corr"] == pytest.approx(1.0) and c["effective_names"] == pytest.approx(1.0)
    # SPY is left out of its own list; IND moves on its own
    assert {x[0] for x in desk.moves_with(RETS, "SPY", ["SPY", "TWIN", "LEV", "IND"])} == {"TWIN", "LEV"}


def test_book_hedge_shorts_and_caps():
    hedge = desk.book([{"ticker": "SPY", "bias": "bull", "close": 100, "atr14": 10},
                       {"ticker": "TWIN", "bias": "bear", "close": 50, "atr14": 5}], RETS)
    assert hedge["gross_pct"] == pytest.approx(20.0) and hedge["net_pct"] == pytest.approx(0.0)
    assert hedge["beta_net_pct"] == pytest.approx(0.0, abs=1e-6) and hedge["var95_1d_pct"] == pytest.approx(0.0, abs=1e-6)

    shorts = desk.book([{"ticker": "SPY", "bias": "bear", "close": 100, "atr14": 10},
                        {"ticker": "LEV", "bias": "bear", "close": 20, "atr14": 2},
                        {"ticker": "IND", "bias": "neutral", "close": 30, "atr14": 1}], RETS)
    assert (shorts["n_long"], shorts["n_short"]) == (0, 2)
    assert shorts["beta_net_pct"] == pytest.approx(-30.0)
    assert shorts["effective_bets"] == pytest.approx(1.0)

    capped = desk.book([{"ticker": t, "sector": "Tech", "bias": "bull", "close": 10, "atr14": 0.01} for t in "ABCD"], {})
    assert capped["gross_pct"] == pytest.approx(40.0)
    assert all(p["weight_pct"] == pytest.approx(10.0) for p in capped["positions"])
    assert capped["var95_1d_pct"] is None and capped["effective_bets"] is None

    two_days = desk.book([{"ticker": "SPY", "bias": "bear", "close": 100, "atr14": 10}] * 2
                         + [{"ticker": "LEV", "bias": "bear", "close": 20, "atr14": 2}], RETS, tranches=3)
    assert (two_days["n_short"], len(two_days["positions"])) == (2, 2)  # SPY twice is one holding
    assert two_days["positions"][0] == {"ticker": "SPY", "side": "short", "weight_pct": pytest.approx(-6.67, abs=0.01), "beta": 1.0}
    assert two_days["effective_bets"] == pytest.approx(1.0)

    third = desk.book([{"ticker": "SPY", "bias": "bull", "close": 100, "atr14": 10}], RETS, tranches=3)
    assert third["gross_pct"] == pytest.approx(10.0 / 3, abs=0.05)
    assert desk.book([{"ticker": "SPY", "bias": "neutral", "close": 100}], RETS) is None


def test_open_calls_and_attribution():
    recs = [
        {"ticker": "A", "bias": "bear", "date": "d1", "target_date": "d4", "entry_close": 10},  # still open on d3
        {"ticker": "B", "bias": "bull", "date": "d1", "target_date": "d3", "entry_close": 10},  # closes on d3
        {"ticker": "C", "bias": "neutral", "date": "d2", "target_date": "d5", "entry_close": 10},
        {"ticker": "D", "bias": "bull", "date": "d3", "target_date": "d6", "entry_close": 10},  # today's
    ]
    assert [r["ticker"] for r in desk.open_calls(recs, "d3")] == ["A"]

    # bear call while the market fell 2% and the stock fell 3%: +3% = +2% market direction + 1% selection
    scored = [{"bias": "bear", "outcome": "hit", "ret_pct": -3.0, "excess_pct": -1.0},
              {"bias": "bull", "outcome": "miss", "ret_pct": -1.0, "excess_pct": 1.0},
              {"bias": "bull", "outcome": None, "ret_pct": None, "excess_pct": None}]
    a = desk.attribution(scored)
    assert a["n"] == 2
    assert a["return_per_call_pct"] == pytest.approx(1.0)
    assert a["stock_selection_pct"] == pytest.approx(1.0)
    assert a["market_direction_pct"] == pytest.approx(0.0)
    assert desk.attribution([]) is None


@pytest.mark.skipif(shutil.which("node") is None, reason="node not installed")
def test_python_matches_desk_js():
    calls = [{"ticker": "SPY", "bias": "bear", "close": 100, "atr14": 1.5},
             {"ticker": "LEV", "bias": "bear", "close": 20, "atr14": 0.9},
             {"ticker": "IND", "bias": "bull", "close": 30, "atr14": 0.6, "sector": "X"},
             {"ticker": "TWIN", "bias": "bull", "close": 50, "atr14": 0.4}]
    script = ("const D=require(process.argv[1]);const i=JSON.parse(require('fs').readFileSync(0,'utf8'));"
              "const r=D.dailyReturns(i.prices,['SPY','TWIN','LEV','IND'],60);"
              "const b=D.book(i.calls,r);const c=D.concentration(r,['SPY','TWIN','LEV','IND']);"
              "process.stdout.write(JSON.stringify({b,c}))")
    out = subprocess.run(["node", "-e", script, os.path.join(ROOT, "desk.js")],
                         input=json.dumps({"prices": PRICES, "calls": calls}), capture_output=True, text=True, check=True)
    js = json.loads(out.stdout)
    py = desk.book(calls, RETS)
    assert py["gross_pct"] == pytest.approx(js["b"]["gross"] * 100, abs=0.06)
    assert py["net_pct"] == pytest.approx(js["b"]["net"] * 100, abs=0.06)
    assert py["beta_net_pct"] == pytest.approx(js["b"]["betaNet"] * 100, abs=0.06)
    assert py["var95_1d_pct"] == pytest.approx(js["b"]["var95"] * 100, abs=0.006)
    assert py["effective_bets"] == pytest.approx(js["b"]["effectiveBets"], abs=0.006)
    c = desk.concentration(RETS, ["SPY", "TWIN", "LEV", "IND"])
    assert c["avg_corr"] == pytest.approx(js["c"]["avgCorr"], abs=0.0006)
    assert c["effective_names"] == pytest.approx(js["c"]["effective"], abs=0.006)
