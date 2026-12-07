"""v4.8: long-history research (no network: synthetic data only)."""
import json

import numpy as np
import pandas as pd

import long_research as lr
import run_protrade as rp

FRENCH_SAMPLE = """This file was created by CMPT_ME_BEME_RETS_DAILY using the 202609 CRSP database.

,Mkt-RF,SMB,HML,RF
19260701,    0.09,   -0.25,   -0.27,    0.01
19260702,    0.45,   -0.33,   -0.06,    0.01
19260706,  -99.99,    0.30,   -0.39,    0.01

Annual Factors: January-December
,Mkt-RF,SMB,HML,RF
1927,   29.47,   -2.46,   -3.75,    3.12
"""


def test_parse_french_csv_daily_block_only():
    df = lr.parse_french_csv(FRENCH_SAMPLE)
    assert list(df.columns) == ["Mkt-RF", "SMB", "HML", "RF"]
    assert list(df.index) == ["1926-07-01", "1926-07-02", "1926-07-06"]  # stops before the annual block
    assert abs(df.loc["1926-07-02", "Mkt-RF"] - 0.0045) < 1e-12
    assert np.isnan(df.loc["1926-07-06", "Mkt-RF"])  # -99.99 = missing


def _bdays(start, end):
    return [d.strftime("%Y-%m-%d") for d in pd.bdate_range(start, end)]


def test_onoff_stats_finds_planted_effect_and_not_noise():
    rng = np.random.default_rng(1)
    idx = _bdays("1990-01-01", "2020-12-31")
    sig = pd.Series(rng.integers(0, 2, len(idx)).astype(float), index=idx)
    noise = pd.Series(rng.normal(0, 1, len(idx)), index=idx)
    real = lr.onoff_stats(sig, noise + 0.3 * sig, 1)
    assert real["diff"] > 0.2 and real["ci95"][0] > 0
    fake = lr.onoff_stats(sig, noise, 1)
    assert fake["ci95"][0] < 0 < fake["ci95"][1]
    # overlapping 21-day holds: the same numbers count as ~21x fewer independent samples -> wider interval
    wide = lr.onoff_stats(sig, noise + 0.3 * sig, 21)
    assert (wide["ci95"][1] - wide["ci95"][0]) > 4 * (real["ci95"][1] - real["ci95"][0])
    assert lr.onoff_stats(sig.iloc[:10], noise.iloc[:10], 1) is None  # too few


def test_verdict_rules():
    d = {"diff": 0.5, "z": 4.0}
    assert lr.verdict(d, {"diff": 0.4, "z": 2.5}, 3.0) == "survived"
    assert lr.verdict(d, {"diff": 0.1, "z": 0.5}, 3.0) == "weakened"
    assert lr.verdict(d, {"diff": -0.1, "z": -0.5}, 3.0) == "failed"
    assert lr.verdict({"diff": 0.5, "z": 2.0}, {"diff": 0.4, "z": 2.5}, 3.0) == "none"  # not beyond Bonferroni
    assert lr.verdict(d, None, 3.0) == "untested"


def test_signals_have_no_look_ahead():
    rng = np.random.default_rng(2)
    idx = _bdays("2000-01-01", "2004-12-31")
    close = pd.Series(100 * np.exp(np.cumsum(rng.normal(0, 0.01, len(idx)))), index=idx)
    a = lr.market_signals(close)
    changed = close.copy()
    changed.iloc[-100:] *= 1.5  # rewrite the future
    b = lr.market_signals(changed)
    cut = idx[-102]  # turn_of_month looks at tomorrow's calendar date only, never its price
    for k in a:
        pd.testing.assert_series_equal(a[k].loc[:cut], b[k].loc[:cut], check_names=False)


def _synthetic():
    rng = np.random.default_rng(3)
    idx = _bdays("1970-01-01", "2026-12-04")
    spx = pd.Series(100 * np.exp(np.cumsum(rng.normal(0.0003, 0.01, len(idx)))), index=idx)
    factors = pd.DataFrame({"Mkt-RF": rng.normal(0.0008, 0.01, len(idx)),  # strong premium everywhere
                            "SMB": rng.normal(0, 0.005, len(idx)),
                            "HML": rng.normal(0, 0.005, len(idx)),
                            "Mom": rng.normal(0, 0.006, len(idx))}, index=idx)
    sidx = _bdays("1999-01-01", "2026-12-04")
    sectors = {s: pd.Series(50 * np.exp(np.cumsum(rng.normal(0.0002, 0.012, len(sidx)))), index=sidx)
               for s in lr.SECTOR_ETFS}
    return spx, factors, sectors


def test_build_report_structure_and_verdicts():
    spx, factors, sectors = _synthetic()
    r = lr.build_report(spx, factors, sectors)
    json.dumps(r, allow_nan=False)  # strict JSON for the dashboard
    assert r["tests_count"] == len(r["tests"]) == 18
    assert r["z_threshold"] > 2.9  # Bonferroni for 18 tests
    by = {t["id"]: t for t in r["tests"]}
    assert by["prem_mkt"]["verdict"] == "survived"
    assert sum(r["verdict_counts"].values()) == 18
    assert all(isinstance(t["today_on"], bool) for t in r["tests"] if t["kind"] == "onoff")
    assert len(by["sector_mom_21d"]["today_top"]) == 3
    assert "1970s" in by["trend200_3d"]["by_decade"] and "2020s" in by["trend200_3d"]["by_decade"]
    fp = r["for_prompt"]
    assert [b["id"] for b in fp["survived"]] == [t["id"] for t in r["tests"] if t["verdict"] == "survived"]
    assert {"weakened", "failed", "holdout_only_unconfirmed", "note"} <= set(fp)
    # pure noise patterns must not "survive": that would mean the method finds luck
    assert sum(1 for t in r["tests"] if t["verdict"] == "survived" and t["id"] != "prem_mkt") <= 1


def test_build_report_without_factors_or_sectors():
    spx, _, _ = _synthetic()
    r = lr.build_report(spx)
    assert r["tests_count"] == 12 and "factors" not in r["data_spans"]


def test_research_context_for_prompt():
    assert rp.research_context(None) is None
    assert rp.research_context({"tests": []}) is None
    ctx = rp.research_context({"asof": "2026-12-04", "split": "2005-12-31", "tests_count": 18,
                               "for_prompt": {"survived": [{"id": "prem_mkt"}], "weakened": [], "failed": []}})
    assert ctx["holdout_from"] == "2005-12-31" and ctx["survived"][0]["id"] == "prem_mkt"
