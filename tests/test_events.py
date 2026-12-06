"""Unit tests for scripts/events.py (no network)."""
from datetime import date, datetime

import pytest

from events import apply_event_cap, earnings_in_window, fetch_events, parse_earnings_date, parse_headlines

ASOF = "2026-12-04"


def test_parse_earnings_date_picks_next_one():
    assert parse_earnings_date({"Earnings Date": [date(2027, 2, 25)]}, ASOF) == "2027-02-25"
    assert parse_earnings_date({"Earnings Date": [date(2026, 11, 1), date(2026, 12, 8)]}, ASOF) == "2026-12-08"
    assert parse_earnings_date({"Earnings Date": datetime(2026, 12, 4, 21, 0)}, ASOF) == "2026-12-04"
    assert parse_earnings_date({"Earnings Date": ["2026-12-10"]}, ASOF) == "2026-12-10"


@pytest.mark.parametrize("cal", [{}, None, {"Earnings Date": []}, {"Earnings Date": [date(2026, 1, 1)]}, "x"])
def test_parse_earnings_date_missing(cal):
    assert parse_earnings_date(cal, ASOF) is None


NEWS_NEW = [
    {"id": "1", "content": {"title": "Chip  stocks rally", "pubDate": "2026-12-04T15:00:00Z", "provider": {"displayName": "Reuters"}}},
    {"id": "2", "content": {"title": "Old story", "pubDate": "2026-11-20T15:00:00Z", "provider": {"displayName": "X"}}},
    {"id": "3", "content": {"title": "chip stocks rally", "pubDate": "2026-12-05T01:00:00Z"}},  # duplicate title
    {"id": "4", "content": {"title": "Weekend preview", "pubDate": "2026-12-06T09:00:00Z", "provider": {"displayName": "Yahoo Finance"}}},
    {"id": "5", "content": {"title": "", "pubDate": "2026-12-05T01:00:00Z"}},
]
NEWS_OLD = [{"title": "Flat format", "publisher": "AP", "providerPublishTime": 1796380000}]  # 2026-12-04


def test_parse_headlines_new_format():
    h = parse_headlines(NEWS_NEW, ASOF)
    assert [x["title"] for x in h] == ["Weekend preview", "Chip stocks rally"]
    assert h[1] == {"title": "Chip stocks rally", "publisher": "Reuters", "published": "2026-12-04"}


def test_parse_headlines_old_format_and_limit():
    assert parse_headlines(NEWS_OLD, ASOF)[0]["publisher"] == "AP"
    many = [{"content": {"title": f"t{i}", "pubDate": "2026-12-04T10:00:00Z"}} for i in range(9)]
    assert len(parse_headlines(many, ASOF, limit=5)) == 5
    assert parse_headlines(None, ASOF) == []


@pytest.mark.parametrize("days,h,inside", [(None, 3, False), (0, 3, True), (3, 3, True), (4, 3, False), (-1, 5, False)])
def test_earnings_window(days, h, inside):
    assert earnings_in_window(days, h) is inside
    assert apply_event_cap(85, days, h) == (60 if inside else 85)
    assert apply_event_cap(50, days, h) == 50


class FakeTicker:
    def __init__(self, sym):
        self.sym = sym

    @property
    def calendar(self):
        if self.sym == "ETF":
            raise RuntimeError("404 No fundamentals data found")
        return {"Earnings Date": [date(2026, 12, 8)]}

    def get_news(self, count=10):
        if self.sym == "BAD":
            raise ConnectionError("timeout")
        return NEWS_NEW


def test_fetch_events_is_best_effort():
    logs = []
    ev = fetch_events(["STK", "ETF", "BAD"], ASOF, FakeTicker, lambda a, b: 2, log=logs.append)
    assert ev["STK"]["earnings_date"] == "2026-12-08" and ev["STK"]["trading_days_to_earnings"] == 2
    assert len(ev["STK"]["headlines"]) == 2
    assert ev["ETF"]["earnings_date"] is None and ev["ETF"]["headlines"]
    assert ev["BAD"]["headlines"] == [] and any("BAD" in m for m in logs)
