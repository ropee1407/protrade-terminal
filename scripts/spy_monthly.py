"""SPY monthly total returns (dividends reinvested, from adjusted closes) for the dashboard's savings simulator.

Writes data/spy_monthly.json. Run by hand or from the monthly research workflow:
    python scripts/spy_monthly.py
The simulator resamples these months in 12-month blocks; it is history, not a forecast.
"""
import json
import os
from datetime import datetime, timezone

DATA_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data")


def monthly_returns(adj_close):
    """adj_close: pandas Series of daily adjusted closes. Returns [(YYYY-MM, pct)] for complete months."""
    me = adj_close.resample("ME").last().dropna()
    r = me.pct_change().dropna()
    return [(d.strftime("%Y-%m"), round(float(v) * 100, 4)) for d, v in r.items()]


def build(adj_close, today=None):
    rows = monthly_returns(adj_close)
    today = today or datetime.now(timezone.utc).strftime("%Y-%m")
    rows = [x for x in rows if x[0] < today]  # drop the month still in progress
    return {
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "source": "Yahoo Finance SPY adjusted close (dividends reinvested), month-end to month-end",
        "from": rows[0][0], "to": rows[-1][0], "n": len(rows),
        "monthly_ret_pct": [v for _, v in rows],
    }


def main():
    import yfinance as yf
    df = yf.download("SPY", period="max", interval="1d", auto_adjust=True, progress=False, threads=False)
    c = df["Close"]
    c = c.iloc[:, 0] if hasattr(c, "columns") else c
    doc = build(c)
    with open(os.path.join(DATA_DIR, "spy_monthly.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc, f, separators=(",", ":"))
    print(f"spy_monthly.json: {doc['from']}..{doc['to']} ({doc['n']} months)")


if __name__ == "__main__":
    main()
