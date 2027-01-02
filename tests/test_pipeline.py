"""End-to-end tests of scripts/run_protrade.py, fully offline.

Each test runs main() in a temp copy of data/ with a fake yfinance (synthetic prices) and a fake
Gemini client, so CI never depends on Yahoo Finance or an API key."""
import json
import math
import os
import shutil
import types as pytypes

import numpy as np
import pandas as pd
import pytest

import run_protrade as rp
import alert

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))


# ---------------------------------------------------------------- fakes
class FakeYF:
    def __init__(self, asof):
        self.idx = pd.bdate_range(end=asof, periods=260)
        self.fail_batch = False
        self.missing = set()  # symbols Yahoo has no data for
        self.calls = []

    def frame(self, sym):
        k = sum(ord(c) for c in sym)
        slope = ((k % 7) - 3) * 0.08  # some tickers trend up, some down
        base = 100 + (k % 50)
        close = np.array([base + slope * i + 1.5 * math.sin(i / 3.0 + k) for i in range(len(self.idx))])
        return pd.DataFrame(
            {"Open": close, "High": close * 1.01, "Low": close * 0.99, "Close": close, "Adj Close": close,
             "Volume": 1_000_000.0 + k},
            index=self.idx,
        )

    def __call__(self, tickers, *args, **kwargs):
        self.calls.append(tickers)
        if isinstance(tickers, list):
            if self.fail_batch:
                raise RuntimeError("database is locked")
            return pd.concat({s: self.frame(s) for s in tickers if s not in self.missing}, axis=1)  # group_by='ticker' layout
        if tickers in self.missing:
            return pd.DataFrame()
        df = self.frame(tickers)
        if kwargs.get("multi_level_index", True):  # yfinance >= 0.2.51 default: (Price, Ticker)
            df.columns = pd.MultiIndex.from_product([df.columns, [tickers]])
        return df


class FakeTickerFactory:
    """yf.Ticker stand-in: NVDA reports earnings 2 trading days after asof; ETFs have no calendar."""

    def __init__(self, asof, earnings_date):
        self.asof, self.earnings_date, self.calls = asof, earnings_date, []

    def __call__(self, sym):
        self.calls.append(sym)
        outer = self

        class T:
            @property
            def calendar(self):
                if sym in ("SPY", "QQQ", "DIA", "SCHD", "VGT"):
                    raise RuntimeError("404 No fundamentals data found")
                return {"Earnings Date": [rp.date.fromisoformat(outer.earnings_date if sym == "NVDA" else "2027-02-20")]}

            def get_news(self, count=10):
                return [{"content": {"title": f"{sym} headline", "pubDate": f"{outer.asof}T20:00:00Z",
                                     "provider": {"displayName": "Wire"}}}]

        return T()


class FakeGemini:
    """responder(model, has_schema, payload) -> dict to return, or raises."""

    def __init__(self, responder=None):
        self.calls = []
        self.responder = responder or self.default

    @staticmethod
    def default(model, has_schema, payload):
        if "tickers" not in payload:
            return {k: f"**ข้อเท็จจริง** {k}" for k in ("macro_md", "analyst_md", "critic_md", "risk_md")}
        return {
            sym: {"bias": t["quant_signal"]["bias"], "confidence": 90, "horizon": "3d",
                  "reasons": ["r1", "r2"], "risks": ["k1"], "catalyst": "c",
                  "long_term": {"view": "v", "zone": "z"}, "prob_up": 53}
            for sym, t in payload["tickers"].items()
        }

    def client(self, api_key=None, http_options=None):
        outer = self

        class Models:
            def generate_content(self, model, contents, config):
                payload = json.loads(contents)
                schema = getattr(config, "response_json_schema", None)
                outer.calls.append({"model": model, "schema": schema, "kind": "micro" if "tickers" in payload else "macro",
                                    "system": str(getattr(config, "system_instruction", ""))})
                out = outer.responder(model, schema is not None, payload)
                text = json.dumps(out, ensure_ascii=False)
                if schema is None:
                    text = "Here you go:\n```json\n" + text + "\n```"  # free text must still parse
                return pytypes.SimpleNamespace(text=text)

        return pytypes.SimpleNamespace(models=Models())


# ---------------------------------------------------------------- fixture
@pytest.fixture
def sandbox(tmp_path, monkeypatch):
    shutil.copytree(os.path.join(REPO, "data"), tmp_path / "data")
    monkeypatch.chdir(tmp_path)
    monkeypatch.setenv("GEMINI_API_KEY", "fake-key")
    monkeypatch.setenv("FORCE_RUN", "true")
    monkeypatch.setenv("USE_SEARCH", "false")
    monkeypatch.setenv("GEMINI_MODEL", "model-a")
    monkeypatch.setenv("GEMINI_FALLBACK_MODELS", "model-b,model-c")
    monkeypatch.setattr(rp, "SLEEP_SECONDS", 0)
    monkeypatch.setattr(rp, "SCREEN_ADDS", 0)  # v4.67: tests that want screener picks turn them on
    sleeps = []
    monkeypatch.setattr(rp.time, "sleep", sleeps.append)
    monkeypatch.setattr(rp, "OVERLOAD_RETRY_WAITS", [30, 60])
    rp.unusable_models.clear()

    holidays = json.load(open("data/watchlist.json", encoding="utf-8"))["holidays"]
    # the full NYSE calendar, like the pipeline: watchlist.json alone misses 2027-01-01, so these tests failed on that holiday
    this_year = rp.datetime.now().year
    asof = rp.get_expected_asof(rp.build_calendar([this_year - 1, this_year, this_year + 1], extra_holidays=holidays)["holidays"])
    # The copied data may already hold real calls for today's trading day (the bot ran); drop them so each
    # test sees only the calls its own run makes.
    for name in os.listdir("data/history"):
        hp = os.path.join("data/history", name)
        recs = json.load(open(hp, encoding="utf-8"))
        with open(hp, "w", encoding="utf-8") as f:
            json.dump([r for r in recs if r.get("date") != asof], f)
    yf = FakeYF(asof)
    monkeypatch.setattr(rp.yf, "download", yf)
    cal = rp.build_calendar([int(asof[:4]) - 1, int(asof[:4]), int(asof[:4]) + 1])["holidays"]
    tick = FakeTickerFactory(asof, rp.add_trading_days(asof, 2, cal))
    monkeypatch.setattr(rp.yf, "Ticker", tick)
    gem = FakeGemini()
    monkeypatch.setattr(rp.genai, "Client", gem.client)
    return pytypes.SimpleNamespace(asof=asof, yf=yf, gem=gem, tick=tick, sleeps=sleeps, path=tmp_path)


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


WATCHLIST = load(os.path.join(REPO, "data", "watchlist.json"))["default"]


# ---------------------------------------------------------------- tests
def test_failed_step_is_recorded_not_silent(sandbox, monkeypatch):
    # v4.17: the paper portfolio stopped at 2026-12-11 while every run said "ok"; a failed part must be recorded
    def boom(*a, **k):
        raise ZeroDivisionError("division by zero")
    monkeypatch.setattr(rp, "build_portfolio_doc", boom)
    rp.main()
    hb = load("data/heartbeat.json")
    assert hb["status"] == "ok"
    assert hb["warnings"] == ["Paper portfolio failed: division by zero"]
    assert load("data/analysis.json")["meta"]["warnings"] == hb["warnings"]


def test_happy_path(sandbox):
    rp.main()
    assert load("data/heartbeat.json")["warnings"] == []
    a = load("data/analysis.json")
    meta = a["meta"]
    assert meta["status"] == "ok"
    assert meta["asof"] == sandbox.asof
    assert meta["version"] == rp.SYSTEM_VERSION
    assert list(a["tickers"]) == WATCHLIST

    cap = meta["track_record"]["confidence_cap"]
    for sym, t in a["tickers"].items():
        assert t["bias"] in ("bull", "bear", "neutral")
        assert t["quant"]["bias"] == t["bias"]  # fake AI copies the rules signal
        assert t["features"]["trend_regime"] in ("up", "down", "mixed")
        assert t["confidence_raw"] == 90
        expected = min(90, cap) if cap else 90
        if sym == "NVDA":  # earnings 2 trading days out, inside the 3d horizon
            assert t["earnings_in_window"] is True
            expected = min(expected, rp.EARNINGS_CONF_CAP)
            assert any("งบ" in r for r in t["risks"])
        else:
            assert t["earnings_in_window"] is False
        assert t["confidence"] == expected
        assert t["events"]["headlines"][0]["title"] == f"{sym} headline"
        if sym != "SPY":
            assert t["features"]["rs_20d_vs_spy"] is not None

    # v4.70: the levels are kept with each call so their chances can be scored later
    assert all(r["support"] < r["resistance"] and r["support"] == a["tickers"][r["ticker"]]["levels"]["support"]
               for r in load(f"data/history/history_{sandbox.asof[:7]}.json") if r["date"] == sandbox.asof)
    # v4.69: a call with a report inside its horizon keeps the average past-report move its 3-day range used
    hist = {r["ticker"]: r for r in load(f"data/history/history_{sandbox.asof[:7]}.json") if r["date"] == sandbox.asof}
    em = a["tickers"]["NVDA"]["events"].get("earnings_moves") or {}
    assert hist["NVDA"]["earnings_move_pct"] == (em.get("avg_abs_move_pct") if (em.get("n") or 0) >= 4 else None)
    assert all(r["earnings_move_pct"] is None for s, r in hist.items() if s != "NVDA")
    # v4.80: the page and the later scoring agree on whether the news reaches the price inside the window
    assert all(r["report_after_window"] is a["tickers"][s]["report_after_window"] for s, r in hist.items())
    assert not any(r["report_after_window"] and not r["earnings_in_window"] for r in hist.values())

    # v4.71: both prompts carry the seasonality rule, filled in (no leftover placeholder)
    assert {c["kind"] for c in sandbox.gem.calls} == {"macro", "micro"}
    assert all(rp.SEASON_RULE in c["system"] and "SEASON_RULE" not in c["system"] for c in sandbox.gem.calls)

    # v4.76: a 1-month range around the close, stored with the call as well
    for s, r in hist.items():
        lo, hi = r["month_range"]
        assert lo < r["entry_close"] < hi and a["tickers"][s]["month_range"] == [lo, hi]

    # v4.74: every ticker gets a chance of a higher close, neutral or not, next to the base rate of that day
    assert all(r["prob_up_ai"] == 53 and 40 < r["prob_up_base"] < 65 for r in hist.values()) and len(hist) == len(WATCHLIST)
    assert hist["SPY"]["prob_up_base"] == 58.4 and a["tickers"]["SPY"]["prob_up_ai"] == 53
    assert all((rp.PROB_RULE in c["system"]) == (c["kind"] == "micro") for c in sandbox.gem.calls)

    # every Gemini call asked for structured JSON, micro schemas require exactly the batch tickers
    assert sandbox.gem.calls and all(c["schema"] is not None for c in sandbox.gem.calls)
    micro = [c for c in sandbox.gem.calls if c["kind"] == "micro"]
    covered = [s for c in micro for s in c["schema"]["required"]]
    assert sorted(covered) == sorted(WATCHLIST)

    assert "fair_vs_spy" in meta["track_record"]
    assert load("data/heartbeat.json")["status"] == "ok"

    # Rules backtest + paper portfolios are written every run
    pf = load("data/portfolio.json")
    assert pf["asof"] == sandbox.asof
    assert pf["backtest"]["summary"]["rules"]["n"] > 0
    assert pf["backtest"]["rules"]["curve"] and pf["backtest"]["always_bull"]["curve"]
    assert pf["live"]["ai"] is not None and pf["live"]["ai"]["curve"]
    assert "ai_long" in pf["live"] and "ai_short" in pf["live"]
    # v4.7: same rules test on the fixed large-cap universe, intervals, earnings split, data index
    uni = pf["backtest_universe"]
    assert uni and uni["summary"]["rules"]["n"] > 0 and uni["rules"]["curve"]
    assert len(uni["summary"]["by_ticker"]) > 10  # long/flat rules: names that only fell get no calls
    fw = load("data/forward_test.json")  # v4.19 forward test: starts on the first run, one point per day
    assert fw["started"] <= sandbox.asof and fw["plans"]["SPY"]["curve"][-1][0] == sandbox.asof
    assert fw["summary"]["SPY"]["vs_spy_pct"] == 0
    assert fw["dca"]["summary"]["DCA_SPY"]["paid_thb"] >= 10000  # v4.20 savings plans in baht
    br = meta["track_record"]["base_rates"]  # v4.18: outside view travels with the track record
    assert br["long_run"]["p_up_3d_stocks"] > 0.5 and br["bear_conf_cap"] == 55
    assert br["recent_universe"]["p_up_3d"] is not None
    assert any((v.get("state_base") or {}).get("state") for v in load("data/analysis.json")["tickers"].values())  # v4.21
    assert all(v["confidence"] <= 55 for v in load("data/analysis.json")["tickers"].values() if v["bias"] == "bear")
    assert "rules_minus_always_bull" in pf["backtest"]["summary"]["uncertainty"]
    assert "uncertainty" in meta["track_record"] and "by_earnings" in meta["track_record"]
    assert meta["track_record"]["window_months"] == rp.TRACK_WINDOW_MONTHS
    assert load("data/data_index.json")["history"]

    # NYSE calendar is generated for last/this/next year, so nobody has to type holidays in each December
    cal = load("data/market_calendar.json")
    y = rp.datetime.now(rp.ET).year
    assert cal["years"] == [y - 1, y, y + 1]
    assert any(d.startswith(f"{y + 1}-") for d in cal["holidays"])
    assert rp.get_expected_asof(cal["holidays"]) == sandbox.asof


def test_events_reach_the_prompts(sandbox):
    payloads = []
    def responder(model, has_schema, payload):
        payloads.append(payload)
        return FakeGemini.default(model, has_schema, payload)

    sandbox.gem.responder = responder
    rp.main()
    macro = next(p for p in payloads if "tickers" not in p)
    assert {h["title"] for h in macro["market_headlines"]} == {"SPY headline", "QQQ headline"}
    assert [e["ticker"] for e in macro["upcoming_earnings"]] == ["NVDA"]
    micro = {s: t for p in payloads if "tickers" in p for s, t in p["tickers"].items()}
    assert micro["NVDA"]["events"]["trading_days_to_earnings"] == 2
    assert micro["SPY"]["events"]["earnings_date"] is None


def test_desk_view_reaches_the_prompts(sandbox):
    payloads = []
    def responder(model, has_schema, payload):
        payloads.append(payload)
        return FakeGemini.default(model, has_schema, payload)

    sandbox.gem.responder = responder
    rp.main()
    macro = next(p for p in payloads if "tickers" not in p)
    br = macro["book_risk"]
    assert set(br) == {"open_book", "concentration", "attribution"}
    assert br["attribution"] and br["attribution"]["n"] > 0  # the copied history has scored calls
    micro = [p for p in payloads if "tickers" in p]
    assert all(set(p["book_risk"]) == {"open_book", "attribution"} for p in micro)
    t = {s: v for p in micro for s, v in p["tickers"].items()}
    assert t["SPY"]["beta_60d"] == 1.0
    assert all(isinstance(v["moves_with"], list) for v in t.values())
    meta = load("data/analysis.json")["meta"]
    assert "today_book" in meta["book_risk"] and meta["prompt_version"] == rp.PROMPT_VERSION
    assert meta["vix"] and meta["vix"]["band"] in ("calm", "normal", "elevated", "stress")


def test_valuation_is_repriced_with_todays_close(sandbox):
    fund = {"fetched_at": "2026-01-01T00:00:00+00:00", "risk_free_pct": 4.0, "tickers": {
        "MSFT": {"quote_type": "EQUITY", "currency": "USD", "fx_to_trading": 1.0, "market_cap": 1000.0,
                 "price_at_fetch": 10.0, "beta": 1.0, "fcf": [100.0] * 4, "sbc": [0.0] * 4, "revenue": [5.0] * 4,
                 "net_income": [100.0], "debt": 0.0, "cash": 0.0, "equity": 500.0, "shares_hist": [100.0] * 4},
        "SPY": {"quote_type": "ETF", "pe": 20.0}}}
    with open("data/fundamentals.json", "w", encoding="utf-8") as f:
        json.dump(fund, f)
    rp.main()
    val = load("data/valuation.json")
    close = load("data/analysis.json")["tickers"]["MSFT"]["close"]
    assert val["asof"] == sandbox.asof and val["tickers"]["MSFT"]["price"] == pytest.approx(close)
    assert val["tickers"]["SPY"]["earnings_yield_pct"] == 5.0


def test_events_can_be_switched_off(sandbox, monkeypatch):
    monkeypatch.setenv("FETCH_EVENTS", "false")
    rp.main()
    assert sandbox.tick.calls == []
    assert load("data/analysis.json")["meta"]["status"] == "ok"


def test_history_gets_fair_scores_and_quant_bias(sandbox):
    rp.main()
    hist = load(f"data/history/history_{sandbox.asof[:7]}.json")
    today = [r for r in hist if r["date"] == sandbox.asof]
    if today and "quant_bias" in today[0]:  # only when this run created today's entries
        assert all(r["quant_bias"] in ("bull", "bear", "neutral") for r in today)
    scored = [r for r in hist if r.get("outcome") in ("hit", "miss") and r.get("excess_pct") is not None]
    resolved = [r for r in hist if r.get("outcome") in ("hit", "miss")]
    if resolved:
        assert scored, "resolved calls should be backfilled with ret/excess vs SPY"


def test_schema_rejected_falls_back_to_free_text(sandbox):
    def responder(model, has_schema, payload):
        if has_schema:
            raise Exception("400 INVALID_ARGUMENT. response_json_schema is not supported for this model")
        return FakeGemini.default(model, has_schema, payload)

    sandbox.gem.responder = responder
    rp.main()
    a = load("data/analysis.json")
    assert a["meta"]["status"] == "ok"
    assert a["meta"]["model"] == "model-a"  # same model retried, not marked unusable
    assert "model-a" not in rp.unusable_models
    assert any(c["schema"] is None for c in sandbox.gem.calls)


def test_overloaded_primary_falls_back_to_next_model(sandbox):
    def responder(model, has_schema, payload):
        if model == "model-a":
            raise Exception("503 UNAVAILABLE. This model is currently experiencing high demand.")
        return FakeGemini.default(model, has_schema, payload)

    sandbox.gem.responder = responder
    rp.main()
    a = load("data/analysis.json")
    assert a["meta"]["status"] == "ok"
    assert a["meta"]["model"] == "model-b"
    # primary was retried (after 30s, then 60s) on every call before moving down the chain
    tries_a = [c for c in sandbox.gem.calls if c["model"] == "model-a"]
    assert len(tries_a) == 3 * 5  # 1 macro + 4 micro calls, 3 attempts each
    assert sandbox.sleeps.count(30) == 5 and sandbox.sleeps.count(60) == 5
    assert all(t["model"] == "model-b" for t in a["tickers"].values())


def test_short_overload_is_retried_on_the_primary_model(sandbox):
    state = {"failed": 0}

    def responder(model, has_schema, payload):
        if model == "model-a" and state["failed"] < 2:  # two 503s in a row, then the spike passes
            state["failed"] += 1
            raise Exception("503 UNAVAILABLE. This model is currently experiencing high demand.")
        return FakeGemini.default(model, has_schema, payload)

    sandbox.gem.responder = responder
    rp.main()
    a = load("data/analysis.json")
    assert a["meta"]["status"] == "ok"
    assert a["meta"]["model"] == "model-a"  # never had to drop to the fallback
    assert not any(c["model"] != "model-a" for c in sandbox.gem.calls)
    assert sandbox.sleeps.count(30) == 1 and sandbox.sleeps.count(60) == 1
    hist = load(f"data/history/history_{sandbox.asof[:7]}.json")
    assert {r.get("model") for r in hist if r["date"] == sandbox.asof} <= {"model-a", None}


def test_malformed_ai_output_marks_partial_not_crash(sandbox):
    def responder(model, has_schema, payload):
        if "tickers" in payload:
            return {"UNRELATED": {}}  # valid JSON, but none of the requested tickers
        return FakeGemini.default(model, has_schema, payload)

    sandbox.gem.responder = responder
    rp.main()
    a = load("data/analysis.json")
    assert a["meta"]["status"] == "partial"
    assert all(t.get("status") == "ไม่มีข้อมูล" for t in a["tickers"].values())


def test_batch_download_failure_uses_per_ticker_retry(sandbox):
    sandbox.yf.fail_batch = True
    rp.main()
    a = load("data/analysis.json")
    assert a["meta"]["status"] == "ok"
    assert list(a["tickers"]) == WATCHLIST
    assert sum(1 for c in sandbox.yf.calls if isinstance(c, str)) >= len(WATCHLIST)


def test_missing_api_key_fails_cleanly(sandbox, monkeypatch):
    monkeypatch.setenv("GEMINI_API_KEY", "")
    with pytest.raises(SystemExit) as e:
        rp.main()
    assert e.value.code == 1
    assert load("data/heartbeat.json")["status"] == "failed"


def test_skips_when_trading_day_already_done(sandbox, monkeypatch):
    monkeypatch.setenv("FORCE_RUN", "false")
    hb = load("data/heartbeat.json")
    hb.update({"last_ok_asof": sandbox.asof, "status": "ok"})
    with open("data/heartbeat.json", "w", encoding="utf-8") as f:
        json.dump(hb, f)
    rp.main()
    assert load("data/heartbeat.json") == hb  # a skip writes nothing, so hourly runs make no commit
    assert sandbox.gem.calls == [] and sandbox.yf.calls == []


def test_run_records_its_attempt_and_a_skipped_day_stays_done(sandbox, monkeypatch):
    rp.main()
    hb = load("data/heartbeat.json")
    assert hb["expected_asof"] == sandbox.asof and hb["attempts"] >= 1 and hb["status"] == "ok"
    # older heartbeats said "skipped" after a skip; that must still count as done (v4.8 re-ran the day)
    hb["status"] = "skipped"
    with open("data/heartbeat.json", "w", encoding="utf-8") as f:
        json.dump(hb, f)
    monkeypatch.setenv("FORCE_RUN", "false")
    n_calls = len(sandbox.gem.calls)
    rp.main()
    assert len(sandbox.gem.calls) == n_calls


def test_bulk_download_retries_symbols_yahoo_left_empty(monkeypatch):
    """v4.60: a throttled batch comes back with empty symbols; those are asked for once more."""
    idx = pd.to_datetime(["2026-12-17", "2026-12-18"])
    calls, sleeps = [], []

    def fake_download(symbols, **kw):
        calls.append(list(symbols))
        if len(calls) == 1:
            symbols = [s for s in symbols if s != "B"]   # B throttled the first time
        if len(calls) > 2:
            raise AssertionError("only one retry")
        cols = pd.MultiIndex.from_product([symbols + ["B"] if len(calls) == 1 else symbols, ["Open", "High", "Low", "Close"]])
        df = pd.DataFrame(np.nan, index=idx, columns=cols)
        for s in symbols:
            df[s] = 1.0
        return df

    monkeypatch.setattr(rp.yf, "download", fake_download)
    monkeypatch.setattr(rp.time, "sleep", sleeps.append)
    got = rp.yf_batch(["A", "B", "C"], log=lambda m: None)
    assert sorted(got) == ["A", "B", "C"] and calls == [["A", "B", "C"], ["B"]] and sleeps == [rp.YF_RETRY_WAIT_SECONDS]

    def broken(symbols, **kw):
        raise ConnectionError("down")
    monkeypatch.setattr(rp.yf, "download", broken)
    assert rp.yf_batch(["A"], log=lambda m: None) == {}


def test_screener_picks_join_the_ai_list_tagged_apart_and_a_missing_one_is_dropped(sandbox, monkeypatch):
    # v4.67: up to SCREEN_ADDS rule picks not on the watchlist are analysed too; one without data is dropped
    monkeypatch.setattr(rp, "SCREEN_ADDS", 3)
    sandbox.yf.missing = {"ZZC"}
    rows = [{"s": s, "name": s, "sector": "Energy", "ex": "NYSE", "mom_12_1": 40.0, "mom_pct": 99, "vol_1y": 25.0}
            for s in ("MSFT", "ZZA", "ZZB", "ZZC")]
    with open("data/screener.json", "w", encoding="utf-8") as f:
        json.dump({"asof": sandbox.asof, "rule": {"picks": ["MSFT", "ZZA", "ZZB", "ZZC"]}, "rows": rows}, f)
    rp.main()
    a = load("data/analysis.json")
    assert a["meta"]["status"] == "ok" and load("data/heartbeat.json")["status"] == "ok"
    assert list(a["tickers"]) == WATCHLIST + ["ZZA", "ZZB"]
    assert a["tickers"]["ZZA"]["from_screener"] is True and a["tickers"]["MSFT"]["from_screener"] is False
    assert [x["s"] for x in a["meta"]["screen_adds"]] == ["ZZA", "ZZB"]
    today = [r for r in load(f"data/history/history_{sandbox.asof[:7]}.json") if r["date"] == sandbox.asof]
    assert {r["ticker"] for r in today if r.get("from_screener")} == {"ZZA", "ZZB"}
    assert len(today) == len(WATCHLIST) + 2


def test_close_not_published_yet_waits_then_ends_waiting_without_using_an_attempt(sandbox, monkeypatch):
    # v4.67.1: Yahoo without the expected bar (2026-12-18 / 12-22 0/13 failures) -> wait, then "waiting", no alert
    hb = load("data/heartbeat.json")
    hb.update({"expected_asof": sandbox.asof, "attempts": 1, "status": "failed"})
    with open("data/heartbeat.json", "w", encoding="utf-8") as f:
        json.dump(hb, f)
    sandbox.yf.idx = sandbox.yf.idx[:-1]  # the last close is not there yet
    before = os.path.getmtime("data/analysis.json")
    rp.main()
    hb = load("data/heartbeat.json")
    assert hb["status"] == "waiting" and hb["attempts"] == 1 and sandbox.asof in hb["note"]
    assert sandbox.sleeps == [rp.READY_WAIT_SECONDS] * (rp.READY_TRIES - 1)
    assert os.path.getmtime("data/analysis.json") == before
    assert alert.decide("success", hb)[0] == "none"


def test_close_published_reads_only_full_bars(monkeypatch):
    idx = pd.to_datetime(["2026-12-18", "2026-12-21"])
    df = pd.DataFrame({"Open": [1.0, 1.0], "High": 1.0, "Low": 1.0, "Close": 1.0, "Volume": [5.0, np.nan]}, index=idx)
    monkeypatch.setattr(rp.yf, "download", lambda *a, **k: df)
    assert rp.close_published("2026-12-18") and not rp.close_published("2026-12-21")
    monkeypatch.setattr(rp.yf, "download", lambda *a, **k: (_ for _ in ()).throw(ConnectionError("down")))
    assert not rp.close_published("2026-12-18")


def test_usual_report_move_needs_enough_reports():
    # v4.69: >= 4 past reports -> their average move; fewer or none -> None (the page widens the ATR range instead)
    from events import usual_report_move
    assert usual_report_move({"n": 8, "avg_abs_move_pct": 4.32}) == 4.32
    assert usual_report_move({"n": 3, "avg_abs_move_pct": 4.32}) is None and usual_report_move(None) is None
    js = open(os.path.join(REPO, "js", "stats.js"), encoding="utf-8").read()
    assert "EARN_MIN_N = 4;" in js  # the page and the pipeline must use the same cut
