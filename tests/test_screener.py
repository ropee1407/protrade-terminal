import json
import os
import sys

import numpy as np
import pandas as pd

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "scripts"))
from screener import ai_adds, build, metrics, spy_trend_ok  # noqa: E402

ROOT = os.path.join(os.path.dirname(__file__), "..")


def _series(values, end="2026-12-18"):
    idx = pd.bdate_range(end=end, periods=len(values)).strftime("%Y-%m-%d")
    return pd.Series(np.asarray(values, dtype=float), index=list(idx))


def test_metrics_known_answers_on_a_steady_climb():
    # 1% a day for 300 days: 12-1 momentum = 1.01^231 - 1, one-day change 1%, at the high, uptrend.
    s = _series(100 * 1.01 ** np.arange(300))
    m = metrics(s, "2026-12-18")
    assert m["chg_1d"] == 1.0
    assert abs(m["mom_12_1"] - (1.01 ** 231 - 1) * 100) < 0.1
    assert m["from_high"] == 0.0 and m["above_200"] is True and m["trend"] == "up"
    assert m["vol_1y"] == 0.0  # constant daily return, no spread
    # Data after the as-of day is ignored (no look-ahead).
    assert metrics(s, "2026-12-17")["close"] == round(float(s.iloc[-2]), 2)
    assert metrics(_series(range(1, 50)), "2026-12-18") is None


def test_build_ranks_momentum_drops_volatile_names_and_reports_missing():
    rng = np.random.default_rng(0)
    n = 300
    up = _series(100 * 1.002 ** np.arange(n))
    flat = _series(np.full(n, 50.0) + rng.normal(0, 0.01, n))
    wild = _series(100 * np.exp(np.cumsum(rng.normal(0.004, 0.06, n))))  # ~95%/yr volatility
    spy = _series(100 * 1.001 ** np.arange(n))
    uni = {"as_of": "2026-12-21", "sources": ["t"], "tickers": {
        "UP": {"name": "Up", "sector": "A", "in": ["NDX"]}, "FLAT": {"name": "Flat", "sector": "A", "in": ["SP100"]},
        "WILD": {"name": "Wild", "sector": "B", "in": ["NDX"]}, "GONE": {"name": "Gone", "sector": "B", "in": ["NDX"]}}}
    doc = build(uni, {"UP": up, "FLAT": flat, "WILD": wild, "SPY": spy}, "2026-12-18", watch=["UP"])
    assert doc["count"] == 4 and doc["priced"] == 3 and doc["missing"] == ["GONE"] and doc["stale"] == []
    by = {r["s"]: r for r in doc["rows"]}
    assert by["WILD"]["calm"] is False and by["UP"]["calm"] is True
    assert "WILD" not in doc["rule"]["picks"] and doc["rule"]["picks"][0] == "UP"
    assert by["UP"]["w"] is True and by["FLAT"]["w"] is False
    assert doc["rule"]["risk_on"] is True and doc["rule"]["excluded_volatile"] == 1
    assert by["UP"]["mom_pct"] > by["FLAT"]["mom_pct"]
    assert by["UP"]["rs_3m"] > 0 and "date" not in by["UP"]


def test_spy_trend_filter_turns_off_after_a_fall():
    rising = _series(100 * 1.001 ** np.arange(300))
    assert spy_trend_ok(rising, "2026-12-18") is True
    fallen = _series(list(100 * 1.001 ** np.arange(260)) + [90.0] * 40)
    assert spy_trend_ok(fallen, "2026-12-18") is False


def test_universe_file_is_the_two_indexes():
    u = json.load(open(os.path.join(ROOT, "data", "screener_universe.json"), encoding="utf-8"))
    t = u["tickers"]
    assert 150 <= len(t) <= 200
    assert sum("NDX" in v["in"] for v in t.values()) >= 99 and sum("SP100" in v["in"] for v in t.values()) >= 99
    assert "GOOG" not in t and "GOOGL" in t and "BRK-B" in t
    assert all(v["sector"] and v["name"] for v in t.values())


def test_ai_adds_takes_rule_picks_not_on_the_watchlist_and_skips_stale_files():
    doc = {"asof": "2026-12-18", "rule": {"picks": ["AAA", "MSFT", "BBB", "GONE", "CCC"]},
           "rows": [{"s": s, "name": s.title(), "sector": "X", "ex": "NYSE", "mom_12_1": 50.0 - i, "mom_pct": 99 - i, "vol_1y": 30.0}
                    for i, s in enumerate(["AAA", "MSFT", "BBB", "CCC"])]}
    adds = ai_adds(doc, ["MSFT", "SPY"], "2026-12-21", n=2)
    assert [a["s"] for a in adds] == ["AAA", "BBB"]
    assert adds[0] == {"s": "AAA", "name": "Aaa", "sector": "X", "ex": "NYSE", "mom_12_1": 50.0, "mom_pct": 99, "vol_1y": 30.0}
    assert [a["s"] for a in ai_adds(doc, [], "2026-12-21", n=5)] == ["AAA", "MSFT", "BBB", "CCC"]  # GONE has no row
    assert ai_adds(doc, [], "2027-01-05") == []      # screener older than a week: no adds
    assert ai_adds(None, [], "2026-12-21") == [] and ai_adds(doc, [], "2026-12-21", n=0) == []


def test_universe_names_carry_a_listing_exchange():
    u = json.load(open(os.path.join(ROOT, "data", "screener_universe.json"), encoding="utf-8"))
    assert all(v.get("ex") in ("NASDAQ", "NYSE") for v in u["tickers"].values())
    assert u["tickers"]["AAPL"]["ex"] == "NASDAQ" and u["tickers"]["JPM"]["ex"] == "NYSE"
