"""v4.9: hourly schedule gate, calibrated confidence, evidence bar for rules, small per-ticker records, ETF events."""
import json
import os
import re
from datetime import datetime

import schedule_gate as gate
from events import fetch_events
from quant_features import calibrated_confidence, compute_track_record, ticker_record, ticker_recent

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HOL = ["2026-12-25"]


def et(y, mo, d, h, mi=0):
    return datetime(y, mo, d, h, mi, tzinfo=gate.ET)


def test_expected_asof_waits_for_the_close_and_skips_weekends_and_holidays():
    assert gate.expected_asof(HOL, et(2026, 12, 11, 16, 29)) == "2026-12-10"  # Fri before 16:30
    assert gate.expected_asof(HOL, et(2026, 12, 11, 16, 30)) == "2026-12-11"
    assert gate.expected_asof(HOL, et(2026, 12, 13, 10)) == "2026-12-11"      # Sunday
    assert gate.expected_asof(HOL, et(2026, 12, 25, 20)) == "2026-12-24"      # Christmas


def test_a_skipped_day_stays_done():
    # v4.8 bug: after one skip the status was "skipped", so the next run on the same day redid the analysis
    for status in ("ok", "skipped"):
        due, _ = gate.decide({"last_ok_asof": "2026-12-11", "status": status}, "2026-12-11")
        assert not due
    assert gate.decide({"last_ok_asof": "2026-12-10", "status": "ok"}, "2026-12-11")[0]
    assert gate.decide({"last_ok_asof": "2026-12-11", "status": "ok"}, "2026-12-11", force=True)[0]


def test_partial_or_failed_days_retry_a_few_times_then_stop():
    hb = {"last_ok_asof": "2026-12-11", "status": "partial", "expected_asof": "2026-12-11", "attempts": 2}
    assert gate.decide(hb, "2026-12-11")[0]
    hb["attempts"] = gate.MAX_ATTEMPTS
    due, why = gate.decide(hb, "2026-12-11")
    assert not due and "force_run" in why
    assert gate.decide(hb, "2026-12-14")[0]          # a new trading day starts over
    assert gate.next_attempt(hb, "2026-12-11") == gate.MAX_ATTEMPTS + 1
    assert gate.next_attempt(hb, "2026-12-14") == 1


def test_gate_main_writes_github_output(tmp_path, monkeypatch):
    (tmp_path / "watchlist.json").write_text(json.dumps({"holidays": []}), encoding="utf-8")
    (tmp_path / "heartbeat.json").write_text(json.dumps({"last_ok_asof": "2026-12-11", "status": "skipped"}), encoding="utf-8")
    out = tmp_path / "gh_out"
    monkeypatch.setenv("GITHUB_OUTPUT", str(out))
    monkeypatch.setenv("FORCE_RUN", "false")
    assert gate.main(str(tmp_path), et(2026, 12, 13, 10)) is False
    assert gate.main(str(tmp_path), et(2026, 12, 14, 17)) is True
    assert out.read_text().splitlines() == ["due=false", "due=true"]


def _steps(text):
    """{step name: step text} from the workflow, without a YAML dependency (CI installs none)."""
    parts = re.split(r"\n      - name: ", text)
    return {p.split("\n", 1)[0].strip(): p for p in parts[1:]}


def test_workflow_runs_hourly_and_only_does_work_when_due():
    text = open(os.path.join(REPO, ".github/workflows/protrade_daily.yml"), encoding="utf-8").read()
    assert re.findall(r"- cron: '([^']+)'", text) == ["23 * * * *"]
    steps = _steps(text)
    assert "ref: main" in steps["Checkout repository"]
    assert "python3 scripts/schedule_gate.py" in steps["Is a new trading day due?"]
    for name in ("Set up Python 3.11", "Install dependencies", "Run ProTrade Quant Pipeline (Phase 0-6)",
                 "Commit and push updated data files"):
        assert "if: steps.gate.outputs.due == 'true'" in steps[name], name
    rec = steps["Record the failed attempt"]
    assert "failure()" in rec and "git add data/heartbeat.json data/lessons.json" in rec


def _rec(date, conf, bias, entry, target, ticker="AAA", target_date="2026-12-04"):
    return {"date": date, "ticker": ticker, "bias": bias, "confidence": conf, "entry_close": entry,
            "target_date": target_date, "horizon": "3d", "outcome": "hit" if (target > entry) == (bias == "bull") else "miss"}


def test_calibration_shows_high_confidence_that_did_not_pay_and_shrinks_by_days():
    prices = {"2026-12-04": {}}
    recs = []
    # 30 days: confident (70+) calls right 1 time in 3, modest (<60) calls right 2 times in 3
    for d in range(30):
        day = f"2026-11-{d + 1:02d}" if d < 30 else None
        t_hi, t_lo = f"H{d}", f"L{d}"
        up_hi = d % 3 == 0
        up_lo = d % 3 != 0
        prices["2026-12-04"][t_hi] = [100, 101 if up_hi else 99]
        prices["2026-12-04"][t_lo] = [100, 101 if up_lo else 99]
        recs.append(_rec(day, 72, "bull", 100, 101 if up_hi else 99, t_hi))
        recs.append(_rec(day, 55, "bull", 100, 101 if up_lo else 99, t_lo))
    tr = compute_track_record(recs, prices)
    cal = tr["calibration"]
    assert cal["70-79"]["n"] == 30 and cal["70-79"]["days"] == 30
    assert cal["70-79"]["rate"] < 0.4 < cal["<60"]["rate"]
    base = tr["directional"]["ai_rate"]
    assert cal["70-79"]["rate"] < cal["70-79"]["calibrated"] < base < cal["<60"]["calibrated"] < cal["<60"]["rate"]
    assert calibrated_confidence(72, tr) == round(100 * cal["70-79"]["calibrated"])
    assert calibrated_confidence(85, tr) == round(100 * base)  # no 80+ calls yet: the overall rate
    assert calibrated_confidence(72, {"directional": {"ai_rate": None}}) is None


def test_no_calibration_before_enough_calls():
    prices = {"2026-12-04": {"AAA": [100, 101]}}
    tr = compute_track_record([_rec("2026-11-30", 70, "bull", 100, 101)], prices)
    assert tr["calibration"] == {}
    assert calibrated_confidence(70, tr) is None


def test_small_per_ticker_record_is_flagged():
    r = ticker_record({"hits": 6, "n": 7, "rate": 0.857})
    assert r["too_small"] and r["ci95"][0] < 0.5  # 6 of 7 is consistent with a coin flip
    assert not ticker_record({"hits": 30, "n": 40, "rate": 0.75})["too_small"]
    assert ticker_record(None) is None


def test_rules_below_the_evidence_bar_stay_out_of_prompts():
    src = open(os.path.join(REPO, "scripts/run_protrade.py"), encoding="utf-8").read()
    assert 'int(r.get("n_eff") or 0) >= min_n_eff' in src


class _T:
    def __init__(self, sym):
        self.sym = sym
        self.calendar_reads = 0

    @property
    def calendar(self):
        self.calendar_reads += 1
        return {"Earnings Date": []}

    def get_news(self, count=10):
        return []


def test_funds_skip_the_earnings_lookup_but_keep_headlines():
    made = {}

    def factory(sym):
        made[sym] = _T(sym)
        return made[sym]

    ev = fetch_events(["SPY", "MSFT"], "2026-12-11", factory, lambda a, b: 1, log=lambda *_: None, no_earnings={"SPY"})
    assert set(ev) == {"SPY", "MSFT"}
    assert made["SPY"].calendar_reads == 0 and made["MSFT"].calendar_reads == 1


def test_ticker_recent_counts_same_direction_misses_known_by_asof():
    def c(d, bias, out=None, od=None, sym="LLY", ret=None):
        return {"date": d, "ticker": sym, "bias": bias, "outcome": out, "outcome_date": od, "ret_pct": ret}
    H = [c("2026-12-01", "bull", "hit", "2026-12-04", ret=1.2),
         c("2026-12-02", "bull", "miss", "2026-12-07", ret=-1.0),
         c("2026-12-03", "bull", "miss", "2026-12-08", ret=-2.0),
         c("2026-12-04", "bull", "miss", "2026-12-09", ret=-0.5),
         c("2026-12-08", "bull", "miss", "2026-12-11"),           # result not known on the 10th
         c("2026-12-09", "neutral"),                               # still open
         c("2026-12-09", "bear", "hit", "2026-12-09", sym="BSX"),  # other ticker
         c("2026-12-10", "bull")]                                  # same day as asof: not prior
    r = ticker_recent(H, "LLY", "2026-12-10")
    assert r["miss_streak"] == {"bias": "bull", "n": 3}
    assert [x["date"] for x in r["last"]] == ["2026-12-04", "2026-12-03", "2026-12-02", "2026-12-01"]
    assert r["open_calls"] == {"neutral": 1}
    assert ticker_recent(H, "LLY", "2026-12-12")["miss_streak"]["n"] == 4
    assert ticker_recent(H, "BSX", "2026-12-10") == {"last": [{"date": "2026-12-09", "bias": "bear", "outcome": "hit",
                                                               "ret_pct": None}], "miss_streak": None, "open_calls": None}
    assert ticker_recent(H, "SPY", "2026-12-10") is None
