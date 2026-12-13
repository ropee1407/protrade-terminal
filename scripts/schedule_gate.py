"""Does the daily run have work to do? Decided before any dependency is installed.

GitHub started this repo's scheduled runs 8-16 hours late in December 2026, so the workflow is
scheduled every hour and the first run after the US close does the trading day. Every other run
stops here in a few seconds and writes nothing, so it makes no commit. Standard library only.

run_protrade.py uses the same functions, so the workflow and the pipeline can't disagree.
Workflow use: `python3 scripts/schedule_gate.py` writes due=true|false to $GITHUB_OUTPUT.
"""
import json
import os
import sys
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from market_calendar import build_calendar  # noqa: E402

ET = ZoneInfo("America/New_York")
DATA_READY_MINUTE = 16 * 60 + 30  # 16:30 ET: closing prices are settled
MAX_ATTEMPTS = 3  # runs per trading day that may end failed/partial before hourly retries stop


def expected_asof(holidays, now_et):
    """Latest trading day whose close is available at now_et (ET wall clock)."""
    check = now_et.date()
    for i in range(14):
        d_str = check.isoformat()
        if check.weekday() < 5 and d_str not in holidays:
            if i == 0 and (now_et.hour * 60 + now_et.minute) < DATA_READY_MINUTE:
                check -= timedelta(days=1)
                continue
            return d_str
        check -= timedelta(days=1)
    return now_et.date().isoformat()


def already_done(heartbeat, asof):
    hb = heartbeat or {}
    return hb.get("last_ok_asof") == asof and hb.get("status") in ("ok", "skipped")


def gave_up(heartbeat, asof, max_attempts=MAX_ATTEMPTS):
    hb = heartbeat or {}
    return hb.get("expected_asof") == asof and int(hb.get("attempts") or 0) >= max_attempts


def decide(heartbeat, asof, force=False):
    """-> (due, reason)."""
    if force:
        return True, f"force_run for {asof}"
    if already_done(heartbeat, asof):
        return False, f"{asof} already done"
    if gave_up(heartbeat, asof):
        return False, (f"{asof}: {heartbeat.get('attempts')} runs did not finish ok; hourly retries stop "
                       f"until the next trading day (run manually with force_run=true to try again)")
    return True, f"{asof} is due"


def next_attempt(heartbeat, asof):
    hb = heartbeat or {}
    return (int(hb.get("attempts") or 0) if hb.get("expected_asof") == asof else 0) + 1


def holidays_for(watchlist, year):
    wl = watchlist or {}
    return build_calendar([year - 1, year, year + 1], wl.get("holidays", []), wl.get("half_days", []))["holidays"]


def _load(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {}


def main(data_dir="data", now_et=None):
    now_et = now_et or datetime.now(ET)
    holidays = holidays_for(_load(f"{data_dir}/watchlist.json"), now_et.year)
    asof = expected_asof(holidays, now_et)
    force = os.getenv("FORCE_RUN", "false").lower() == "true"
    due, reason = decide(_load(f"{data_dir}/heartbeat.json"), asof, force)
    print(f"[gate] due={str(due).lower()}: {reason}")
    out = os.getenv("GITHUB_OUTPUT")
    if out:
        with open(out, "a", encoding="utf-8") as f:
            f.write(f"due={'true' if due else 'false'}\n")
    return due


if __name__ == "__main__":
    main()
