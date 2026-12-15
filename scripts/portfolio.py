"""Paper portfolio: what following a stream of calls would have done to an account, vs holding SPY.

Same sizing for every strategy so they are comparable:
- each call opens at its signal-day close and closes at the target-date close (no stops);
- cost_bps is charged on the traded value at entry and at exit (commission + spread + slippage);
- size = risk_pct of equity per 1 ATR move (volatility sizing), capped at max_position_pct of equity
  per ticker, sector_cap_pct per sector and max_gross_pct for everything open;
- tranches: calls held N days overlap, so each day's calls get 1/N of a full-size position (the
  standard overlapping-portfolio method); otherwise the first day fills the book and the next days'
  calls are never traded;
- when a sector or gross cap binds, that day's calls are scaled down pro rata, not first come first served
  (which used to favour tickers early in the alphabet);
- bull = long, bear = short, neutral = no trade.
- risk(): what a risk desk reads first: volatility, Sharpe, Sortino, beta/correlation/alpha vs the
  benchmark, payoff ratio, profit factor and average net exposure (long minus short).
No network, no AI.
"""
import math

from quant_features import DIRECTION

DEFAULTS = {"start_equity": 100_000.0, "risk_pct": 1.0, "max_position_pct": 15.0,
            "sector_cap_pct": 40.0, "max_gross_pct": 100.0, "cost_bps": 0.0, "tranches": 1}
TRADING_DAYS = 252
MIN_DAYS_FOR_RATIOS = 60  # fewer daily returns than this: ratios are shown but flagged as too short


def _mean(xs):
    return sum(xs) / len(xs) if xs else None


def _std(xs):
    if len(xs) < 2:
        return None
    m = _mean(xs)
    return math.sqrt(sum((x - m) ** 2 for x in xs) / (len(xs) - 1))


def risk(curve, bench_curve, trade_pnls, net_exposures):
    """Risk table from the daily equity curve (full, not thinned). Annualised with 252 days, risk-free 0."""
    eq = [v for _, v in curve]
    rets = [eq[i] / eq[i - 1] - 1 for i in range(1, len(eq)) if eq[i - 1]]
    b = {d: v for d, v in bench_curve}
    pairs = []
    for i in range(1, len(curve)):
        d0, d1 = curve[i - 1][0], curve[i][0]
        if b.get(d0) and b.get(d1) and curve[i - 1][1]:
            pairs.append((curve[i][1] / curve[i - 1][1] - 1, b[d1] / b[d0] - 1))
    sd = _std(rets)
    down = [min(r, 0.0) for r in rets]
    dsd = math.sqrt(sum(x * x for x in down) / len(down)) if down else None
    beta = corr = alpha = None
    if len(pairs) >= 3:
        xs, ys = [p[1] for p in pairs], [p[0] for p in pairs]
        mx, my = _mean(xs), _mean(ys)
        cov = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / (len(xs) - 1)
        vx, vy = _std(xs) ** 2, _std(ys) ** 2
        if vx:
            beta = cov / vx
            alpha = (my - beta * mx) * TRADING_DAYS * 100
        if vx and vy:
            corr = cov / math.sqrt(vx * vy)
    wins = [p for p in trade_pnls if p > 0]
    losses = [p for p in trade_pnls if p < 0]
    n = len(rets)
    total = eq[-1] / eq[0] - 1 if eq and eq[0] else None
    ann = (1 + total) ** (TRADING_DAYS / n) - 1 if total is not None and n and total > -1 else None
    peak, mdd = None, 0.0
    for v in eq:
        peak = v if peak is None or v > peak else peak
        mdd = min(mdd, v / peak - 1)

    def r(x, nd=2):
        return round(x, nd) if x is not None and math.isfinite(x) else None

    return {
        "days": n,
        "too_short": n < MIN_DAYS_FOR_RATIOS,
        "ann_return_pct": r(ann * 100) if ann is not None and n >= MIN_DAYS_FOR_RATIOS else None,
        "ann_vol_pct": r(sd * math.sqrt(TRADING_DAYS) * 100) if sd else None,
        "sharpe": r(_mean(rets) / sd * math.sqrt(TRADING_DAYS)) if sd else None,
        "sortino": r(_mean(rets) / dsd * math.sqrt(TRADING_DAYS)) if dsd else None,
        "calmar": r(ann / -mdd) if ann is not None and mdd < 0 and n >= MIN_DAYS_FOR_RATIOS else None,
        "beta": r(beta),
        "correlation": r(corr),
        "alpha_ann_pct": r(alpha),
        "avg_net_exposure_pct": r(_mean(net_exposures) * 100, 1) if net_exposures else None,
        "payoff_ratio": r(_mean(wins) / -_mean(losses)) if wins and losses else None,
        "profit_factor": r(sum(wins) / -sum(losses)) if wins and losses else None,
    }


def simulate(trades, closes, sectors=None, key="bias", benchmark="SPY", params=None):
    """trades: dicts with ticker, date, target_date, entry_close, atr14 and the direction under `key`.
    closes: {date: {ticker: close}}. Returns curve [[date, equity]], benchmark curve and stats."""
    p = {**DEFAULTS, **(params or {})}
    sectors = sectors or {}
    todo = sorted((t for t in trades if DIRECTION.get(t.get(key)) and t.get("entry_close")), key=lambda t: (t["date"], t["ticker"]))
    if not todo:
        return None
    days = sorted(d for d in closes if d >= todo[0]["date"])
    by_day = {}
    for t in todo:
        by_day.setdefault(t["date"], []).append(t)

    start = p["start_equity"]
    realized = 0.0
    open_pos, last_px = [], {}
    curve, bench = [], []
    wins = closed = 0
    b0 = None
    exposure_sum = 0.0
    cost = p["cost_bps"] / 10_000.0
    costs_paid = 0.0
    trade_pnls, net_exposures = [], []

    for d in days:
        px_today = closes.get(d) or {}
        last_px.update({k: float(v) for k, v in px_today.items() if v is not None})

        still = []
        for pos in open_pos:
            c = px_today.get(pos["ticker"])
            if pos["target_date"] <= d and c is not None:
                exit_cost = pos["qty"] * float(c) * cost
                pnl = pos["sign"] * pos["qty"] * (float(c) - pos["entry"]) - exit_cost
                realized += pnl
                costs_paid += exit_cost
                closed += 1
                net_trade = pnl - pos["entry_cost"]
                wins += int(net_trade > 0)
                trade_pnls.append(net_trade)
            else:
                still.append(pos)
        open_pos = still

        def mtm():
            return sum(pos["sign"] * pos["qty"] * (last_px.get(pos["ticker"], pos["entry"]) - pos["entry"]) for pos in open_pos)

        equity = start + realized + mtm()

        held = lambda pred: sum(x["qty"] * x["entry"] for x in open_pos if pred(x))
        batch = []
        for t in by_day.get(d, []):
            entry = float(t["entry_close"])
            atr = t.get("atr14") or entry * 0.02
            cap_tk = equity * p["max_position_pct"] / 100.0
            want = min(equity * p["risk_pct"] / 100.0 / (atr / entry), cap_tk) / max(1, p["tranches"])
            want = min(want, cap_tk - held(lambda x, tk=t["ticker"]: x["ticker"] == tk))
            if want > 0:
                batch.append([t, want])

        def squeeze(items, room):
            total = sum(b[1] for b in items)
            # total > 0: when an earlier cap already cut these to zero there is nothing to scale (v4.16; dividing by
            # that zero stopped every paper portfolio updating when held positions sat above both caps)
            if total > room and total > 0:
                k = max(room, 0.0) / total
                for b in items:
                    b[1] *= k

        by_sec = {}
        for b in batch:
            by_sec.setdefault(sectors.get(b[0]["ticker"], b[0]["ticker"]), []).append(b)
        for sec, items in by_sec.items():
            squeeze(items, equity * p["sector_cap_pct"] / 100.0
                    - held(lambda x, s_=sec: sectors.get(x["ticker"], x["ticker"]) == s_))
        squeeze(batch, equity * p["max_gross_pct"] / 100.0 - held(lambda x: True))

        for t, value in batch:
            if value <= equity * 0.001:
                continue
            entry = float(t["entry_close"])
            realized -= value * cost
            costs_paid += value * cost
            open_pos.append({"ticker": t["ticker"], "sign": DIRECTION[t[key]], "qty": value / entry,
                             "entry": entry, "target_date": t["target_date"], "entry_cost": value * cost})

        equity = start + realized + mtm()
        exposure_sum += sum(x["qty"] * last_px.get(x["ticker"], x["entry"]) for x in open_pos) / equity if equity else 0
        if equity:
            net_exposures.append(sum(x["sign"] * x["qty"] * last_px.get(x["ticker"], x["entry"]) for x in open_pos) / equity)
        curve.append([d, round(equity, 2)])
        bpx = px_today.get(benchmark)
        if bpx is not None:
            b0 = b0 or float(bpx)
            bench.append([d, round(start * float(bpx) / b0, 2)])

    def max_dd(c):
        peak, dd = None, 0.0
        for _, v in c:
            peak = v if peak is None or v > peak else peak
            dd = min(dd, v / peak - 1)
        return round(dd * 100, 2)

    final = curve[-1][1]
    return {
        "from": curve[0][0], "to": curve[-1][0],
        "total_return_pct": round((final / start - 1) * 100, 2),
        "benchmark_return_pct": round((bench[-1][1] / start - 1) * 100, 2) if bench else None,
        "max_drawdown_pct": max_dd(curve),
        "trades_closed": closed,
        "win_rate": round(wins / closed, 3) if closed else None,
        "open_positions": len(open_pos),
        "avg_gross_exposure_pct": round(exposure_sum / len(curve) * 100, 1) if curve else None,
        "cost_bps": p["cost_bps"],
        "costs_paid_pct": round(costs_paid / start * 100, 2),
        "risk": risk(curve, bench, trade_pnls, net_exposures),
        "curve": curve,
        "benchmark_curve": bench,
    }


def thin(curve, max_points=260):
    """Keep charts light: every k-th point plus the last one."""
    if not curve or len(curve) <= max_points:
        return curve
    k = -(-len(curve) // max_points)
    out = curve[::k]
    return out if out[-1] == curve[-1] else out + [curve[-1]]
