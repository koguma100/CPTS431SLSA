"""Record the seeded test results (T1-T8) from GitHub Actions.

For each test it finds the latest completed run, lists which pipeline stages
failed (and the failing step), and compares that with the expected stage.

  python experiments/record.py

Writes experiments/results/detection.csv and detection.md (the table for the
report). Re-run it any time; it always reflects the latest runs. Needs `gh`
logged in, run from the repo root.
"""

from __future__ import annotations

import csv
import json
import re
import subprocess
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path

OUT = Path("experiments/results")


@dataclass
class Test:
    id: str
    seeded: str
    workflow: str
    branch: str | None = None
    event: str | None = None
    expect: set[int] = field(default_factory=set)  # stages expected to fail; empty = must pass
    expect_text: str = ""
    marker: bool = False  # T8: check logs for the HIJACKED marker instead of stages
    history: int = 1  # how many recent runs to record


TESTS = [
    # event=None: push or manual (workflow_dispatch) runs of main both count.
    Test("clean", "None: main branch (false-positive check)", "ci.yml", "main", None,
         expect_text="all stages pass"),
    Test("T1", "Fake AWS key committed, then deleted in a later commit", "ci.yml",
         "test/t1-secret", "push", {1}, "Stage 1 (Gitleaks, history)"),
    Test("T2", "Old dependency: requests 2.19.1 (pulls urllib3 1.23)", "ci.yml",
         "test/t2-vulnerable-dependency", "push", {2}, "Stage 2"),
    Test("T3", "Outdated base image: python:3.12.0-slim-bookworm, no OS updates", "ci.yml",
         "test/t3-outdated-base", "push", {4, 7}, "Stage 4 (and Stage 7)"),
    Test("T4", "Dockerfile with no USER line (runs as root)", "ci.yml",
         "test/t4-root-user", "push", {7}, "Stage 7"),
    Test("T5", "Base image referenced as python:latest", "ci.yml",
         "test/t5-latest-tag", "push", {7}, "Stage 7"),
    Test("T6", "Unsigned image pushed by hand to the :main tag", "gate.yml",
         None, "workflow_dispatch", {7}, "Stage 7 signature check"),
    Test("T7", "Image built and signed by a different workflow (t7-rogue-build.yml)",
         "t7-rogue-build.yml", "test/t7-rogue-workflow", "push", {7},
         "Stage 7 signer-identity check"),
    Test("T8-pin", "Action referenced by movable tag @v1", "ci.yml",
         "test/t8-tag-hijack", "push", {0}, "Stage 0 pin check"),
    Test("T8-tag", "Tag-pinned action after the v1 tag is moved", "t8-by-tag.yml",
         "test/t8-tag-hijack", "push", expect_text="prints HIJACKED after the move",
         marker=True, history=3),
    Test("T8-sha", "SHA-pinned action after the v1 tag is moved", "t8-by-sha.yml",
         "test/t8-tag-hijack", "push", expect_text="never prints HIJACKED",
         marker=True, history=3),
]


def gh(*args: str) -> str:
    r = subprocess.run(["gh", *args], capture_output=True, text=True, encoding="utf-8")
    if r.returncode != 0:
        raise RuntimeError(r.stderr.strip())
    return r.stdout


def stages_of(job_name: str) -> set[int]:
    name = job_name.split(" / ")[-1]
    m = re.match(r"Stages? (\d+)(?:-(\d+))?", name)
    if not m:
        return set()
    lo = int(m.group(1))
    hi = int(m.group(2) or lo)
    return set(range(lo, hi + 1))


def latest_runs(t: Test) -> list[dict]:
    args = ["run", "list", "--workflow", t.workflow, "--status", "completed",
            "--limit", str(t.history + 10), "--json", "databaseId,conclusion,url,headSha,createdAt,displayTitle"]
    if t.branch:
        args += ["--branch", t.branch]
    if t.event:
        args += ["--event", t.event]
    try:
        runs = json.loads(gh(*args))
    except RuntimeError:
        return []  # workflow has never run (e.g. only exists on an unpushed branch)
    # A cancelled run (superseded by a newer push) says nothing about detection.
    return [r for r in runs if r["conclusion"] != "cancelled"][: t.history]


def failures(run_id: int) -> tuple[set[int], list[str]]:
    jobs = json.loads(gh("run", "view", str(run_id), "--json", "jobs"))["jobs"]
    stages: set[int] = set()
    where: list[str] = []
    for j in jobs:
        if j["conclusion"] != "failure":
            continue
        stages |= stages_of(j["name"])
        steps = [s["name"] for s in j.get("steps", []) if s.get("conclusion") == "failure"]
        where.append(j["name"].split(" / ")[-1] + (f" -> {steps[0]}" if steps else ""))
    return stages, where


def marker_in_log(run_id: int) -> str:
    log = gh("run", "view", str(run_id), "--log")
    if "HIJACKED" in log.replace('echo "HIJACKED', ""):  # ignore the echoed command line
        return "HIJACKED printed"
    if "legitimate v1 code" in log:
        return "legitimate v1 code"
    return "no marker found"


def evaluate(t: Test, run: dict) -> tuple[str, str]:
    if t.marker:
        seen = marker_in_log(run["databaseId"])
        return seen, seen
    failed, where = failures(run["databaseId"])
    observed = "; ".join(where) if where else "all jobs passed"
    if not t.expect:
        return observed, "no false positive" if run["conclusion"] == "success" else "FALSE POSITIVE"
    if run["conclusion"] == "success":
        return observed, "MISSED"
    if failed & t.expect:
        return observed, "caught at expected stage"
    return observed, "caught at a different stage"


def main() -> None:
    rows = []
    for t in TESTS:
        runs = latest_runs(t)
        if not runs:
            rows.append(dict(id=t.id, seeded=t.seeded, expected=t.expect_text, observed="",
                             verdict="not run yet", run_url="", commit="", run_at=""))
            continue
        for run in runs:
            observed, verdict = evaluate(t, run)
            rows.append(dict(id=t.id, seeded=t.seeded, expected=t.expect_text, observed=observed,
                             verdict=verdict, run_url=run["url"], commit=run["headSha"][:7],
                             run_at=run["createdAt"]))

    OUT.mkdir(parents=True, exist_ok=True)
    with (OUT / "detection.csv").open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)

    now = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    lines = [
        f"# Seeded test results\n\nRecorded {now} by `experiments/record.py`.\n",
        "| ID | Seeded change | Expected | Observed (failed job -> step) | Verdict | Run |",
        "|---|---|---|---|---|---|",
    ]
    for r in rows:
        link = f"[{r['commit']}]({r['run_url']})" if r["run_url"] else ""
        lines.append(f"| {r['id']} | {r['seeded']} | {r['expected']} | {r['observed']} | **{r['verdict']}** | {link} |")
    (OUT / "detection.md").write_text("\n".join(lines) + "\n", encoding="utf-8")

    for r in rows:
        print(f"{r['id']:7} {r['verdict']:28} {r['observed']}")
    print(f"\nwrote {OUT / 'detection.csv'} and {OUT / 'detection.md'}")


if __name__ == "__main__":
    main()
