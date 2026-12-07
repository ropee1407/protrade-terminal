"""Long-history research (v4.8): do well-known market patterns survive a test on data they were not chosen on?

Data (free):
  - S&P 500 index (^GSPC) daily closes from 1928 (yfinance). Price index, dividends not included.
  - Ken French data library: daily Fama-French factors (Mkt-RF, SMB, HML) and momentum (MOM) from 1926.
  - SPDR sector ETFs (9 original sectors) from 1998-12.

Method (fixed before looking at the results, so it cannot be tuned to the holdout):
  - The list of patterns below is pre-registered: ~18 tests, each with a fixed rule and holding period.
    They come from published research, which itself used data up to roughly the 1990s-2000s; that is a
    look-ahead we cannot remove, so a pattern must also hold in the last 10 years to count.
  - Everything up to SPLIT is the discovery sample. Everything after SPLIT is the holdout, used once per run.
  - "On/off" patterns compare the average forward return on days the signal is on vs days it is off.
    "Premium" tests check whether an average long-short return is above zero.
  - Forward returns overlap (a new signal every day, held h days), so the effective sample is n / h.
    Volatility clustering still makes the intervals somewhat too narrow: treat them as approximate.
  - Many tests are run, so a discovery-sample result only counts if |z| beats a Bonferroni threshold.
  - Verdicts: survived (discovery significant, holdout same sign and significant), weakened (holdout same sign,
    not significant), failed (holdout opposite sign), none (never significant in the discovery sample).

Writes data/research.json. Runs monthly (.github/workflows/protrade_research.yml); no AI, no Gemini quota.
"""
import io
import json
import math
import os
import sys
import urllib.request
import zipfile
from datetime import datetime, timezone
from statistics import NormalDist

import pandas as pd

SPLIT = "2005-12-31"
OUT_PATH = "data/research.json"
FRENCH_URLS = {
    "ff3": "https://mba.tuck.dartmouth.edu/pages/faculty/ken.french/ftp/F-F_Research_Data_Factors_daily_CSV.zip",
    "mom": "https://mba.tuck.dartmouth.edu/pages/faculty/ken.french/ftp/F-F_Momentum_Factor_daily_CSV.zip",
}
SECTOR_ETFS = ["XLB", "XLE", "XLF", "XLI", "XLK", "XLP", "XLU", "XLV", "XLY"]
MIN_SIDE = 30  # fewer observations than this on either side: no result

# id, Thai name, Thai description, horizons (trading days)
MARKET_PATTERNS = [
    ("trend200", "เทรนด์ 200 วัน", "S&P 500 ปิดเหนือเส้นเฉลี่ย 200 วัน เทียบกับวันที่อยู่ใต้เส้น", [3, 21]),
    ("reversal5", "กลับตัวระยะสั้น", "ดัชนีลดลงใน 5 วันที่ผ่านมา เทียบกับวันที่ขึ้น", [3]),
    ("rsi2_oversold", "RSI(2) ต่ำกว่า 10", "ขายมากเกินไประยะสั้นมาก (RSI 2 วัน < 10)", [3]),
    ("big_down_day", "วันร่วงแรง", "ดัชนีร่วงมากกว่า 2% ในวันเดียว", [3]),
    ("tsmom12", "โมเมนตัม 12 เดือน", "ผลตอบแทน 12 เดือน (ไม่นับเดือนล่าสุด) เป็นบวก", [21]),
    ("low_vol", "ช่วงผันผวนต่ำ", "ความผันผวน 20 วันต่ำกว่าค่ากลาง 1 ปี", [3, 21]),
    ("near_high", "ใกล้จุดสูงสุด 52 สัปดาห์", "ดัชนีอยู่ภายใน 2% จากจุดสูงสุด 1 ปี", [21]),
    ("turn_of_month", "ต้น/ปลายเดือน", "วันทำการสุดท้ายของเดือนถึงวันทำการที่ 3 ของเดือนใหม่", [1]),
    ("nov_apr", "พ.ย.–เม.ย. (Sell in May)", "ช่วงพฤศจิกายนถึงเมษายน เทียบกับพฤษภาคมถึงตุลาคม", [21]),
    ("pre_election", "ปีก่อนเลือกตั้งประธานาธิบดี", "ปีที่ 3 ของวาระ (เช่น 2023, 2027)", [21]),
]
FACTOR_PREMIUMS = [
    ("prem_mkt", "Mkt-RF", "ส่วนเกินตลาด (หุ้นทั้งตลาด − ดอกเบี้ยไร้ความเสี่ยง)", "ทายขึ้นตลอดได้กำไรในระยะยาวจริงไหม"),
    ("prem_smb", "SMB", "หุ้นเล็ก − หุ้นใหญ่", "หุ้นเล็กชนะหุ้นใหญ่ไหม"),
    ("prem_hml", "HML", "หุ้นถูก (value) − หุ้นแพง (growth)", "หุ้น value ชนะ growth ไหม"),
    ("prem_mom", "MOM", "หุ้นที่ขึ้นมาแรง − หุ้นที่ลงมาแรง (12 เดือน)", "หุ้นที่ขึ้นมาแรงขึ้นต่อไหม"),
]


# ---------------------------------------------------------------- data

def parse_french_csv(text):
    """Ken French daily CSV -> DataFrame of decimal returns indexed by ISO date. Stops at the first non-daily block."""
    header, rows = None, []
    for line in text.splitlines():
        parts = [p.strip() for p in line.split(",")]
        if header is None:
            if len(parts) > 1 and parts[0] == "" and any(parts[1:]):
                header = [p for p in parts[1:]]
            continue
        if len(parts[0]) == 8 and parts[0].isdigit():
            d = parts[0]
            vals = []
            for p in parts[1:len(header) + 1]:
                try:
                    v = float(p)
                except ValueError:
                    v = float("nan")
                vals.append(float("nan") if v <= -99.99 else v / 100)
            rows.append([f"{d[:4]}-{d[4:6]}-{d[6:]}"] + vals)
        elif rows:
            break
    if not header or not rows:
        return pd.DataFrame()
    return pd.DataFrame(rows, columns=["date"] + header).set_index("date")


def fetch_french(url):
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (research script)"})
    with urllib.request.urlopen(req, timeout=90) as r:
        z = zipfile.ZipFile(io.BytesIO(r.read()))
    return parse_french_csv(z.read(z.namelist()[0]).decode("latin-1"))


def fetch_closes(symbols):
    import yfinance as yf
    out = {}
    for s in symbols:
        df = yf.download(s, period="max", auto_adjust=True, progress=False, threads=False)
        if df is None or df.empty:
            continue
        c = df["Close"]
        if isinstance(c, pd.DataFrame):
            c = c.iloc[:, 0]
        c = c.dropna().astype(float)
        c.index = [d.strftime("%Y-%m-%d") for d in pd.to_datetime(c.index)]
        out[s] = c
    return out


# ---------------------------------------------------------------- signals

def _flag(cond, valid):
    """bool Series -> 1.0 / 0.0, NaN where the inputs were not available yet."""
    return cond.astype(float).where(valid)


def wilder_rsi(close, period):
    d = close.diff()
    up = d.clip(lower=0).ewm(alpha=1 / period, min_periods=period, adjust=False).mean()
    dn = (-d.clip(upper=0)).ewm(alpha=1 / period, min_periods=period, adjust=False).mean()
    return 100 - 100 / (1 + up / dn.replace(0, float("nan")))


def market_signals(close):
    """{pattern_id: Series of 1/0/NaN} known at the close of each day (no look-ahead)."""
    r1 = close.pct_change()
    sma200 = close.rolling(200).mean()
    ret5 = close / close.shift(5) - 1
    tsm = close.shift(21) / close.shift(252) - 1
    vol20 = r1.rolling(20).std()
    vol_med = vol20.rolling(252).median()
    hi252 = close.rolling(252).max()
    rsi2 = wilder_rsi(close, 2)
    idx = pd.to_datetime(pd.Index(close.index))
    month = pd.Series(idx.month, index=close.index)
    year = pd.Series(idx.year, index=close.index)
    ym = pd.Series(idx.to_period("M").astype(str), index=close.index)
    pos_start = ym.groupby(ym).cumcount()
    pos_end = ym.groupby(ym).cumcount(ascending=False)
    tom_day = ((pos_end == 0) | (pos_start <= 2)).astype(float)
    tom_next = tom_day.shift(-1)  # the 1-day return from t to t+1 lands in the window
    # the next day of the last row is not in the data yet: predict it from the business-day calendar
    if len(close):
        last = idx[-1]
        nxt = last + pd.offsets.BDay(1)
        nxt_is_last = (nxt + pd.offsets.BDay(1)).month != nxt.month
        tom_next.iloc[-1] = float(nxt.month != last.month or pos_start.iloc[-1] + 1 <= 2 or nxt_is_last)
    return {
        "trend200": _flag(close > sma200, sma200.notna()),
        "reversal5": _flag(ret5 < 0, ret5.notna()),
        "rsi2_oversold": _flag(rsi2 < 10, rsi2.notna()),
        "big_down_day": _flag(r1 < -0.02, r1.notna()),
        "tsmom12": _flag(tsm > 0, tsm.notna()),
        "low_vol": _flag(vol20 < vol_med, vol_med.notna()),
        "near_high": _flag(close >= 0.98 * hi252, hi252.notna()),
        "turn_of_month": tom_next,
        "nov_apr": month.isin([11, 12, 1, 2, 3, 4]).astype(float),
        "pre_election": (year % 4 == 3).astype(float),
    }


def forward_return(close, h):
    """% return from today's close to the close h trading days later."""
    return (close.shift(-h) / close - 1) * 100


def forward_sum(daily, h):
    """% compounded return of a daily return series over the next h days (factor returns)."""
    growth = (1 + daily.fillna(0)).rolling(h).apply(lambda x: x.prod(), raw=True)
    return (growth.shift(-h) - 1) * 100


# ---------------------------------------------------------------- statistics

def _r(x, d=4):
    return None if x is None or not math.isfinite(x) else round(float(x), d)


def onoff_stats(sig, fwd, h):
    df = pd.DataFrame({"s": sig, "f": fwd}).dropna()
    on, off = df.f[df.s == 1], df.f[df.s == 0]
    if len(on) < MIN_SIDE or len(off) < MIN_SIDE:
        return None
    ne_on, ne_off = max(len(on) / h, 2.0), max(len(off) / h, 2.0)
    diff = on.mean() - off.mean()
    se = math.sqrt(on.var(ddof=1) / ne_on + off.var(ddof=1) / ne_off)
    return {"n_on": int(len(on)), "n_off": int(len(off)), "on_share": _r(len(on) / len(df), 3),
            "on_mean": _r(on.mean()), "off_mean": _r(off.mean()), "diff": _r(diff),
            "ci95": [_r(diff - 1.96 * se), _r(diff + 1.96 * se)], "z": _r(diff / se if se else 0.0, 2)}


def premium_stats(values, h):
    v = values.dropna()
    if len(v) < MIN_SIDE:
        return None
    ne = max(len(v) / h, 2.0)
    m, se = v.mean(), v.std(ddof=1) / math.sqrt(ne)
    return {"n": int(len(v)), "diff": _r(m), "ci95": [_r(m - 1.96 * se), _r(m + 1.96 * se)],
            "z": _r(m / se if se else 0.0, 2)}


def _periods(index, split, last10_from):
    idx = pd.Index(index)
    return {"discovery": idx <= split, "holdout": idx > split, "last10y": idx >= last10_from}


def _decades(stat_fn, frame_index):
    out = {}
    years = pd.to_datetime(pd.Index(frame_index)).year
    for dec in sorted(set((years // 10) * 10)):
        st = stat_fn((years // 10) * 10 == dec)
        if st:
            out[f"{dec}s"] = st["diff"]
    return out


def verdict(disc, hold, z_crit):
    if not disc or disc.get("z") is None or abs(disc["z"]) < z_crit:
        return "none"
    if not hold or hold.get("diff") is None:
        return "untested"
    same = (hold["diff"] > 0) == (disc["diff"] > 0)
    if not same:
        return "failed"
    return "survived" if abs(hold["z"] or 0) >= 1.96 else "weakened"


def test_onoff(sig, fwd, h, split, last10_from):
    frame = pd.DataFrame({"s": sig, "f": fwd}).dropna()
    masks = _periods(frame.index, split, last10_from)
    res = {k: onoff_stats(frame.s[m], frame.f[m], h) for k, m in masks.items()}
    res["by_decade"] = _decades(lambda m: onoff_stats(frame.s[m], frame.f[m], h), frame.index)
    return res


def test_premium(values, h, split, last10_from):
    v = values.dropna()
    masks = _periods(v.index, split, last10_from)
    res = {k: premium_stats(v[m], h) for k, m in masks.items()}
    res["by_decade"] = _decades(lambda m: premium_stats(v[m], h), v.index)
    return res


# ---------------------------------------------------------------- report

def sector_momentum_spread(closes, h=21, lookback=63):
    """Daily series: next-h return of the top-3 sectors by past `lookback` return, minus the 9-sector average."""
    df = pd.DataFrame(closes).dropna()
    if df.shape[1] < 6 or len(df) < lookback + h + MIN_SIDE:
        return pd.Series(dtype=float), []
    past = df / df.shift(lookback) - 1
    fwd = (df.shift(-h) / df - 1) * 100
    spread = {}
    for d in df.index[lookback:]:
        p, f = past.loc[d], fwd.loc[d]
        if p.isna().any() or f.isna().any():
            continue
        top = p.nlargest(3).index
        spread[d] = f[top].mean() - f.mean()
    top_now = list(past.iloc[-1].nlargest(3).index) if len(past) else []
    return pd.Series(spread, dtype=float), top_now


def build_report(spx, factors=None, sectors=None, split=SPLIT, asof=None):
    """spx: Series of ^GSPC closes (ISO-date index). factors: DataFrame of decimal daily returns with any of
    Mkt-RF, SMB, HML, Mom. sectors: {etf: closes}. Pure (no network) so it can be tested."""
    spx = spx.dropna().astype(float).sort_index()
    asof = asof or spx.index[-1]
    last10_from = f"{int(asof[:4]) - 10}{asof[4:]}"
    tests = []

    sigs = market_signals(spx)
    for pid, name, desc, horizons in MARKET_PATTERNS:
        for h in horizons:
            fwd = forward_return(spx, h)
            res = test_onoff(sigs[pid], fwd, h, split, last10_from)
            now = sigs[pid].iloc[-1]
            tests.append({"id": f"{pid}_{h}d", "pattern": pid, "kind": "onoff", "group": "market", "name": name,
                          "desc": desc, "horizon_days": h, "asset": "S&P 500",
                          "today_on": None if pd.isna(now) else bool(now == 1), **res})

    factors = factors if factors is not None else pd.DataFrame()
    fmap = {c.strip().lower(): c for c in factors.columns}
    for pid, col, desc, q in FACTOR_PREMIUMS:
        c = fmap.get(col.lower())
        if c is None:
            continue
        res = test_premium(forward_sum(factors[c], 21), 21, split, last10_from)
        tests.append({"id": pid, "pattern": pid, "kind": "premium", "group": "factor", "name": f"{col}: {desc}",
                      "desc": q, "horizon_days": 21, "asset": f"Fama-French {col}", "today_on": None, **res})
    c = fmap.get("mom")
    if c is not None:
        mom = factors[c]
        past = (1 + mom.fillna(0)).rolling(252).apply(lambda x: x.prod(), raw=True) - 1
        sig = _flag(past > 0, past.notna())
        res = test_onoff(sig, forward_sum(mom, 21), 21, split, last10_from)
        now = sig.iloc[-1]
        tests.append({"id": "mom_timing_21d", "pattern": "mom_timing", "kind": "onoff", "group": "factor",
                      "name": "จับจังหวะโมเมนตัม", "desc": "กลยุทธ์ MOM ที่ทำกำไรใน 12 เดือนที่ผ่านมา ทำกำไรต่อในเดือนถัดไปไหม",
                      "horizon_days": 21, "asset": "Fama-French MOM",
                      "today_on": None if pd.isna(now) else bool(now == 1), **res})

    top_now = []
    if sectors:
        spread, top_now = sector_momentum_spread(sectors)
        if len(spread):
            res = test_premium(spread, 21, split, last10_from)
            tests.append({"id": "sector_mom_21d", "pattern": "sector_mom", "kind": "premium", "group": "sector",
                          "name": "โมเมนตัมเซกเตอร์", "desc": "ถือ 3 เซกเตอร์ที่ขึ้นแรงสุดใน 3 เดือน เทียบกับถือเฉลี่ยทุกเซกเตอร์",
                          "horizon_days": 21, "asset": "SPDR sector ETFs", "today_on": None,
                          "today_top": top_now, **res})

    m = len(tests)
    z_crit = round(NormalDist().inv_cdf(1 - 0.05 / (2 * m)), 2) if m else 1.96
    for t in tests:
        t["verdict"] = verdict(t["discovery"], t["holdout"], z_crit)
        # Showed up only after the split: looking for it there would be data snooping, so it is flagged, not counted.
        h = t["holdout"] or {}
        t["holdout_only"] = t["verdict"] == "none" and abs(h.get("z") or 0) >= 1.96
        lt = t.get("last10y")
        t["last10y_same_sign"] = (None if not lt or not t["discovery"] or lt["diff"] is None
                                  else (lt["diff"] > 0) == (t["discovery"]["diff"] > 0))

    counts = {}
    for t in tests:
        counts[t["verdict"]] = counts.get(t["verdict"], 0) + 1

    def _brief(t):
        h = t["holdout"] or {}
        out = {"id": t["id"], "name": t["name"], "verdict": t["verdict"], "horizon_days": t["horizon_days"],
               "holdout_diff_pct": h.get("diff"), "holdout_ci95": h.get("ci95"),
               "last10y_diff_pct": (t.get("last10y") or {}).get("diff")}
        if t.get("today_on") is not None:
            out["today_on"] = t["today_on"]
        if t.get("today_top"):
            out["today_top"] = t["today_top"]
        return out

    spans = {"spx": [spx.index[0], spx.index[-1]]}
    if len(factors):
        spans["factors"] = [factors.index[0], factors.index[-1]]
    if sectors:
        s = pd.DataFrame(sectors).dropna()
        if len(s):
            spans["sectors"] = [s.index[0], s.index[-1]]

    return {
        "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "asof": asof,
        "split": split,
        "last10y_from": last10_from,
        "data_spans": spans,
        "tests_count": m,
        "z_threshold": z_crit,
        "verdict_counts": counts,
        "tests": tests,
        "for_prompt": {
            "note": ("ผลทดสอบระดับดัชนี/factor ย้อนหลังเกือบ 100 ปี ไม่ใช่สัญญาณรายหุ้น; "
                     "นับเฉพาะ survived; weakened = ทิศเดิมแต่แยกจากดวงไม่ได้ในข้อมูลหลังปี 2005; "
                     "holdout_only_unconfirmed = เพิ่งเห็นหลังปี 2005 เท่านั้น ยังนับไม่ได้ (อาจเป็นดวง)"),
            "survived": [_brief(t) for t in tests if t["verdict"] == "survived"],
            "weakened": [_brief(t) for t in tests if t["verdict"] == "weakened"],
            "failed": [t["id"] for t in tests if t["verdict"] == "failed"],
            "holdout_only_unconfirmed": [_brief(t) for t in tests if t["holdout_only"]],
        },
        "method_note": (f"แบ่งข้อมูล: ถึง {split} ใช้หา pattern, หลังจากนั้นใช้ทดสอบ · ผลตอบแทนเป็น % ต่อช่วงถือ · "
                        f"ช่วง 95% หักผลที่ช่วงถือซ้อนกัน (n/h) แต่ยังแคบเกินจริงเล็กน้อยเพราะความผันผวนเกาะกลุ่ม · "
                        f"ทดสอบ {m} แบบ จึงต้อง |z| ≥ {z_crit} ในช่วงหา pattern (Bonferroni) · "
                        "pattern มาจากงานวิจัยที่ตีพิมพ์แล้ว จึงมี look-ahead ที่ตัดไม่ได้ ให้ดูช่วง 10 ปีล่าสุดประกอบ · "
                        "ไม่รวมค่าธรรมเนียม ภาษี และเงินปันผลของดัชนี"),
    }


def main():
    print("[research] downloading ^GSPC and sector ETFs ...", flush=True)
    closes = fetch_closes(["^GSPC"] + SECTOR_ETFS)
    if "^GSPC" not in closes or len(closes["^GSPC"]) < 5000:
        print("[research] ^GSPC history unavailable; keeping the previous research.json", flush=True)
        return 1
    factors = pd.DataFrame()
    try:
        ff3 = fetch_french(FRENCH_URLS["ff3"])
        mom = fetch_french(FRENCH_URLS["mom"])
        factors = ff3.join(mom, how="outer")
        print(f"[research] French factors: {factors.index[0]} -> {factors.index[-1]} ({len(factors)} days)", flush=True)
    except Exception as e:  # the S&P tests still run without the factor library
        print(f"[research] French data library unavailable: {e}", flush=True)
    sectors = {s: closes[s] for s in SECTOR_ETFS if s in closes}
    report = build_report(closes["^GSPC"], factors, sectors)
    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    with open(OUT_PATH, "w", encoding="utf-8") as f:
        json.dump(report, f, ensure_ascii=False, indent=1)
    print(f"[research] {report['tests_count']} tests, z threshold {report['z_threshold']}: {report['verdict_counts']}", flush=True)
    for t in report["tests"]:
        d, h = t["discovery"] or {}, t["holdout"] or {}
        print(f"  {t['id']:<18} {t['verdict']:<9} disc {d.get('diff')} (z {d.get('z')})  hold {h.get('diff')} {h.get('ci95')}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
