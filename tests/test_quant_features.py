"""Unit tests for scripts/quant_features.py (pure functions, no network)."""
import math

import numpy as np
import pandas as pd
import pytest

from quant_features import (
    compute_features,
    compute_track_record,
    confidence_cap,
    quant_signal,
    score_call,
    trend_regime,
)


def make_df(start, slope, n=260, wiggle=2.0):
    """Deterministic OHLCV: linear trend + a sine wiggle (keeps RSI away from 0/100)."""
    idx = pd.bdate_range(end="2026-12-04", periods=n)
    close = np.array([start + slope * i + wiggle * math.sin(i / 3.0) for i in range(n)])
    return pd.DataFrame(
        {"Open": close, "High": close * 1.01, "Low": close * 0.99, "Close": close, "Volume": 1_000_000.0},
        index=idx.strftime("%Y-%m-%d"),
    )


def test_trend_regime_rules():
    assert trend_regime(110, 105, 100) == "up"
    assert trend_regime(90, 95, 100) == "down"
    assert trend_regime(101, 99, 100) == "mixed"
    assert trend_regime(None, 1, 1) == "unknown"


def test_features_uptrend():
    f = compute_features(make_df(100, 0.3), atr14=2.0)
    assert f["trend_regime"] == "up"
    assert f["ret_20d"] > 0 and f["ret_60d"] > 0
    assert f["above_sma200"] is True
    assert f["dist_sma50_atr"] > 0
    assert f["rs_20d_vs_spy"] is None  # filled in later by the runner
    assert f["range_days"] == 252
    assert -5 < f["pct_from_high"] <= 0  # near the top of its 1-year range


def test_features_downtrend_and_short_history():
    f = compute_features(make_df(300, -0.5), atr14=2.0)
    assert f["trend_regime"] == "down"
    assert f["above_sma200"] is False
    short = compute_features(make_df(100, 0.3, n=30), atr14=2.0)
    assert short["sma200"] is None and short["ret_60d"] is None and short["above_sma200"] is None


@pytest.mark.parametrize(
    "regime,rsi,pctb,expected",
    [
        ("up", 55, 0.6, "bull"),
        ("up", 80, 0.9, "neutral"),   # stretched
        ("down", 45, 0.3, "neutral"),  # long/flat: never bear
        ("down", 25, 0.0, "neutral"),  # oversold
        ("mixed", 30, 0.2, "bull"),
        ("mixed", 70, 0.8, "neutral"),  # overbought: stand aside
        ("mixed", 50, 0.5, "neutral"),
    ],
)
def test_quant_signal(regime, rsi, pctb, expected):
    assert quant_signal({"trend_regime": regime, "bb_pctb": pctb}, rsi)["bias"] == expected


def test_quant_signal_without_rsi():
    assert quant_signal({"trend_regime": "up"}, None)["bias"] == "neutral"


PRICES = {
    "2026-12-01": {"AAA": [100, 100.0], "SPY": [500, 500.0]},
    "2026-12-02": {"AAA": [100, 102.0], "SPY": [500, 501.0]},
    "2026-12-03": {"AAA": [102, 104.0], "SPY": [501, 505.0]},
    "2026-12-04": {"AAA": [104, 103.0], "SPY": [505, 510.0]},
}


def rec(bias, date="2026-12-02", target="2026-12-04", entry=102.0, outcome="hit", **kw):
    r = {"ticker": "AAA", "bias": bias, "date": date, "target_date": target, "entry_close": entry,
         "confidence": 60, "outcome": outcome}
    r.update(kw)
    return r


def test_score_call_bull_and_bear():
    s = score_call(rec("bull"), PRICES)
    # AAA 102 -> 103 = +0.98%; SPY 501 -> 510 = +1.80%; excess = -0.82%
    assert s["ret_pct"] == pytest.approx(0.980, abs=1e-3)
    assert s["spy_ret_pct"] == pytest.approx(1.796, abs=1e-3)
    assert s["excess_pct"] == pytest.approx(-0.816, abs=1e-3)
    assert s["signed_excess_pct"] == pytest.approx(-0.816, abs=1e-3)  # bull lost to SPY
    b = score_call(rec("bear"), PRICES)
    assert b["signed_ret_pct"] == pytest.approx(-0.980, abs=1e-3)
    assert b["signed_excess_pct"] == pytest.approx(0.816, abs=1e-3)  # bear beat SPY on relative basis


def test_score_call_neutral_and_missing():
    n = score_call(rec("neutral"), PRICES)
    assert n["signed_ret_pct"] is None and n["signed_excess_pct"] is None and n["ret_pct"] is not None
    assert score_call(rec("bull", target="2026-12-09"), PRICES) is None


def test_track_record_directional_and_fair():
    records = [
        rec("bull", date="2026-12-01", target="2026-12-03", entry=100.0, quant_bias="bull"),  # up 4%, SPY +1%
        rec("bear", date="2026-12-02", target="2026-12-04", entry=102.0, outcome="miss", quant_bias="bull"),
        rec("neutral", outcome="miss"),
        rec("bull", target="2026-12-09", outcome=None),  # pending: ignored
    ]
    tr = compute_track_record(records, PRICES)
    assert tr["resolved"] == 3
    assert tr["hit_rate"] == pytest.approx(1 / 3, abs=1e-3)
    d = tr["directional"]
    assert d["n"] == 2 and d["ai_rate"] == 0.5 and d["always_bull_rate"] == 1.0
    assert d["quant_n"] == 2 and d["quant_rate"] == 1.0
    fair = tr["fair"]
    assert fair["ai"]["n"] == 2 and fair["always_bull"]["n"] == 2 and fair["quant"]["n"] == 2
    # bull call: +4% vs SPY +1% -> excess +3; bear call: AAA +0.98 vs SPY +1.80 -> signed excess +0.82
    assert fair["ai"]["avg_excess_pct"] == pytest.approx((3.0 + 0.816) / 2, abs=1e-2)
    assert fair["ai"]["beat_spy_rate"] == 1.0
    assert tr["by_ticker"]["AAA"]["n"] == 3


@pytest.mark.parametrize(
    "n,rate,expected",
    [(0, None, None), (19, 0.2, None), (20, 0.382, 55), (34, 0.70, 85), (50, 0.95, 90)],
)
def test_confidence_cap(n, rate, expected):
    assert confidence_cap({"directional": {"n": n, "ai_rate": rate}}) == expected


def test_bear_cap_only_touches_bear_calls():
    from quant_features import apply_bear_cap, BEAR_CONF_CAP, LONG_RUN
    assert apply_bear_cap(80, "bear") == BEAR_CONF_CAP and apply_bear_cap(50, "bear") == 50
    assert apply_bear_cap(80, "bull") == 80 and apply_bear_cap(80, "neutral") == 80
    # the cap is justified only while long-run bear hit rates stay at or below it
    assert max(LONG_RUN["rules_bear_hit"]) * 100 <= BEAR_CONF_CAP


def test_state_base_rate_lookup():
    from quant_features import market_state, state_base_rate, STATE_BASE_RATES, LONG_RUN
    assert market_state(-3.0, 25) == "below200/oversold"
    assert market_state(2.0, 50) == "above200/mid" and market_state(2.0, 70) == "above200/overbought"
    assert market_state(None, 50) is None and state_base_rate({}, 50) is None
    sb = state_base_rate({"dist_sma200_atr": -6.4}, 28.0)
    assert sb["state"] == "below200/oversold" and sb["thin"] is False and min(sb["p_up_3d"]) > 0.55
    assert state_base_rate({"dist_sma200_atr": 1.0}, 75)["thin"] is False
    assert state_base_rate({"dist_sma200_atr": -1.0}, 75)["thin"] is True  # tiny sample is flagged
    for row in STATE_BASE_RATES.values():  # every row carries both halves
        assert len(row["p_up_3d"]) == len(row["excess_vs_spy_pct"]) == len(row["n"]) == 2
    assert LONG_RUN["last_day_follow_hit"] == [0.499, 0.499]
    assert sb["stocks"] == 165  # v4.78: the page says how many stocks the number comes from
    assert [k for k, row in STATE_BASE_RATES.items() if max(row["p_up_3d"]) < 0.5] == ["below200/overbought"]  # the prompt names it


def test_payoff_stats_right_often_but_losing():
    from quant_features import payoff_stats
    p = payoff_stats([0.5, 0.5, 0.5, -3.0])  # right 3 of 4 times, still loses money
    assert p["n"] == 4 and p["win_rate"] == 0.75
    assert p["avg_win_pct"] == 0.5 and p["avg_loss_pct"] == 3.0
    assert p["expectancy_pct"] < 0 and p["payoff_ratio"] == round(0.5 / 3.0, 2)
    assert payoff_stats([]) is None
    assert payoff_stats([1.0, 2.0])["payoff_ratio"] is None  # no losses yet


def test_bear_guard():
    from quant_features import bear_guard
    up = {"state": "below200/mid", "p_up_3d": [0.559, 0.518], "thin": False}
    down = {"state": "below200/overbought", "p_up_3d": [0.482, 0.406], "thin": False}
    thin = {"state": "below200/overbought", "p_up_3d": [0.6, 0.6], "thin": True}
    assert bear_guard("bear", up) == ("neutral", "bear_vs_base_rate")
    assert bear_guard("bear", None) == ("neutral", "bear_vs_base_rate")  # no state: overall base is >50% up
    assert bear_guard("bear", down) == ("bear", None)
    assert bear_guard("bear", thin) == ("neutral", "bear_vs_base_rate")  # thin but clearly up-leaning
    assert bear_guard("bear", dict(down, thin=True)) == ("bear", None)  # thin but down in both halves
    assert bear_guard("bear", {"p_up_3d": [0.49, 0.52], "thin": False}) == ("neutral", "bear_vs_base_rate")
    assert bear_guard("bull", up) == ("bull", None) and bear_guard("neutral", None) == ("neutral", None)


def test_month_range_known_answers():
    import math

    import pandas as pd
    from quant_features import atr_share_1y, month_range
    w = math.sqrt(20 * (0.02 ** 2 + 0.04 ** 2) / 2)
    assert month_range(100, 2, 0.04) == [round(100 * math.exp(-0.691 * w), 2), round(100 * math.exp(0.94 * w), 2)]
    e = math.hypot(w, 0.06)
    assert month_range(100, 2, 0.04, 20, 6.0) == [round(100 * math.exp(-0.691 * e), 2), round(100 * math.exp(0.94 * e), 2)]
    assert month_range(100, 2, 0.04, 21, 6.0) == month_range(100, 2, 0.04, None, 6.0) == month_range(100, 2, 0.04, 3, None) == month_range(100, 2, 0.04)
    assert month_range(100, 2, None) is None and month_range(100, None, 0.04) is None and month_range(0, 2, 0.04) is None
    flat = pd.DataFrame({"High": [101.0] * 300, "Low": [99.0] * 300, "Close": [100.0] * 300})
    assert abs(atr_share_1y(flat) - 0.02) < 1e-9 and atr_share_1y(flat.head(150)) is None


def test_prob_up_is_read_strictly_and_its_base_rate_is_fixed():
    from quant_features import base_prob_up, read_prob_up
    assert [read_prob_up(v) for v in (53, "47", 52.6, 0, 100, 1)] == [53, 47, 53, 0, 100, 1]
    assert [read_prob_up(v) for v in (None, "", "ราว 55", 0.55, -1, 101, True, float("nan"))] == [None] * 8
    state = {"p_up_3d": [0.559, 0.518]}
    assert base_prob_up(state, False) == 53.85 and base_prob_up(None, False) == 54.4
    assert base_prob_up(state, True) == base_prob_up(None, True) == 58.4


def test_guarded_bear_counterfactual():
    from quant_features import compute_track_record
    prices = {"2026-01-02": {"X": [10, 10.0], "SPY": [1, 100.0]}, "2026-01-07": {"X": [11, 11.0], "SPY": [1, 101.0]}}
    rec = {"date": "2026-01-02", "ticker": "X", "bias": "neutral", "bias_raw": "bear", "guard": "bear_vs_base_rate",
           "confidence": 55, "horizon": "3d", "entry_close": 10.0, "target_date": "2026-01-07", "outcome": "miss",
           "outcome_close": 11.0}
    g = compute_track_record([rec], prices)["guarded_bear"]
    assert g["n"] == 1 and g["expectancy_pct"] == -10.0  # the short would have lost 10%


def test_vix_snapshot_bands_and_rank():
    from quant_features import vix_snapshot
    assert vix_snapshot([15.0] * 10) is None
    s = vix_snapshot([float(x) for x in range(10, 40)])  # 10..39, last 39
    assert s["close"] == 39.0 and s["band"] == "stress" and s["pct_rank_1y"] == round(29 / 30, 3)
    assert vix_snapshot([20.0] * 30 + [14.0])["band"] == "calm"
    assert vix_snapshot([20.0] * 30 + [22.0])["chg_1d_pct"] == 10.0
