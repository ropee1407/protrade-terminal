"""NYSE trading calendar computed from the exchange's standing rules (no network, no extra dependency).

Covers the regular holidays and early closes. One-off closures (e.g. a national day of mourning)
can't be predicted: add those by hand to "holidays" in data/watchlist.json and they are merged in.
"""
from datetime import date, timedelta


def _nth_weekday(year, month, weekday, n):
    """n-th weekday (Mon=0) of a month; n=-1 for the last one."""
    if n > 0:
        d = date(year, month, 1)
        d += timedelta(days=(weekday - d.weekday()) % 7)
        return d + timedelta(weeks=n - 1)
    nxt = date(year + (month == 12), month % 12 + 1, 1)
    d = nxt - timedelta(days=1)
    return d - timedelta(days=(d.weekday() - weekday) % 7)


def _easter(year):
    """Gregorian Easter Sunday (anonymous Gregorian algorithm)."""
    a, b, c = year % 19, year // 100, year % 100
    d, e = b // 4, b % 4
    f = (b + 8) // 25
    g = (b - f + 1) // 3
    h = (19 * a + b - d - g + 15) % 30
    i, k = c // 4, c % 4
    l = (32 + 2 * e + 2 * i - h - k) % 7
    m = (a + 11 * h + 22 * l) // 451
    month = (h + l - 7 * m + 114) // 31
    day = (h + l - 7 * m + 114) % 31 + 1
    return date(year, month, day)


def _observed(d):
    """Saturday holidays move to Friday, Sunday holidays to Monday."""
    if d.weekday() == 5:
        return d - timedelta(days=1)
    if d.weekday() == 6:
        return d + timedelta(days=1)
    return d


def nyse_holidays(year):
    """{date: name} of full-day NYSE closures in a calendar year."""
    h = {}
    ny = date(year, 1, 1)
    if ny.weekday() != 5:  # a Saturday New Year's Day is not observed on Dec 31
        h[_observed(ny)] = "New Year's Day"
    h[_nth_weekday(year, 1, 0, 3)] = "Martin Luther King Jr. Day"
    h[_nth_weekday(year, 2, 0, 3)] = "Washington's Birthday"
    h[_easter(year) - timedelta(days=2)] = "Good Friday"
    h[_nth_weekday(year, 5, 0, -1)] = "Memorial Day"
    if year >= 2022:
        h[_observed(date(year, 6, 19))] = "Juneteenth"
    h[_observed(date(year, 7, 4))] = "Independence Day"
    h[_nth_weekday(year, 9, 0, 1)] = "Labor Day"
    h[_nth_weekday(year, 11, 3, 4)] = "Thanksgiving Day"
    h[_observed(date(year, 12, 25))] = "Christmas Day"
    return {d: n for d, n in h.items() if d.year == year}


def nyse_half_days(year):
    """{date: name} of 1:00 pm ET early closes."""
    closed = nyse_holidays(year)
    out = {}
    jul3 = date(year, 7, 3)
    if jul3.weekday() < 4 and jul3 not in closed:  # Mon-Thu before Independence Day
        out[jul3] = "Day before Independence Day"
    out[_nth_weekday(year, 11, 3, 4) + timedelta(days=1)] = "Day after Thanksgiving"
    dec24 = date(year, 12, 24)
    if dec24.weekday() < 4 and dec24 not in closed:  # Mon-Thu Christmas Eve
        out[dec24] = "Christmas Eve"
    return out


def build_calendar(years, extra_holidays=(), extra_half_days=()):
    """Merged calendar for the given years plus any hand-listed dates (ISO strings)."""
    names = {}
    half = {}
    for y in years:
        names.update({d.isoformat(): n for d, n in nyse_holidays(y).items()})
        half.update({d.isoformat(): n for d, n in nyse_half_days(y).items()})
    for d in extra_holidays:
        names.setdefault(d, "Special closure (watchlist.json)")
    for d in extra_half_days:
        half.setdefault(d, "Early close (watchlist.json)")
    for d in names:
        half.pop(d, None)
    return {
        "years": sorted(years),
        "holidays": sorted(names),
        "half_days": sorted(half),
        "names": dict(sorted({**names, **half}.items())),
    }
