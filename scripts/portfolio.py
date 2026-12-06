"""Paper portfolio: what following a stream of calls would have done to an account, vs holding SPY.

Same sizing for every strategy so they are comparable:
- each call opens at its signal-day close and closes at the target-date close (no stops, no costs);
- size = risk_pct of equity per 1 ATR move (volatility sizing), capped at max_position_pct of equity
  per ticker, sector_cap_pct per sector and max_gross_pct for everything open;
- bull = long, bear = short, neutral = no trade.
No network, no AI.
"""
from quant_features import DIRECTION

DEFAULTS = {"start_equity": 100_000.0, "risk_pct": 1.0, "max_position_pct": 15.0,
            "sector_cap_pct": 40.0, "max_gross_pct": 100.0}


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

    for d in days:
        px_today = closes.get(d) or {}
        last_px.update({k: float(v) for k, v in px_today.items() if v is not None})

        still = []
        for pos in open_pos:
            c = px_today.get(pos["ticker"])
            if pos["target_date"] <= d and c is not None:
                pnl = pos["sign"] * pos["qty"] * (float(c) - pos["entry"])
                realized += pnl
                closed += 1
                wins += int(pnl > 0)
            else:
                still.append(pos)
        open_pos = still

        def mtm():
            return sum(pos["sign"] * pos["qty"] * (last_px.get(pos["ticker"], pos["entry"]) - pos["entry"]) for pos in open_pos)

        equity = start + realized + mtm()

        for t in by_day.get(d, []):
            entry = float(t["entry_close"])
            atr = t.get("atr14") or entry * 0.02
            value = equity * p["risk_pct"] / 100.0 / (atr / entry)
            used_tk = sum(x["qty"] * x["entry"] for x in open_pos if x["ticker"] == t["ticker"])
            sec = sectors.get(t["ticker"], t["ticker"])
            used_sec = sum(x["qty"] * x["entry"] for x in open_pos if sectors.get(x["ticker"], x["ticker"]) == sec)
            used_all = sum(x["qty"] * x["entry"] for x in open_pos)
            value = min(value,
                        equity * p["max_position_pct"] / 100.0 - used_tk,
                        equity * p["sector_cap_pct"] / 100.0 - used_sec,
                        equity * p["max_gross_pct"] / 100.0 - used_all)
            if value <= equity * 0.001:
                continue
            open_pos.append({"ticker": t["ticker"], "sign": DIRECTION[t[key]], "qty": value / entry,
                             "entry": entry, "target_date": t["target_date"]})

        equity = start + realized + mtm()
        exposure_sum += sum(x["qty"] * last_px.get(x["ticker"], x["entry"]) for x in open_pos) / equity if equity else 0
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
