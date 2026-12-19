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


def fx_monthly(fx_close):
    """v4.34: USD/THB month-end change (%), from a 5-day rolling median so a single bad Yahoo print
    (THB=X has a few +-6% one-day spikes) cannot set a month's value. Positive = the dollar gained."""
    m = fx_close.rolling(5, min_periods=3).median().resample("ME").last().dropna()
    r = m.pct_change().dropna()
    return {d.strftime("%Y-%m"): round(float(v) * 100, 4) for d, v in r.items()}


def build(adj_close, today=None, fx_close=None, bond_close=None):
    rows = monthly_returns(adj_close)
    today = today or datetime.now(timezone.utc).strftime("%Y-%m")
    rows = [x for x in rows if x[0] < today]  # drop the month still in progress
    fx = fx_monthly(fx_close) if fx_close is not None else {}
    bond = dict(monthly_returns(bond_close)) if bond_close is not None else {}
    return {
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "source": "Yahoo Finance SPY and IEF adjusted closes (dividends reinvested) and THB=X, month-end to month-end",
        "from": rows[0][0], "to": rows[-1][0], "n": len(rows),
        "months": [m for m, _ in rows],
        "monthly_ret_pct": [v for _, v in rows],
        # same months; null where there is no USD/THB rate (Yahoo THB=X starts Dec 2003)
        "usdthb_ret_pct": [fx.get(m) for m, _ in rows],
        # v4.35: IEF (7-10 year Treasuries, interest reinvested), same months; null before Aug 2002
        "ief_ret_pct": [bond.get(m) for m, _ in rows],
    }


def main():
    import yfinance as yf
    df = yf.download("SPY", period="max", interval="1d", auto_adjust=True, progress=False, threads=False)
    c = df["Close"]
    c = c.iloc[:, 0] if hasattr(c, "columns") else c
    fx = yf.download("THB=X", period="max", interval="1d", auto_adjust=True, progress=False, threads=False)["Close"]
    fx = fx.iloc[:, 0] if hasattr(fx, "columns") else fx
    b = yf.download("IEF", period="max", interval="1d", auto_adjust=True, progress=False, threads=False)["Close"]
    b = b.iloc[:, 0] if hasattr(b, "columns") else b
    doc = build(c, fx_close=fx, bond_close=b)
    with open(os.path.join(DATA_DIR, "spy_monthly.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc, f, separators=(",", ":"))
    print(f"spy_monthly.json: {doc['from']}..{doc['to']} ({doc['n']} months)")


if __name__ == "__main__":
    main()
