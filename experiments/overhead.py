"""Pipeline overhead: median duration of each CI stage across recent runs.

Pulls job timings for the last N successful full `ci` runs from the GitHub API
(via the `gh` CLI), then writes:
  experiments/results/overhead.csv   per-stage median, min, max, n (the table view)
  experiments/results/overhead.png   bar chart for the report and slides

Usage (from the repo root, gh logged in):
  python experiments/overhead.py              # last 10 runs
  python experiments/overhead.py --limit 20

To collect more samples without new commits:  gh workflow run ci --ref main

Only push and workflow_dispatch runs are used: pull_request runs skip Stages
3-7, so mixing them in would give the early stages more samples than the late ones.
"""

from __future__ import annotations

import argparse
import csv
import json
import re
import statistics
import subprocess
from datetime import datetime
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import FancyBboxPatch  # noqa: E402

# Chart tokens (light mode, validated single-series slot).
SERIES = "#257de0"
INK = "#191919"
INK_2 = "#666666"
BASELINE = "#c2c2c2"
SURFACE = "#ffffff"
FONT = ["Segoe UI", "DejaVu Sans"]


def gh_json(*args: str):
    out = subprocess.run(["gh", *args], check=True, capture_output=True, text=True).stdout
    return json.loads(out)


def ts(s: str) -> datetime:
    return datetime.fromisoformat(s.replace("Z", "+00:00"))


def short_name(job_name: str) -> str:
    # "Stages 3-6 / Stage 3: build and push" -> "Stage 3: build and push"
    return job_name.split(" / ")[-1]


def stage_key(name: str) -> tuple[float, str]:
    m = re.match(r"Stages? (\d+)", name)
    return (float(m.group(1)) if m else 2.5, name)  # unit tests sit after Stage 2


def collect(limit: int):
    runs = gh_json(
        "run", "list", "--workflow", "ci", "--status", "success",
        "--limit", str(limit * 3), "--json", "databaseId,event",
    )
    runs = [r for r in runs if r["event"] in ("push", "workflow_dispatch")][:limit]
    durations: dict[str, list[float]] = {}
    totals: list[float] = []
    for run in runs:
        info = gh_json("run", "view", str(run["databaseId"]), "--json", "jobs,startedAt,updatedAt")
        totals.append((ts(info["updatedAt"]) - ts(info["startedAt"])).total_seconds())
        for job in info["jobs"]:
            if job["conclusion"] != "success" or not job.get("completedAt"):
                continue
            secs = (ts(job["completedAt"]) - ts(job["startedAt"])).total_seconds()
            durations.setdefault(short_name(job["name"]), []).append(secs)
    return durations, totals


def write_csv(rows, path: Path):
    with path.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["stage", "median_s", "min_s", "max_s", "n_runs"])
        for name, vals in rows:
            w.writerow([name, statistics.median(vals), min(vals), max(vals), len(vals)])


def plot(rows, totals, path: Path):
    plt.rcParams["font.family"] = FONT
    names = [n for n, _ in rows]
    medians = [statistics.median(v) for _, v in rows]
    n_runs = max(len(v) for _, v in rows)

    fig, ax = plt.subplots(figsize=(9, 0.48 * len(rows) + 1.6), dpi=200)
    fig.patch.set_facecolor(SURFACE)
    ax.set_facecolor(SURFACE)

    xmax = max(medians) * 1.15
    ax.set_xlim(0, xmax)
    ax.set_ylim(-0.5, len(rows) - 0.5)
    fig.canvas.draw()

    # Data units per pixel on each axis, so the 4px rounded tip stays round.
    bbox = ax.get_window_extent()
    x_per_px = xmax / bbox.width
    y_per_px = len(rows) / bbox.height
    bar_h = min(0.5, 22 * y_per_px * fig.dpi / 96)  # ~22 CSS px, never fills the slot
    r = 4 * fig.dpi / 96 * x_per_px

    top = len(rows) - 1  # first stage drawn at the top (axis not inverted,
    for k, w in enumerate(medians):  # which keeps the rounded tip undistorted)
        i = top - k
        y0 = i - bar_h / 2
        # One rounded shape that starts left of the axis: the axes clip its left
        # corners, so the baseline end is square and the data end is rounded.
        ax.add_patch(FancyBboxPatch(
            (-2 * r, y0), w + 2 * r, bar_h, boxstyle=f"round,pad=0,rounding_size={r}",
            mutation_aspect=y_per_px / x_per_px, linewidth=0, facecolor=SERIES,
        ))
        ax.text(w + xmax * 0.012, i, f"{w:.0f} s", va="center", ha="left", fontsize=10, color=INK)

    ax.set_yticks([top - k for k in range(len(rows))], names, fontsize=10, color=INK)
    ax.tick_params(axis="y", length=0, pad=8)
    ax.set_xticks([])  # every bar carries its value at the tip
    for side in ("top", "right", "bottom"):
        ax.spines[side].set_visible(False)
    ax.spines["left"].set_color(BASELINE)
    ax.spines["left"].set_linewidth(1)

    runs_word = "run" if n_runs == 1 else "runs"
    fig.text(0.02, 0.97, "Time each pipeline stage takes", fontsize=14, fontweight="semibold",
             color=INK, va="top")
    fig.text(0.02, 0.97 - 0.32 / fig.get_figheight(),
             f"Median job duration across {n_runs} successful {runs_word} of ci.yml. "
             f"Stages 0-2 and unit tests run in parallel;\nmedian end-to-end pipeline time: "
             f"{statistics.median(totals) / 60:.1f} min.",
             fontsize=9.5, color=INK_2, va="top", linespacing=1.4)
    fig.subplots_adjust(left=0.3, right=0.95, top=1 - 1.05 / fig.get_figheight(), bottom=0.04)
    fig.savefig(path, facecolor=SURFACE)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--limit", type=int, default=10, help="number of recent successful full runs")
    ap.add_argument("--out", type=Path, default=Path("experiments/results"))
    args = ap.parse_args()

    durations, totals = collect(args.limit)
    if not durations:
        raise SystemExit("no successful push or manual runs of ci.yml found")
    rows = sorted(durations.items(), key=lambda kv: stage_key(kv[0]))

    args.out.mkdir(parents=True, exist_ok=True)
    write_csv(rows, args.out / "overhead.csv")
    plot(rows, totals, args.out / "overhead.png")
    for name, vals in rows:
        print(f"{statistics.median(vals):7.1f} s  (n={len(vals)})  {name}")
    print(f"end-to-end median: {statistics.median(totals):.0f} s over {len(totals)} runs")


if __name__ == "__main__":
    main()
