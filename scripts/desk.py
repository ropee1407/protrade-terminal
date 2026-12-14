"""Desk math for the pipeline (v4.11): the same numbers as desk.js on the dashboard, for the AI's prompts.

- book(): calls as one book sized like the paper portfolio; gross, net, beta-adjusted net, 1-day 95% VaR and
  how many independent bets the positions are after correlation;
- concentration() / moves_with(): which names are really the same trade;
- attribution(): how much of the AI's return per call came from the market's move in the called direction
  and how much from stock selection (return over SPY).
prices: {date: {ticker: [open, close, ...]}} as in data/prices. No network, no AI.
tests/test_desk.py checks the results against desk.js, so keep the two in step.
"""
import math

Z95 = 1.645
SIDE = {"bull": 1, "bear": -1}


def _isnum(x):
    return isinstance(x, (int, float)) and not isinstance(x, bool) and math.isfinite(x)


def _mean(xs):
    return sum(xs) / len(xs)


def _sd(xs):
    if len(xs) < 2:
        return None
    m = _mean(xs)
    return math.sqrt(sum((x - m) ** 2 for x in xs) / (len(xs) - 1))


def daily_returns(prices, tickers, window=60):
    """{ticker: {date: daily return}} over the last `window` trading days."""
    days = sorted(prices or {})[-(window + 1):]
    out = {}
    for t in tickers:
        m = {}
        for i in range(1, len(days)):
            a = (prices.get(days[i - 1]) or {}).get(t)
            b = (prices.get(days[i]) or {}).get(t)
            if a and b and len(a) > 1 and len(b) > 1 and _isnum(a[1]) and _isnum(b[1]) and a[1] > 0:
                m[days[i]] = b[1] / a[1] - 1
        out[t] = m
    return out


def pair_stats(a, b, min_n=20):
    """Covariance / correlation over the dates both series have; None below min_n common days."""
    ks = [k for k in (a or {}) if b and k in b]
    if len(ks) < min_n:
        return None
    xs, ys = [a[k] for k in ks], [b[k] for k in ks]
    mx, my = _mean(xs), _mean(ys)
    cov = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
    vx = sum((x - mx) ** 2 for x in xs)
    vy = sum((y - my) ** 2 for y in ys)
    n1 = len(ks) - 1
    return {"n": len(ks), "cov": cov / n1, "var_a": vx / n1, "var_b": vy / n1,
            "corr": cov / math.sqrt(vx * vy) if vx > 0 and vy > 0 else None}


def concentration(rets, tickers, min_n=20):
    """N / (1 + (N - 1) * average pairwise correlation): how many independent names the list really is."""
    pairs = []
    for i, a in enumerate(tickers):
        for b in tickers[i + 1:]:
            s = pair_stats(rets.get(a), rets.get(b), min_n)
            if s and _isnum(s["corr"]):
                pairs.append((a, b, s["corr"]))
    if not pairs:
        return None
    n = len({x for p in pairs for x in p[:2]})
    avg = _mean([p[2] for p in pairs])
    top = sorted(pairs, key=lambda p: -p[2])[:3]
    return {"n": n, "avg_corr": round(avg, 3), "effective_names": round(n / (1 + (n - 1) * max(avg, 0.0)), 2),
            "most_correlated": [[a, b, round(c, 2)] for a, b, c in top]}


def moves_with(rets, ticker, others, threshold=0.8, limit=3, min_n=20):
    """Other names whose daily moves track this one (correlation >= threshold), highest first."""
    out = []
    for o in others:
        if o == ticker:
            continue
        s = pair_stats(rets.get(ticker), rets.get(o), min_n)
        if s and _isnum(s["corr"]) and s["corr"] >= threshold:
            out.append([o, round(s["corr"], 2)])
    return sorted(out, key=lambda x: -x[1])[:limit]


def beta(rets, ticker, benchmark="SPY", min_n=20):
    if ticker == benchmark:
        return 1.0
    s = pair_stats(rets.get(ticker), rets.get(benchmark), min_n)
    return s["cov"] / s["var_b"] if s and s["var_b"] > 0 else None


def book(calls, rets, risk_pct=1.0, max_pos_pct=15.0, sector_cap_pct=40.0, max_gross_pct=100.0,
         tranches=1, benchmark="SPY", min_n=20):
    """calls: dicts with ticker, bias, close, atr14 and optional sector. Sized like scripts/portfolio.py:
    risk_pct of equity per 1 ATR capped per ticker (divided by `tranches`), then sector and gross caps pro rata.
    Weights are fractions of equity, + long / - short. None when there is no bull/bear call."""
    pos = []
    for c in calls or []:
        side = SIDE.get(c.get("bias"))
        close = c.get("close")
        if not side or not _isnum(close) or close <= 0:
            continue
        atr = c.get("atr14") if _isnum(c.get("atr14")) and c.get("atr14") > 0 else close * 0.02
        size = min(risk_pct / 100.0 / (atr / close), max_pos_pct / 100.0) / max(1, tranches)
        pos.append({"ticker": c["ticker"], "sector": c.get("sector") or c["ticker"], "side": side, "size": size})
    if not pos:
        return None

    def squeeze(items, room):
        tot = sum(p["size"] for p in items)
        if tot > room:
            for p in items:
                p["size"] *= max(room, 0.0) / tot

    by_sec = {}
    for p in pos:
        by_sec.setdefault(p["sector"], []).append(p)
    for items in by_sec.values():
        squeeze(items, sector_cap_pct / 100.0)
    squeeze(pos, max_gross_pct / 100.0)

    for p in pos:
        vals = list((rets.get(p["ticker"]) or {}).values())
        p["w"] = p["side"] * p["size"]
        p["vol"] = _sd(vals) if len(vals) >= min_n else None
        p["beta"] = beta(rets, p["ticker"], benchmark, min_n)
    risky = [p for p in pos if _isnum(p["vol"])]
    v = 0.0
    for i, a in enumerate(risky):
        for j, b in enumerate(risky):
            if i == j:
                v += (a["w"] * a["vol"]) ** 2
                continue
            s = pair_stats(rets.get(a["ticker"]), rets.get(b["ticker"]), min_n)
            if s and _isnum(s["corr"]):
                v += a["w"] * b["w"] * s["corr"] * a["vol"] * b["vol"]
    vol = math.sqrt(max(v, 0.0))
    standalone = sum(abs(p["w"]) * p["vol"] for p in risky)
    bets = (standalone / vol) ** 2 if vol > 0 else None
    with_beta = [p for p in pos if _isnum(p["beta"])]
    # Calls on the same ticker from different days are one holding: report it once, net of its pieces.
    held = {}
    for p in pos:
        h = held.setdefault(p["ticker"], {"w": 0.0, "beta": p["beta"]})
        h["w"] += p["w"]
    names_with_risk = len({p["ticker"] for p in risky})

    def pct(x, nd=1):
        return round(x * 100, nd) if _isnum(x) else None

    return {
        "n_long": sum(1 for h in held.values() if h["w"] > 0),
        "n_short": sum(1 for h in held.values() if h["w"] < 0),
        "gross_pct": pct(sum(p["size"] for p in pos)),
        "net_pct": pct(sum(p["w"] for p in pos)),
        "beta_net_pct": pct(sum(p["w"] * p["beta"] for p in with_beta)) if with_beta else None,
        "var95_1d_pct": pct(Z95 * vol, 2) if risky else None,
        "n_with_risk": names_with_risk,
        "effective_bets": round(min(bets, names_with_risk), 2) if _isnum(bets) else None,
        "hedged": bool(_isnum(bets) and bets > names_with_risk + 1e-9),
        "positions": [{"ticker": t, "side": "long" if h["w"] > 0 else "short", "weight_pct": pct(h["w"], 2),
                       "beta": round(h["beta"], 2) if _isnum(h["beta"]) else None}
                      for t, h in sorted(held.items(), key=lambda kv: kv[1]["w"]) if abs(h["w"]) > 1e-12],
    }


def open_calls(records, asof):
    """Calls made before `asof` whose horizon runs past it: the positions still on the paper book."""
    return [r for r in records if SIDE.get(r.get("bias")) and r.get("date", "") < asof < r.get("target_date", "")
            and _isnum(r.get("entry_close"))]


def attribution(records):
    """AI return per resolved bull/bear call = market move in the called direction + selection (excess vs SPY)."""
    rows = [r for r in records if SIDE.get(r.get("bias")) and r.get("outcome") in ("hit", "miss")
            and _isnum(r.get("ret_pct")) and _isnum(r.get("excess_pct"))]
    if not rows:
        return None
    s = [SIDE[r["bias"]] for r in rows]
    total = _mean([k * r["ret_pct"] for k, r in zip(s, rows)])
    sel = _mean([k * r["excess_pct"] for k, r in zip(s, rows)])
    mkt = total - sel
    denom = abs(mkt) + abs(sel)
    return {"n": len(rows), "return_per_call_pct": round(total, 3), "market_direction_pct": round(mkt, 3),
            "stock_selection_pct": round(sel, 3),
            "market_share": round(abs(mkt) / denom, 2) if denom else None}
