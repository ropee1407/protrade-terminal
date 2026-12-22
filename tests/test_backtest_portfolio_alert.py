"""Rules backtest, paper portfolio and failure-alert logic (no network)."""
import math

import numpy as np
import pandas as pd
import pytest

import alert
import run_protrade as rp
from backtest import all_days_long_trades, backtest_rules, rules_signal_series
from portfolio import simulate, thin
from quant_features import compute_features, quant_signal


def frame(slope, n=300, wiggle=2.0, start=100.0, phase=0.0):
    idx = pd.bdate_range(end="2026-12-04", periods=n).strftime("%Y-%m-%d")
    c = np.array([start + slope * i + wiggle * math.sin(i / 3.0 + phase) for i in range(n)])
    return pd.DataFrame({"Open": c, "High": c * 1.01, "Low": c * 0.99, "Close": c}, index=idx)


FRAMES = {"SPY": frame(0.05), "UPP": frame(0.3, wiggle=5, phase=1), "DWN": frame(-0.3, wiggle=5, start=300, phase=2),
          "FLT": frame(0.0, wiggle=6, phase=3)}


@pytest.mark.parametrize("sym", ["UPP", "DWN", "FLT"])
def test_vectorized_signal_matches_live_computation(sym):
    df = FRAMES[sym]
    sig = rules_signal_series(df)
    for i in (80, 150, 220, len(df) - 1):
        part = df.iloc[: i + 1]
        live = quant_signal(compute_features(part, rp.compute_wilder_atr(part)), rp.compute_wilder_rsi(part["Close"]))
        assert sig["bias"].iloc[i] == live["bias"], (sym, i)
        assert sig["atr14"].iloc[i] == pytest.approx(rp.compute_wilder_atr(part))


def test_backtest_summary_and_trades():
    s, trades = backtest_rules(FRAMES, horizon=3)
    assert s["horizon_days"] == 3 and s["signals"] > 0
    assert set(s["by_ticker"]) <= {"UPP", "DWN", "FLT"}  # benchmark excluded
    assert s["by_bias"]["bull"]["n"] > 0 and "bear" not in s["by_bias"]  # long/flat rules never call bear
    # a steady uptrend is called bull and that pays; a steady downtrend is sat out, not shorted
    assert s["by_ticker"]["UPP"]["avg_ret_pct"] > 0
    assert s["by_ticker"].get("DWN", {}).get("n", 0) < s["by_ticker"]["UPP"]["n"]
    rb = s["robustness"]
    assert len(rb["top2_by_rules_excess"]) == 2 and rb["tickers"] == len(s["by_ticker"])
    assert rb["rules_excl_top2"]["n"] == sum(v["n"] for k, v in s["by_ticker"].items() if k not in rb["top2_by_rules_excess"])
    assert rb["rules_excl_top2"]["n"] == rb["always_bull_excl_top2"]["n"]
    t = trades[0]
    assert {"ticker", "date", "target_date", "bias", "entry_close", "atr14"} <= set(t)
    assert t["target_date"] > t["date"]
    assert all(isinstance(v, float) or v is None for v in s["rules"].values() if not isinstance(v, int))


def closes_of(frames):
    out = {}
    for s, df in frames.items():
        for d, c in df["Close"].items():
            out.setdefault(d, {})[s] = float(c)
    return out


def test_portfolio_respects_caps_and_tracks_spy():
    _, trades = backtest_rules(FRAMES, horizon=3)
    r = simulate(trades, closes_of(FRAMES), {"UPP": "A", "DWN": "B", "FLT": "C"})
    assert r["trades_closed"] > 0 and 0 <= r["win_rate"] <= 1
    assert r["avg_gross_exposure_pct"] <= 100.5
    assert r["total_return_pct"] > 0  # trend following on clean trends makes money
    assert r["benchmark_curve"][0][1] == 100000.0
    assert r["max_drawdown_pct"] <= 0


def test_portfolio_long_short_pnl_by_hand():
    closes = {"d1": {"X": 100.0, "SPY": 10.0}, "d2": {"X": 110.0, "SPY": 11.0}, "d3": {"X": 120.0, "SPY": 12.0}}
    long = simulate([{"ticker": "X", "date": "d1", "target_date": "d3", "bias": "bull", "entry_close": 100.0, "atr14": 10.0}],
                    closes, params={"max_position_pct": 50})
    # value = min(1% / 10% = 10% of equity, 50%) = 10,000 -> 100 shares, +20 each = +2,000
    assert long["total_return_pct"] == pytest.approx(2.0)
    assert long["benchmark_return_pct"] == pytest.approx(20.0)
    short = simulate([{"ticker": "X", "date": "d1", "target_date": "d3", "bias": "bear", "entry_close": 100.0, "atr14": 10.0}],
                     closes, params={"max_position_pct": 50})
    assert short["total_return_pct"] == pytest.approx(-2.0) and short["win_rate"] == 0.0
    assert simulate([{"ticker": "X", "date": "d1", "target_date": "d3", "bias": "neutral", "entry_close": 100.0}], closes) is None


def test_always_bull_trades_and_thin():
    t = all_days_long_trades(FRAMES, 3)
    assert t and all(x["bias"] == "bull" and x["ticker"] != "SPY" for x in t)
    curve = [[str(i), float(i)] for i in range(1000)]
    th = thin(curve, 100)
    assert len(th) <= 101 and th[0] == curve[0] and th[-1] == curve[-1]


@pytest.mark.parametrize("job,hb,expected", [
    ("failure", {"status": "ok"}, "open"),
    ("success", {"status": "partial", "note": "Micro 3/4"}, "open"),
    ("success", {"status": "failed"}, "open"),
    ("success", {"status": "ok", "expected_asof": "2026-12-04"}, "close"),
    ("success", {"status": "skipped"}, "close"),
    ("success", {"status": "ok", "warnings": ["Paper portfolio failed: division by zero"]}, "open"),
    ("success", {"status": "skipped", "warnings": ["Paper portfolio failed: division by zero"]}, "none"),
    ("success", {"status": "ok", "warnings": []}, "close"),
    ("success", {"status": "waiting", "expected_asof": "2026-12-21"}, "none"),
    ("success", None, "none"),
])
def test_alert_decision(job, hb, expected):
    assert alert.decide(job, hb)[0] == expected


def test_alert_creates_then_closes_issue(monkeypatch, tmp_path):
    calls = []
    issues = []

    def fake_gh(*args):
        calls.append(args)
        if args[:2] == ("issue", "list"):
            return __import__("json").dumps(issues)
        return ""

    monkeypatch.setattr(alert, "gh", fake_gh)
    monkeypatch.chdir(tmp_path)
    (tmp_path / "data").mkdir()
    hb = tmp_path / "data" / "heartbeat.json"

    hb.write_text('{"status": "partial", "note": "Micro 3/4"}', encoding="utf-8")
    monkeypatch.setenv("JOB_STATUS", "success")
    alert.main()
    assert any(c[:2] == ("issue", "create") for c in calls)

    issues.append({"number": 7})
    calls.clear()
    alert.main()  # still broken: comment on the open issue instead of opening another
    assert any(c[:3] == ("issue", "comment", "7") for c in calls) and not any(c[:2] == ("issue", "create") for c in calls)

    hb.write_text('{"status": "ok", "expected_asof": "2026-12-07"}', encoding="utf-8")
    calls.clear()
    alert.main()
    assert any(c[:3] == ("issue", "close", "7") for c in calls)
