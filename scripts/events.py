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


def parse_past_earnings(df, asof, n=8):
    """Last n reported earnings before asof from Ticker.get_earnings_dates, newest first:
    [{"date", "amc", "surprise_pct"}]. amc: True after the close, False before the open, None if the time is unknown."""
    out, cut = [], _to_date(asof)
    if df is None or getattr(df, "empty", True) or cut is None:
        return out
    for ts, row in df.iterrows():
        d = _to_date(ts)
        rep = row.get("Reported EPS")
        if d is None or d >= cut or rep is None or rep != rep:
            continue
        sp = row.get("Surprise(%)")
        hour, minute = getattr(ts, "hour", 0), getattr(ts, "minute", 0)
        amc = None if (hour, minute) == (0, 0) else hour >= 12
        out.append({"date": d.isoformat(), "amc": amc,
                    "surprise_pct": round(float(sp), 1) if sp is not None and sp == sp else None})
    out.sort(key=lambda x: x["date"], reverse=True)
    return out[:n]


def earnings_reactions(close, past, lookback=252):
    """Close-to-close move on each past report's first trading day vs the stock's typical day.
    close: pandas Series of closes indexed by ISO date strings (ascending). Unknown report time -> 2-day move
    around the date. Returns None when no report falls inside the price history."""
    import bisect
    idx = [str(x)[:10] for x in close.index]
    vals = [float(v) for v in close.values]
    moves = []
    for e in past or []:
        i = bisect.bisect_left(idx, e["date"])
        if i >= len(idx):
            continue
        same = idx[i] == e["date"]
        if e.get("amc") is True and same:
            a, b = i, i + 1
        elif e.get("amc") is None and same:
            a, b = i - 1, i + 1
        else:
            a, b = i - 1, i
        if a < 0 or b >= len(idx) or not vals[a]:
            continue
        moves.append({"date": e["date"], "move_pct": round((vals[b] / vals[a] - 1) * 100, 2),
                      "surprise_pct": e.get("surprise_pct")})
    if not moves:
        return None
    tail = vals[-(lookback + 1):]
    daily = sorted(abs(tail[k] / tail[k - 1] - 1) * 100 for k in range(1, len(tail)) if tail[k - 1])
    typical = daily[len(daily) // 2] if daily else None
    absm = [abs(m["move_pct"]) for m in moves]
    return {"n": len(moves), "avg_abs_move_pct": round(sum(absm) / len(absm), 2),
            "max_abs_move_pct": round(max(absm), 2),
            "typical_day_pct": round(typical, 2) if typical is not None else None,
            "up": sum(m["move_pct"] > 0 for m in moves), "moves": moves}


def usual_report_time(past, min_n=4, share=0.75):
    """"before_open" / "after_close" when 75%+ of the last 8 reports came then, else None. The calendar gives a date without a time;
    this guess was right 99.7% / 97.5% of the time on 2021-2026 (scripts/report_time_study.py, report_day_study.py)."""
    known = [p["amc"] for p in (past or [])[:8] if p.get("amc") is not None]
    if len(known) < min_n:
        return None
    late = known.count(True) / len(known)
    return "after_close" if late >= share else "before_open" if 1 - late >= share else None


def report_after_window(days_to_earnings, horizon_days, report_time):
    """True when the report comes after the close of the target date, so the news reaches the price only after the window (v4.80)."""
    return report_time == "after_close" and days_to_earnings is not None and days_to_earnings == horizon_days


def reported_before_open(earnings_date, asof, past):
    """True when a report dated today came out before the open, so today's close already holds the news (v4.76)."""
    return earnings_date == asof and usual_report_time(past) == "before_open"


def usual_report_move(moves, min_n=4):
    """Average |%| move on past reports, or None with fewer than min_n of them (js/stats.js EARN_MIN_N): the
    3-day range then widens the ATR range instead (scripts/range_study.py, part 2)."""
    return moves.get("avg_abs_move_pct") if moves and (moves.get("n") or 0) >= min_n else None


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
        if sym not in no_earnings and hasattr(t, "get_earnings_dates"):
            try:  # past reports, for how hard the stock usually moves on earnings (v4.58)
                ev["past_earnings"] = parse_past_earnings(t.get_earnings_dates(limit=12), asof)
                if reported_before_open(ev["earnings_date"], asof, ev["past_earnings"]):  # v4.76: no longer ahead
                    ev.update(reported_today=asof, earnings_date=None, trading_days_to_earnings=None)
                elif ev["earnings_date"]:
                    ev["report_time"] = usual_report_time(ev["past_earnings"])
            except Exception:
                pass
        out[sym] = ev
    return out
