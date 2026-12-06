"""v4.7: confidence intervals, earnings-window scoring, track-record window, archive, alert self-test."""
import json
import os

import pytest

import alert
import run_protrade as rp
from quant_features import clustered_mean_ci, compute_track_record, wilson


def test_wilson_interval():
    assert wilson(0, 0) is None
    lo, hi = wilson(5, 10)
    assert lo < 0.5 < hi and hi - lo > 0.5  # 10 calls tell you almost nothing
    lo2, hi2 = wilson(500, 1000)
    assert hi2 - lo2 < 0.07
    assert wilson(10, 10)[1] == 1.0 and wilson(0, 10)[0] == 0.0


def test_clustered_ci_counts_days_not_calls():
    # 13 tickers on each of 30 days that all move together: 390 values, but only 30 independent days / 3 overlap
    rows = [(f"d{d:02d}", (1.0 if d % 2 else -0.8)) for d in range(30) for _ in range(13)]
    r = clustered_mean_ci(rows, horizon_days=3)
    assert r["n"] == 390 and r["n_eff"] == 10.0
    assert r["verdict"] == "unclear" and r["ci95"][0] < 0 < r["ci95"][1]
    strong = clustered_mean_ci([(f"d{d}", 1.0 + 0.1 * (d % 3)) for d in range(60)], 3)
    assert strong["verdict"] == "positive"
    assert clustered_mean_ci([("d1", 1.0)], 3)["ci95"] is None
    assert clustered_mean_ci([], 3) is None


def _rec(d, t, bias, entry, target, earn=None, quant="bull"):
    r = {"date": d, "ticker": t, "bias": bias, "confidence": 70, "horizon": "3d", "entry_close": entry,
         "target_date": target, "outcome": "hit", "quant_bias": quant}
    if earn is not None:
        r["earnings_in_window"] = earn
    return r


def test_track_record_has_intervals_and_earnings_split():
    prices = {"d1": {"X": [0, 100.0], "Y": [0, 50.0], "SPY": [0, 10.0]},
              "d2": {"X": [0, 110.0], "Y": [0, 45.0], "SPY": [0, 10.1]}}
    recs = [_rec("d1", "X", "bull", 100.0, "d2", earn=True), _rec("d1", "Y", "bear", 50.0, "d2", earn=False),
            _rec("d1", "X", "bull", 100.0, "d2")]  # old record without the flag is left out of the split
    tr = compute_track_record(recs, prices)
    assert set(tr["by_earnings"]) == {"in_window", "outside"}
    assert tr["by_earnings"]["in_window"]["n"] == 1 and tr["by_earnings"]["in_window"]["dir_rate"] == 1.0
    assert tr["by_earnings"]["outside"]["avg_excess_pct"] == pytest.approx(11.0)  # short Y: -(-10 - 1)
    u = tr["uncertainty"]
    assert u["directional_ci95"]["ai"] is not None
    assert u["ai_excess_vs_spy"]["n"] == 3 and u["ai_excess_vs_spy"]["verdict"] == "unclear"  # one day: no interval
    assert u["ai_minus_always_bull"]["mean"] == pytest.approx((0 + 0 + 22.0) / 3, abs=1e-3)


@pytest.fixture
def datadir(tmp_path, monkeypatch):
    monkeypatch.chdir(tmp_path)
    for sub in ("history", "prices"):
        (tmp_path / "data" / sub).mkdir(parents=True)
    return tmp_path / "data"


def _write(p, obj):
    p.write_text(json.dumps(obj), encoding="utf-8")


def test_track_window_and_archive(datadir):
    for ym in ("2023-10", "2024-11", "2025-12", "2026-11", "2026-12"):
        _write(datadir / "history" / f"history_{ym}.json", [{"date": f"{ym}-15", "ticker": "X"}])
        _write(datadir / "prices" / f"prices_{ym}.json", {f"{ym}-15": {"X": [1, 2]}})
    recs, prices = rp.load_track_window("2026-12-04", months=12)
    # 12 months = 2026-01 .. 2026-12; prices also one month earlier (entry closes of early-January calls)
    assert sorted(r["date"] for r in recs) == ["2026-11-15", "2026-12-15"]
    assert "2025-12-15" in prices and "2024-11-15" not in prices

    moved = rp.archive_old_months("2026-12-04", keep_months=24)
    # keep 24 months = 2025-01 .. 2026-12
    assert moved == ["history/history_2023-10.json", "history/history_2024-11.json",
                     "prices/prices_2023-10.json", "prices/prices_2024-11.json"]
    assert (datadir / "archive" / "history" / "history_2023-10.json").exists()
    assert not (datadir / "history" / "history_2023-10.json").exists()
    assert rp.archive_old_months("2026-12-04", keep_months=24) == []  # idempotent

    idx = rp.write_data_index("2026-12-04")
    assert idx["history"] == ["2025-12", "2026-11", "2026-12"]
    assert json.loads((datadir / "data_index.json").read_text(encoding="utf-8"))["prices"][0] == "2025-12"


def test_months_back():
    assert rp._months_back("2026-03", 3) == "2025-12"
    assert rp._months_back("2026-12", 0) == "2026-12"
    assert rp._months_back("2026-01", 25) == "2023-12"


def test_alert_self_test_opens_and_closes(monkeypatch):
    calls = []

    def fake_gh(*args):
        calls.append(args)
        return "https://github.com/o/r/issues/42\n" if args[:2] == ("issue", "create") else ""

    monkeypatch.setattr(alert, "gh", fake_gh)
    monkeypatch.setenv("ALERT_TEST", "true")
    alert.main()
    create = next(c for c in calls if c[:2] == ("issue", "create"))
    assert alert.TEST_LABEL in create and alert.LABEL not in create  # never mixes with real alerts
    assert any(c[:3] == ("issue", "close", "42") for c in calls)
    assert not any(c[:2] == ("issue", "list") for c in calls)
