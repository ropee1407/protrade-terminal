"""Open / update / close a GitHub Issue when the daily run fails or is partial (GitHub emails the owner).

Run as the last workflow step with `if: always()`. Needs the `gh` CLI (preinstalled on GitHub runners),
GH_TOKEN with issues: write, JOB_STATUS (${{ job.status }}) and RUN_URL.
"""
import json
import os
import subprocess
import sys
from datetime import datetime, timedelta, timezone

LABEL = "bot-alert"
TITLE = "ProTrade daily run needs attention"
TEST_LABEL = "bot-alert-test"
TEST_TITLE = "[self-test] ProTrade alert check"


STALE_AFTER = timedelta(hours=2)  # a run takes well under an hour: an older heartbeat is from an earlier run


def heartbeat_is_stale(hb, now=None):
    try:
        last = datetime.fromisoformat(hb["last_checked"])
    except (KeyError, TypeError, ValueError):
        return True
    if last.tzinfo is None:
        last = last.replace(tzinfo=timezone.utc)
    now = now or datetime.now(timezone.utc)
    return now - last > STALE_AFTER


def decide(job_status, heartbeat, now=None):
    """-> ("open", reason) | ("close", reason) | ("none", reason)."""
    hb = heartbeat or {}
    status = hb.get("status")
    if job_status and job_status != "success":
        if heartbeat_is_stale(hb, now):
            return "open", (f"workflow job {job_status} before the pipeline finished: no new data was written "
                            f"(data/heartbeat.json is from an earlier run, last checked {hb.get('last_checked', 'n/a')})")
        return "open", f"workflow job {job_status} (heartbeat: {status or 'n/a'}, note: {hb.get('note', '')})"
    if status in ("failed", "partial"):
        return "open", f"run finished with status '{status}': {hb.get('note', '')}"
    warnings = hb.get("warnings") or []
    if status == "ok" and warnings:  # v4.17: the run finished but a part of it failed
        return "open", f"run ok for {hb.get('expected_asof', '?')} but part of it failed: " + "; ".join(warnings)[:300]
    if status == "skipped" and warnings:  # hourly no-op runs leave that issue open without commenting
        return "none", "skipped; the last run's failed parts are still open"
    if status == "waiting":  # v4.67.1: Yahoo had no close yet; the next run retries, nothing failed
        return "none", f"waiting for the {hb.get('expected_asof', '?')} close"
    if status in ("ok", "skipped"):
        return "close", f"run {status} for {hb.get('expected_asof', '?')}"
    return "none", f"unknown status {status!r}"


def gh(*args):
    return subprocess.run(["gh", *args], check=True, capture_output=True, text=True).stdout


def self_test(run_url=""):
    """ALERT_TEST=true: prove the token and gh work by opening a test issue and closing it straight away.
    Uses its own label, so it never touches a real open alert."""
    gh("label", "create", TEST_LABEL, "--color", "bfd4f2", "--description", "Alert self-test (safe to ignore)", "--force")
    url = gh("issue", "create", "--title", TEST_TITLE, "--label", TEST_LABEL,
             "--body", f"Self-test of the failure alert. It closes itself right away.\n\nRun log: {run_url}").strip()
    number = url.rstrip("/").rsplit("/", 1)[-1]
    gh("issue", "close", number, "--comment", "Self-test passed: this workflow can open and close issues.")
    print(f"[alert] self-test ok: opened and closed {url}")
    return number


def main():
    if os.getenv("ALERT_TEST", "false").lower() == "true":
        self_test(os.getenv("RUN_URL", ""))
        return
    try:
        with open("data/heartbeat.json", encoding="utf-8") as f:
            hb = json.load(f)
    except Exception:
        hb = None
    action, reason = decide(os.getenv("JOB_STATUS", ""), hb)
    run_url = os.getenv("RUN_URL", "")
    print(f"[alert] {action}: {reason}")
    if action == "none":
        return
    existing = json.loads(gh("issue", "list", "--label", LABEL, "--state", "open", "--json", "number") or "[]")
    if action == "open":
        body = f"**{reason}**\n\nRun log: {run_url}\n\nThis issue closes itself after the next successful run."
        if existing:
            gh("issue", "comment", str(existing[0]["number"]), "--body", body)
        else:
            gh("label", "create", LABEL, "--color", "d73a4a", "--description", "Automatic alert from the daily run", "--force")
            gh("issue", "create", "--title", TITLE, "--label", LABEL, "--body", body)
    else:
        for issue in existing:
            gh("issue", "close", str(issue["number"]), "--comment", f"Recovered: {reason}. {run_url}")


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # never turn an alert problem into a second failure
        print(f"[alert] could not update the GitHub issue: {e}", file=sys.stderr)
