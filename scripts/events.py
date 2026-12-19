"""Known events per ticker: next earnings date and recent headlines (from Yahoo Finance via yfinance).

Deterministic inputs instead of open-ended AI web search: the pipeline records exactly what the AI was
shown, and an earnings report inside the call's horizon automatically limits confidence.
All fetching is best-effort; a failure only means "no event data" for that ticker.
"""
from datetime import date, datetime, timedelta, timezone

EARNINGS_CONF_CAP = 60  # max confidence when an earnings report falls inside the call's horizon
HEADLINE_MAX_AGE_DAYS = 4
HEADLINES_PER_TICKER = 5


def _to_date(x):
    if isinstance(x, datetime):
        return x.date()
    if isinstance(x, date):
        return x
    try:
        return date.fromisoformat(str(x)[:10])
    except ValueError:
        return None


def parse_earnings_date(cal, asof):
    """Earliest earnings date on/after asof from Ticker.calendar (dict), as ISO string, else None."""
    if not isinstance(cal, dict):
        return None
    raw = cal.get("Earnings Date")
    if raw is None:
        return None
    if not isinstance(raw, (list, tuple)):
        raw = [raw]
    asof_d = date.fromisoformat(asof)
    dates = sorted(d for d in (_to_date(x) for x in raw) if d and d >= asof_d)
    return dates[0].isoformat() if dates else None


def _pub_datetime(c):
    if c.get("pubDate"):
        try:
            return datetime.fromisoformat(str(c["pubDate"]).replace("Z", "+00:00"))
        except ValueError:
            pass
    ts = c.get("providerPublishTime")
    if isinstance(ts, (int, float)):
        return datetime.fromtimestamp(ts, tz=timezone.utc)
    return None


def _tagged(c):
    """Symbols Yahoo tagged on a news item: new format finance.stockTickers, old format relatedTickers."""
    fin = c.get("finance") if isinstance(c.get("finance"), dict) else {}
    tags = [t.get("symbol") for t in (fin.get("stockTickers") or []) if isinstance(t, dict)]
    if not tags and isinstance(c.get("relatedTickers"), list):
        tags = list(c["relatedTickers"])
    return [str(t).upper() for t in tags if t]


def headline_relevance(tags, symbol):
    """2 = mainly about the symbol (tagged with at most one other), 1 = one of several tagged, 0 = not tagged / unknown."""
    if not symbol or symbol.upper() not in tags:
        return 0
    return 2 if len(tags) <= 2 else 1


def parse_headlines(items, asof, max_age_days=HEADLINE_MAX_AGE_DAYS, limit=HEADLINES_PER_TICKER, symbol=None):
    """Recent headlines from Ticker.news / get_news (old flat or new {"content": {...}} format).
    v4.57: with `symbol`, items Yahoo tagged mainly with that symbol come first, then newest; Yahoo's feed for a
    ticker also carries loosely related stories (e.g. NVDA's had Dell and retirement-savings pieces)."""
    oldest = datetime.combine(date.fromisoformat(asof) - timedelta(days=max_age_days), datetime.min.time(), tzinfo=timezone.utc)
    out, seen = [], set()
    for n in items or []:
        if not isinstance(n, dict):
            continue
        c = n.get("content") if isinstance(n.get("content"), dict) else n
        title = " ".join(str(c.get("title") or "").split())
        if not title or title.lower() in seen:
            continue
        pub = _pub_datetime(c)
        if pub is None or pub < oldest:
            continue
        prov = c.get("provider")
        publisher = prov.get("displayName") if isinstance(prov, dict) else c.get("publisher")
        seen.add(title.lower())
        rel = headline_relevance(_tagged(c), symbol)
        h = {"title": title[:160], "publisher": publisher or "", "published": pub.strftime("%Y-%m-%d")}
        if symbol:
            h["relevance"] = rel
        out.append(h)
    out.sort(key=lambda h: (h.get("relevance", 0), h["published"]), reverse=True)
    return out[:limit]


def earnings_in_window(days_to_earnings, horizon_days):
    """True when a report lands between today's close and the target date (after-close today counts)."""
    return days_to_earnings is not None and 0 <= days_to_earnings <= horizon_days


def apply_event_cap(conf, days_to_earnings, horizon_days, cap=EARNINGS_CONF_CAP):
    return min(conf, cap) if earnings_in_window(days_to_earnings, horizon_days) else conf


def fetch_events(symbols, asof, ticker_factory, count_trading_days, log=print, out=None, no_earnings=()):
    """{sym: {"earnings_date", "trading_days_to_earnings", "headlines"}} — never raises.
    out: optional dict filled as it goes, so a caller that gives up on a slow fetch keeps what arrived.
    no_earnings: symbols with no earnings calendar (ETFs, indexes): skip the lookup, keep the headlines."""
    out = {} if out is None else out
    for sym in symbols:
        ev = {"earnings_date": None, "trading_days_to_earnings": None, "headlines": []}
        try:
            t = ticker_factory(sym)
        except Exception as e:
            log(f"  [Events] {sym}: ticker init failed ({str(e)[:60]})")
            out[sym] = ev
            continue
        try:
            if sym not in no_earnings:
                ev["earnings_date"] = parse_earnings_date(t.calendar, asof)
        except Exception:
            pass  # no earnings calendar (Yahoo returns 404)
        if ev["earnings_date"]:
            ev["trading_days_to_earnings"] = count_trading_days(asof, ev["earnings_date"])
        try:
            news = t.get_news(count=20) if hasattr(t, "get_news") else t.news
            ev["headlines"] = parse_headlines(news, asof, symbol=sym)
        except Exception as e:
            log(f"  [Events] {sym}: news failed ({str(e)[:60]})")
        out[sym] = ev
    return out
