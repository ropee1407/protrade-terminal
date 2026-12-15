"""v4.10.0: paper portfolio follows every call (tranches, pro-rata caps), trading costs, risk table."""
import json
import math
import os
import sys

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))

from portfolio import simulate, risk  # noqa: E402


def flat_closes(days, tickers, px=100.0):
    return {d: {t: px for t in tickers + ["SPY"]} for d in days}


def call(t, d, target, bias="bull", atr=1.0, entry=100.0):
    return {"ticker": t, "date": d, "target_date": target, "bias": bias, "entry_close": entry, "atr14": atr}


def test_caps_are_shared_pro_rata_not_alphabetically():
    # Every call wants the 15% cap; 10 calls on one day = 150% wanted, gross cap 100%.
    tickers = [f"T{i:02d}" for i in range(10)]
    days = ["d1", "d2", "d3", "d4"]
    closes = flat_closes(days, tickers)
    closes["d4"].update({t: 110.0 for t in tickers})  # every call wins 10%
    r = simulate([call(t, "d1", "d4") for t in tickers], closes)
    assert r["trades_closed"] == 10  # first come, first served used to trade only 7 (6 x 15% + 10%)
    # 100% gross shared evenly -> +10% on 100% of equity
    assert r["total_return_pct"] == pytest.approx(10.0)


def test_tranches_let_every_days_calls_trade():
    tickers = [f"T{i:02d}" for i in range(8)]
    days = [f"d{i}" for i in range(1, 8)]
    closes = flat_closes(days, tickers)
    trades = []
    for i in range(1, 4):  # calls on d1, d2, d3, each held 3 days
        trades += [call(t, f"d{i}", f"d{i + 3}") for t in tickers]
    one = simulate(trades, closes)
    three = simulate(trades, closes, params={"tranches": 3})
    assert one["trades_closed"] == 8  # day 1 fills the book; days 2 and 3 never trade
    assert three["trades_closed"] == 24  # each day gets a third of the book
    assert three["avg_gross_exposure_pct"] <= 100.5


def test_trading_costs_are_charged_on_both_sides():
    closes = {"d1": {"X": 100.0, "SPY": 1.0}, "d2": {"X": 100.0, "SPY": 1.0}}
    r = simulate([call("X", "d1", "d2", atr=10.0)], closes, params={"cost_bps": 10})
    # 10% of equity traded in and out at 10 bps each side = 0.02% of equity, and the flat trade is a loss
    assert r["costs_paid_pct"] == pytest.approx(0.02)
    assert r["total_return_pct"] == pytest.approx(-0.02)
    assert r["win_rate"] == 0.0


def test_risk_metrics_by_hand():
    # Book moves exactly 2x the benchmark every day: beta 2, correlation 1.
    bench = [100.0]
    for i in range(1, 80):
        bench.append(bench[-1] * (1 + 0.01 * math.sin(i)))
    eq = [100.0]
    for i in range(1, 80):
        eq.append(eq[-1] * (1 + 2 * (bench[i] / bench[i - 1] - 1)))
    curve = [[f"d{i:03d}", v] for i, v in enumerate(eq)]
    bcurve = [[f"d{i:03d}", v] for i, v in enumerate(bench)]
    k = risk(curve, bcurve, [3.0, -1.0, 2.0, -1.0], [0.5, -0.5, 1.0])
    assert k["beta"] == pytest.approx(2.0, abs=1e-6)
    assert k["correlation"] == pytest.approx(1.0, abs=1e-6)
    assert k["profit_factor"] == pytest.approx(2.5)
    assert k["payoff_ratio"] == pytest.approx(2.5)
    assert k["avg_net_exposure_pct"] == pytest.approx(33.3, abs=0.1)
    assert k["days"] == 79 and not k["too_short"]
    assert k["sharpe"] is not None and k["ann_vol_pct"] > 0


def test_short_history_is_flagged_and_annual_figures_withheld():
    curve = [["a", 100.0], ["b", 101.0], ["c", 100.5], ["d", 102.0]]
    k = risk(curve, curve, [], [])
    assert k["too_short"] and k["ann_return_pct"] is None and k["calmar"] is None
    assert k["profit_factor"] is None


def test_pipeline_uses_costs_and_tranches():
    cfg = json.load(open(os.path.join(ROOT, "data", "config.json"), encoding="utf-8"))["params"]
    assert cfg["cost_bps_per_side"] == 5 and cfg["portfolio_tranches"] == 3
    src = open(os.path.join(ROOT, "scripts", "run_protrade.py"), encoding="utf-8").read()
    assert '"cost_bps": float(params.get("cost_bps_per_side"' in src
    assert '"tranches": int(params.get("portfolio_tranches"' in src


def test_dashboard_loads_desk_math():
    html = open(os.path.join(ROOT, "index.html"), encoding="utf-8").read()
    import re
    assert re.search(r'<script src="desk\.js(\?v=[\w.]+)?"></script>', html)
    assert os.path.exists(os.path.join(ROOT, "desk.js"))


def test_caps_already_exceeded_do_not_crash():
    # v4.16: one sector, sector and gross caps both 30%. Day 1 fills the book; prices then fall 20%, so on day 2 the
    # positions already held (at cost) exceed both caps of the smaller equity. The day-2 calls were squeezed to zero by the sector cap, and the gross
    # cap then divided by that zero total. The error stopped every paper portfolio updating from trading day 2026-12-14.
    tickers = [f"T{i:02d}" for i in range(4)]
    days = [f"d{i}" for i in range(1, 7)]
    closes = flat_closes(days, tickers)
    for d in days[1:]:
        closes[d].update({t: 80.0 for t in tickers})
    trades = [call(t, "d1", "d4") for t in tickers] + [call(t, "d2", "d5", entry=80.0) for t in tickers]
    r = simulate(trades, closes, sectors={t: "S" for t in tickers},
                 params={"sector_cap_pct": 30.0, "max_gross_pct": 30.0})
    assert r["total_return_pct"] == pytest.approx(-6.0)  # only day 1 trades: 30% of equity loses 20%
