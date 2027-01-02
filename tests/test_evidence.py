"""v4.84: the tested evidence table (data/evidence.json) and how the pipeline spots a piece in the AI's reasons."""
import json
import os
import re

import run_protrade as rp
from quant_features import cited_evidence

ROOT = os.path.join(os.path.dirname(__file__), "..")
with open(os.path.join(ROOT, "data", "evidence.json"), encoding="utf-8") as f:
    DOC = json.load(f)
ITEMS = DOC["items"]

# the same case is checked against js/core.js citedEvidence() in tests/browser_smoke.mjs
WDC = {"bias": "bull", "rsi14": 52.7,
       "reasons": ["rules_backtest_3d: dir_rate 68.6%",
                   "rs_20d_vs_spy +9.16% ยืนเหนือ SMA20 (336.43) และ SMA50 (325.37) macd_hist_atr +0.06 ต่ำกว่า SMA200"],
       "features": {"trend_regime": "up", "above_sma200": False, "rs_20d_vs_spy": 9.16, "macd_hist_atr": 0.06}}


def test_cited_needs_the_words_and_the_fact():
    assert cited_evidence(WDC, ITEMS) == ["trend_up", "rs20", "macd", "own_record"]  # below SMA200, so that one is not evidence
    weak = {**WDC, "features": {**WDC["features"], "rs_20d_vs_spy": -1.0, "macd_hist_atr": None}}
    assert cited_evidence(weak, ITEMS) == ["trend_up", "own_record"]
    assert cited_evidence({**WDC, "reasons": ["RSI14 52.7"]}, ITEMS) == ["rsi_mid"]


def test_only_bull_calls_and_missing_data():
    assert cited_evidence({**WDC, "bias": "neutral"}, ITEMS) == []
    assert cited_evidence(None, ITEMS) == [] and cited_evidence(WDC, None) == [] and cited_evidence({"bias": "bull"}, ITEMS) == []


def test_table_is_complete():
    for i in ITEMS:
        re.compile(i["match"])
        assert i["name"] and len(i["p_up"]) == len(i["p_up_all"]) == len(i["n"]) == len(DOC["periods"])
        assert all(0.4 < p < 0.7 for p in i["p_up"] + i["p_up_all"])


def test_prompt_agrees_with_the_table():
    """The prompt says none of these pieces tells direction. If a rerun finds one that does, the text must change too."""
    assert not any(i["works"] for i in ITEMS)
    assert "ไม่เพิ่มโอกาสขึ้น" in rp.EVIDENCE_RULE
    with open(os.path.join(ROOT, "scripts", "run_protrade.py"), encoding="utf-8") as f:
        src = f.read()
    assert "{EVIDENCE_RULE}" in src
    assert 'get("by_ticker", {}).get(sym)' not in src  # a stock's own past record is no longer sent
