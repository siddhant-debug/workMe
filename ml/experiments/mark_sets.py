"""Fill in a session whose set start and end were marked on the watch (decision 0010).

The watch writes sets.csv with only the times of each pinch pair (setIndex,start,end;
exercise and reps empty). This script adds the exercise and reps from plan.txt, in order.

    python mark_sets.py data/raw/<session>

data/raw/<session> is only read. Files are copied to data/labeled/<session> (as in label_session.py)
and L/sets.csv (setIndex,start,end,exercise,reps) and L/marks_plot.png are written there.
plan.txt is one line per exercise, reps per set; '?' means the reps are unknown and stay empty.

It stops and writes nothing if: there are no marks, a set has no end, a set ends before it starts,
sets overlap, a mark is outside the recorded data, or the number of marked sets differs from the
number in plan.txt (both lists are printed side by side so you can see where a pinch was missed
or doubled). It never guesses.
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

import exercises as ex
import label_session as ls
from load_session import samples_path

COLUMNS = ["setIndex", "start", "end", "exercise", "reps"]


def read_marks(path):
    """The watch's sets.csv as a list of (start, end) in sample timestamps; end is None for an open set."""
    df = pd.read_csv(path)
    marks = []
    for r in df.itertuples():
        end = None if pd.isna(r.end) else float(r.end)
        marks.append((float(r.start), end))
    return marks


def check_marks(marks, plan, first, last):
    """Return a list of problems (empty if the marks can be matched to the plan). Pure, no files."""
    problems = []
    if not marks:
        return ["No set marks in sets.csv. Was the session recorded with set marks (build 6 or later)?"]
    previous_end = None
    for k, (start, end) in enumerate(marks, start=1):
        if end is None:
            problems.append(f"set {k} has no end (started at {start - first:.1f} s and never ended)")
            previous_end = None
            continue
        if end <= start:
            problems.append(f"set {k} ends ({end - first:.1f} s) before it starts ({start - first:.1f} s)")
        if start < first or end > last:
            problems.append(f"set {k} ({start - first:.1f} to {end - first:.1f} s) is outside the recorded data "
                            f"(0 to {last - first:.1f} s)")
        if previous_end is not None and start < previous_end:
            problems.append(f"set {k} starts ({start - first:.1f} s) before set {k - 1} ends ({previous_end - first:.1f} s)")
        previous_end = end
    if len(marks) != len(plan):
        problems.append(f"{len(marks)} marked sets but plan.txt has {len(plan)}")
    return problems


def side_by_side(marks, plan, first):
    """Two columns, marked sets against planned sets, so a missed or doubled pinch shows."""
    lines = [f"{'#':>3}  {'marked (s from start)':<26}  planned"]
    for i in range(max(len(marks), len(plan))):
        if i < len(marks):
            start, end = marks[i]
            left = f"{start - first:7.1f} to " + (f"{end - first:7.1f}" if end is not None else "   open")
        else:
            left = "-"
        right = f"{plan[i]['exercise']} {plan[i]['text']}" if i < len(plan) else "-"
        lines.append(f"{i + 1:>3}  {left:<26}  {right}")
    return "\n".join(lines)


def build_rows(marks, plan):
    rows = [{"setIndex": k, "start": a, "end": b, "exercise": p["exercise"], "reps": p["reps"]}
            for k, ((a, b), p) in enumerate(zip(marks, plan), start=1)]
    df = pd.DataFrame(rows, columns=COLUMNS)
    df["reps"] = df["reps"].astype("Int64")
    return df


def plot(folder, samples, t0, marks, plan):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    starts, act, rot = ls.activity(samples, t0)
    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(18, 7), sharex=True, gridspec_kw={"height_ratios": [3, 1.4]})
    ax1.plot(starts, act, lw=0.8, color="#2b6cb0")
    ax1.set_ylabel("arm movement (g)")
    ax2.plot(starts, rot, lw=0.6, color="#555")
    ax2.set_ylabel("rotation (rad/s)")
    ax2.set_xlabel("seconds from first sample")
    top = np.nanmax(act) if np.isfinite(act).any() else 1
    for k, ((a, b), p) in enumerate(zip(marks, plan), start=1):
        for ax in (ax1, ax2):
            ax.axvspan(a - t0, b - t0, color="#38a169", alpha=0.25, lw=0)
        ax1.text((a + b) / 2 - t0, top * 0.97, f"{k}\n{p['exercise']}\n{p['text']}", ha="center", va="top", fontsize=7)
    ax1.set_title(f"{Path(folder).name}: {len(marks)} sets marked on the watch")
    fig.tight_layout()
    out = Path(folder) / "marks_plot.png"
    fig.savefig(out, dpi=110)
    plt.close(fig)
    return out


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("folder")
    args = p.parse_args()

    raw = Path(args.folder)
    if samples_path(raw) is None:
        sys.exit(f"No samples.csv or samples.csv.z in {raw}.")
    if not (raw / "sets.csv").exists():
        sys.exit(f"No sets.csv in {raw}.")
    folder = ls.labeled_folder(raw)
    ls.prepare(raw, folder)
    print(f"Working in {folder}" + ("" if folder == raw.resolve() else f" (copied from {raw}, which is not changed)"))
    plan_path = folder / "plan.txt"
    if not plan_path.exists():
        sys.exit(f"Missing {plan_path}. One line per exercise, e.g. 'dips 10,?,8'.")
    try:
        plan = ls.parse_plan(plan_path)
    except ValueError as e:
        sys.exit(str(e))
    unknown = ex.unknown_names(plan)
    if unknown:
        sys.exit(f"Not in exercises.csv: {', '.join(unknown)}. Use a name from {ex.LIST}, or add the exercise there first.")

    samples, t0 = ls.load_samples(folder)
    last = float(samples["timestamp"].iloc[-1])
    marks = read_marks(raw / "sets.csv")
    problems = check_marks(marks, plan, t0, last)
    if problems:
        print("\n".join(f"PROBLEM: {m}" for m in problems))
        print(side_by_side(marks, plan, t0))
        sys.exit("Nothing written. Fix plan.txt (or the marks) and run again.")

    build_rows(marks, plan).to_csv(folder / "sets.csv", index=False, float_format="%.9f")
    out = plot(folder, samples, t0, marks, plan)
    print(side_by_side(marks, plan, t0))
    unknown = sum(1 for s in plan if s["low"] is None)
    ranges = sum(1 for s in plan if s["reps"] is None and s["low"] is not None)
    print(f"Wrote {folder / 'sets.csv'} ({len(marks)} sets"
          + (f", {unknown} with no rep number" if unknown else "")
          + (f", {ranges} with a range (kept in plan.txt; sets.csv reps stay empty)" if ranges else "")
          + f") and {out}")


if __name__ == "__main__":
    main()
