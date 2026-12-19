"""v4.33: scripts/spy_monthly.py month-end returns for the savings simulator. No network."""
import pandas as pd

from spy_monthly import build, monthly_returns


def test_monthly_returns_and_build():
    idx = pd.bdate_range("2024-01-01", "2024-04-15")
    px = pd.Series(100.0, index=idx)
    px[idx >= "2024-02-01"] = 110.0   # +10% in February
    px[idx >= "2024-03-01"] = 99.0    # -10% in March
    rows = monthly_returns(px)
    assert rows[0] == ("2024-02", 10.0) and rows[1] == ("2024-03", -10.0)
    doc = build(px, today="2024-04")
    assert doc["to"] == "2024-03" and doc["n"] == 2  # April is still in progress
    assert doc["monthly_ret_pct"] == [10.0, -10.0] and doc["usdthb_ret_pct"] == [None, None]
    assert build(px, today="2024-04", bond_close=px)["ief_ret_pct"] == [10.0, -10.0]


def test_fx_monthly_ignores_one_day_spike():
    from spy_monthly import fx_monthly
    idx = pd.bdate_range("2024-01-01", "2024-03-31")
    fx = pd.Series(35.0, index=idx)
    fx[idx >= "2024-03-01"] = 35.7          # +2% in March
    fx[pd.Timestamp("2024-02-29")] = 40.0    # one bad print on February's last day
    r = fx_monthly(fx)
    assert r["2024-02"] == 0.0 and r["2024-03"] == 2.0
