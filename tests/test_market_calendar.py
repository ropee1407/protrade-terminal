"""NYSE calendar rules checked against the exchange's published calendars."""
from datetime import date

import pytest

from market_calendar import build_calendar, nyse_half_days, nyse_holidays

PUBLISHED = {
    2022: ["2022-01-17", "2022-02-21", "2022-04-15", "2022-05-30", "2022-06-20", "2022-07-04",
           "2022-09-05", "2022-11-24", "2022-12-26"],  # Jan 1 was a Saturday: not observed
    2024: ["2024-01-01", "2024-01-15", "2024-02-19", "2024-03-29", "2024-05-27", "2024-06-19",
           "2024-07-04", "2024-09-02", "2024-11-28", "2024-12-25"],
    2025: ["2025-01-01", "2025-01-20", "2025-02-17", "2025-04-18", "2025-05-26", "2025-06-19",
           "2025-07-04", "2025-09-01", "2025-11-27", "2025-12-25"],
    2026: ["2026-01-01", "2026-01-19", "2026-02-16", "2026-04-03", "2026-05-25", "2026-06-19",
           "2026-07-03", "2026-09-07", "2026-11-26", "2026-12-25"],
    2027: ["2027-01-01", "2027-01-18", "2027-02-15", "2027-03-26", "2027-05-31", "2027-06-18",
           "2027-07-05", "2027-09-06", "2027-11-25", "2027-12-24"],
}

PUBLISHED_HALF = {
    2024: ["2024-07-03", "2024-11-29", "2024-12-24"],
    2025: ["2025-07-03", "2025-11-28", "2025-12-24"],
    2026: ["2026-11-27", "2026-12-24"],  # Jul 3 is the observed holiday
    2027: ["2027-11-26"],  # Dec 24 is the observed holiday
}


@pytest.mark.parametrize("year", sorted(PUBLISHED))
def test_holidays_match_published(year):
    assert sorted(d.isoformat() for d in nyse_holidays(year)) == PUBLISHED[year]


@pytest.mark.parametrize("year", sorted(PUBLISHED_HALF))
def test_half_days_match_published(year):
    assert sorted(d.isoformat() for d in nyse_half_days(year)) == PUBLISHED_HALF[year]


def test_holidays_are_weekdays_for_many_years():
    for y in range(2022, 2061):
        hs = nyse_holidays(y)
        assert 9 <= len(hs) <= 10
        assert all(d.weekday() < 5 and d.year == y for d in hs)
        assert not set(hs) & set(nyse_half_days(y))


def test_build_calendar_merges_manual_dates():
    cal = build_calendar([2025], extra_holidays=["2025-01-09"], extra_half_days=["2025-12-25"])
    assert "2025-01-09" in cal["holidays"]  # one-off closure listed by hand
    assert "2025-12-25" not in cal["half_days"]  # a holiday can't also be a half day
    assert cal["names"]["2025-04-18"] == "Good Friday"

