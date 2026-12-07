"""data/watchlist.json sanity checks."""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def test_every_default_ticker_has_a_tradingview_exchange():
    # Without "EXCHANGE:" the dashboard's Technical Analysis gauge shows "Permission denied".
    with open(os.path.join(ROOT, "data", "watchlist.json"), encoding="utf-8") as f:
        w = json.load(f)
    ex = w.get("tv_exchange", {})
    missing = [s for s in w["default"] + w.get("benchmarks", []) if s not in ex]
    assert not missing, f"add these to tv_exchange in data/watchlist.json: {missing}"
    assert set(ex.values()) <= {"NASDAQ", "NYSE", "AMEX"}
