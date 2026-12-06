"""Open / update / close a GitHub Issue when the daily run fails or is partial (GitHub emails the owner).

Run as the last workflow step with `if: always()`. Needs the `gh` CLI (preinstalled on GitHub runners),
GH_TOKEN with issues: write, JOB_STATUS (${{ job.status }}) and RUN_URL.
"""
import json
import os
import subprocess
import sys

LABEL = "bot-alert"
TITLE = "ProTrade daily run needs attention"


def decide(job_status, heartbeat):
    """-> ("open", reason) | ("close", reason) | ("none", reason)."""
    hb = heartbeat or {}
    status = hb.get("status")
    if job_status and job_status != "success":
        return "open", f"workflow job {job_status} (heartbeat: {status or 'n/a'}, note: {hb.get('note', '')})"
    if status in ("failed", "partial"):
        return "open", f"run finished with status '{status}': {hb.get('note', '')}"
    if status in ("ok", "skipped"):
        return "close", f"run {status} for {hb.get('expected_asof', '?')}"
    return "none", f"unknown status {status!r}"


def gh(*args):
    return subprocess.run(["gh", *args], check=True, capture_output=True, text=True).stdout


def main():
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
