"""Label a Recorder session on the Mac after the workout.

The watch records motion only. Exercises, reps and set boundaries are added here.

data/raw/<session> is only read, never changed. On the first run the session files are
copied to data/labeled/<session>, and everything below is written there (L = that folder).
(If the folder you pass is not inside a folder called "raw", it is used as it is.)

1. Write L/plan.txt, one line per exercise in the order you did them,
   with the actual reps of each set:
       pushups 15,12,10
       flies 12,10,4+4
   "4+4" is one set: 4 reps heavy, then 4 reps lighter (a drop set). Reps are stored as 8.
   "8-10" is a range you only remember: reps stay empty in sets.csv, the range is kept in plan.txt.
   "?" means no number was given (decision 0010). Nothing is ever guessed.
   Lines starting with # and blank lines are ignored.
   If L/plan.txt does not exist but data/raw/<session>/plan.txt does, it is copied.

2. Suggest and plot:
       python label_session.py data/raw/<session>
   Writes L/boundaries.csv (set,start_s,end_s in seconds from the first sample)
   and L/label_plot.png, and compares the number of boundaries with plan.txt.
   Edit boundaries.csv (change times, delete or add rows) and run the same command again
   to redraw. Your edits are kept. Use --redo to throw them away and suggest again.

3. When the plot and the counts look right:
       python label_session.py data/raw/<session> --write
   Matches the boundaries to plan.txt in order and writes L/sets.csv in the
   Recorder format (setIndex,start,end,exercise,reps; start/end are sample timestamps).
   If the number of boundaries differs from the number of planned sets it stops and
   writes nothing.

The suggestion is a starting point (threshold on smoothed arm movement), not a decision.
Tune it with --thr, --merge-gap and --min-len.
"""
import argparse
import re
import shutil
import sys
from pathlib import Path

import numpy as np
import pandas as pd

import exercises as ex
from load_session import read_samples, samples_path

BIN_SECONDS = 0.5
SMOOTH_SECONDS = 2.0
DEFAULTS = {"thr": 0.12, "merge_gap": 8.0, "min_len": 8.0}


# ---------- where files go ----------

SESSION_FILES = ["header.json", "samples.csv", "samples.csv.z", "sets.csv", "diagnostics.log"]


def labeled_folder(folder):
    """data/raw/<name> -> data/labeled/<name>. Any other folder is used as it is."""
    folder = Path(folder).resolve()
    if folder.parent.name == "raw":
        return folder.parent.parent / "labeled" / folder.name
    return folder


def prepare(raw, labeled):
    """Copy the session files (and plan.txt, if it is only in raw) to the labeled folder.
    Files already in the labeled folder are never overwritten. The raw folder is only read."""
    raw = Path(raw).resolve()
    if labeled == raw:
        return
    labeled.mkdir(parents=True, exist_ok=True)
    for name in SESSION_FILES + ["plan.txt"]:
        src, dst = raw / name, labeled / name
        if src.exists() and not dst.exists():
            shutil.copy2(src, dst)


# ---------- loading ----------

def load_samples(folder):
    samples = read_samples(folder)
    t0 = float(samples["timestamp"].iloc[0])
    return samples, t0


def activity(samples, t0):
    """Smoothed arm movement per 0.5 s bin: mean size of userAcceleration (g).

    Returns (bin_start_seconds, activity, rotation). Bins with no data are NaN.
    """
    t = samples["timestamp"].to_numpy() - t0
    acc = np.linalg.norm(
        samples[["userAccelerationX", "userAccelerationY", "userAccelerationZ"]].to_numpy(), axis=1)
    rot = np.linalg.norm(
        samples[["rotationRateX", "rotationRateY", "rotationRateZ"]].to_numpy(), axis=1)
    n_bins = int(np.floor(t[-1] / BIN_SECONDS)) + 1
    idx = np.floor(t / BIN_SECONDS).astype(int)
    acc_bin = pd.Series(acc).groupby(idx).mean().reindex(range(n_bins))
    rot_bin = pd.Series(rot).groupby(idx).mean().reindex(range(n_bins))
    window = max(1, int(SMOOTH_SECONDS / BIN_SECONDS))
    smooth = acc_bin.rolling(window, center=True, min_periods=1).mean()
    starts = np.arange(n_bins) * BIN_SECONDS
    return starts, smooth.to_numpy(), rot_bin.to_numpy()


def data_gaps(samples, t0, min_gap=1.0):
    t = samples["timestamp"].to_numpy() - t0
    d = np.diff(t)
    return [(float(t[i]), float(t[i + 1])) for i in np.where(d > min_gap)[0]]


# ---------- suggesting set boundaries ----------

def suggest(starts, act, thr, merge_gap, min_len):
    """Runs of movement above thr, joined across short pauses, short runs dropped."""
    active = np.nan_to_num(act, nan=0.0) > thr
    runs = []
    i = 0
    while i < len(active):
        if active[i]:
            j = i
            while j + 1 < len(active) and active[j + 1]:
                j += 1
            runs.append([starts[i], starts[j] + BIN_SECONDS])
            i = j + 1
        else:
            i += 1
    merged = []
    for run in runs:
        if merged and run[0] - merged[-1][1] < merge_gap:
            merged[-1][1] = run[1]
        else:
            merged.append(run)
    return [(a, b) for a, b in merged if b - a >= min_len]


# ---------- plan.txt ----------

_REPS = r"(?:\d+-\d+|\d+(?:\+\d+)*|\?)"
_PLAN_LINE = re.compile(rf"^(.*?)\s+({_REPS}(?:\s*,\s*{_REPS})*)\s*$")


def parse_plan(path):
    """Return a list of planned sets: {exercise, reps, low, high, text}.
    reps is the exact total; None when the user gave a range ('8-10', then low=8 and high=10) or '?' (low=high=None).
    '?' means no number was given (decision 0010); nothing is ever guessed. Raises ValueError on a bad line."""
    sets = []
    for number, raw in enumerate(Path(path).read_text().splitlines(), start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        match = _PLAN_LINE.match(line)
        if not match:
            raise ValueError(f"plan.txt line {number}: cannot read '{raw}'. "
                             f"Expected: exercise name, then reps per set, e.g. 'flies 12,10,4+4' (a range like 8-10 or ? also works)")
        name, reps_text = match.group(1).strip(), match.group(2)
        for token in (p.strip() for p in reps_text.split(",")):
            if token == "?":
                reps, low, high = None, None, None
            elif "-" in token:   # a range the user remembers, e.g. 8-10: reps stays unknown, the range is kept
                low, high = (int(x) for x in token.split("-"))
                if high < low:
                    raise ValueError(f"plan.txt line {number}: range '{token}' goes down")
                reps = None
            else:
                reps = low = high = sum(int(x) for x in token.split("+"))
            sets.append({"exercise": name, "reps": reps, "low": low, "high": high, "text": token})
    return sets


# ---------- boundaries.csv ----------

def write_boundaries(path, bounds):
    pd.DataFrame({"set": range(1, len(bounds) + 1),
                  "start_s": [round(a, 1) for a, _ in bounds],
                  "end_s": [round(b, 1) for _, b in bounds]}).to_csv(path, index=False)


def read_boundaries(path):
    df = pd.read_csv(path)
    bounds = sorted((float(r.start_s), float(r.end_s)) for r in df.itertuples())
    for k, (a, b) in enumerate(bounds, start=1):
        if b <= a:
            raise ValueError(f"boundaries.csv: set {k} ends ({b}) before it starts ({a})")
        if k > 1 and a < bounds[k - 2][1]:
            raise ValueError(f"boundaries.csv: set {k} starts ({a}) before set {k - 1} ends ({bounds[k - 2][1]})")
    return bounds


# ---------- plot ----------

def plot(folder, starts, act, rot, bounds, plan, thr, gaps):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, (ax1, ax2) = plt.subplots(2, 1, figsize=(18, 7), sharex=True,
                                   gridspec_kw={"height_ratios": [3, 1.4]})
    ax1.plot(starts, act, lw=0.8, color="#2b6cb0")
    ax1.axhline(thr, color="#c05621", lw=0.8, ls="--", label=f"threshold {thr} g")
    ax1.set_ylabel("arm movement (g)")
    ax2.plot(starts, rot, lw=0.6, color="#555")
    ax2.set_ylabel("rotation (rad/s)")
    ax2.set_xlabel("seconds from first sample")
    for ax in (ax1, ax2):
        for a, b in gaps:
            ax.axvspan(a, b, color="#999", alpha=0.25, lw=0)
    matches = len(plan) == len(bounds)
    top = np.nanmax(act) if np.isfinite(act).any() else 1
    for k, (a, b) in enumerate(bounds, start=1):
        for ax in (ax1, ax2):
            ax.axvspan(a, b, color="#38a169", alpha=0.25, lw=0)
        label = str(k)
        if matches:
            label = f"{k}\n{plan[k - 1]['exercise']}\n{plan[k - 1]['text']}"
        ax1.text((a + b) / 2, top * 0.97, label, ha="center", va="top", fontsize=7)
    status = f"{len(bounds)} sets marked, plan has {len(plan)}" + ("" if matches else "  <-- MISMATCH")
    gap_note = f", grey = no data ({len(gaps)} gaps)" if gaps else ""
    ax1.set_title(f"{Path(folder).name}: {status}{gap_note}")
    ax1.legend(loc="upper right")
    fig.tight_layout()
    out = Path(folder) / "label_plot.png"
    fig.savefig(out, dpi=110)
    plt.close(fig)
    return out


# ---------- reporting ----------

def count_report(bounds, plan):
    lines = [f"Plan: {len(plan)} sets   Boundaries: {len(bounds)}"]
    per = {}
    for s in plan:
        per.setdefault(s["exercise"], 0)
        per[s["exercise"]] += 1
    lines += [f"  {name}: {n} sets" for name, n in per.items()]
    return "\n".join(lines)


def write_sets(folder, t0, bounds, plan, force):
    sets_path = Path(folder) / "sets.csv"
    if sets_path.exists() and not force:
        existing = pd.read_csv(sets_path)
        if len(existing):
            sys.exit(f"{sets_path} already has {len(existing)} rows. Use --force to replace it.")
    rows = []
    for k, ((a, b), p) in enumerate(zip(bounds, plan), start=1):
        rows.append({"setIndex": k, "start": t0 + a, "end": t0 + b, "exercise": p["exercise"], "reps": p["reps"]})
    df = pd.DataFrame(rows, columns=["setIndex", "start", "end", "exercise", "reps"])
    df["reps"] = df["reps"].astype("Int64")  # whole numbers; unknown ('?') stays empty
    df.to_csv(sets_path, index=False, float_format="%.9f")
    return sets_path


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("folder")
    p.add_argument("--write", action="store_true", help="write sets.csv from boundaries.csv and plan.txt")
    p.add_argument("--redo", action="store_true", help="suggest again, discarding boundaries.csv")
    p.add_argument("--force", action="store_true", help="with --write: replace a sets.csv that already has rows")
    p.add_argument("--thr", type=float, default=DEFAULTS["thr"], help="movement threshold in g (starting point)")
    p.add_argument("--merge-gap", type=float, default=DEFAULTS["merge_gap"],
                   help="join movement separated by less than this many seconds (starting point)")
    p.add_argument("--min-len", type=float, default=DEFAULTS["min_len"],
                   help="drop movement shorter than this many seconds (starting point)")
    args = p.parse_args()

    raw = Path(args.folder)
    if samples_path(raw) is None:
        sys.exit(f"No samples.csv or samples.csv.z in {raw}.")
    folder = labeled_folder(raw)
    prepare(raw, folder)
    print(f"Working in {folder}" + ("" if folder == raw.resolve() else f" (copied from {raw}, which is not changed)"))
    plan_path = folder / "plan.txt"
    if not plan_path.exists():
        sys.exit(f"Missing {plan_path}. Write one line per exercise, e.g. 'pushups 15,12,10'.")
    try:
        plan = parse_plan(plan_path)
    except ValueError as e:
        sys.exit(str(e))
    unknown = ex.unknown_names(plan)
    if unknown:
        sys.exit(f"Not in exercises.csv: {', '.join(unknown)}. Use a name from {ex.LIST}, or add the exercise there first.")

    samples, t0 = load_samples(folder)
    starts, act, rot = activity(samples, t0)
    gaps = data_gaps(samples, t0)
    boundaries_path = folder / "boundaries.csv"

    if args.write:
        if not boundaries_path.exists():
            sys.exit("No boundaries.csv. Run without --write first, check the plot, then run --write.")
        try:
            bounds = read_boundaries(boundaries_path)
        except ValueError as e:
            sys.exit(str(e))
        if len(bounds) != len(plan):
            print(count_report(bounds, plan))
            sys.exit("\nMISMATCH: not writing sets.csv. Fix boundaries.csv (or plan.txt) so the counts agree.")
        out = write_sets(folder, t0, bounds, plan, args.force)
        print(f"Wrote {out} with {len(bounds)} sets.")
        return

    covered = (data_span := samples["timestamp"].iloc[-1] - t0) - sum(b - a for a, b in gaps)
    print(f"Data covers {covered / data_span * 100:.1f} % of the session ({len(gaps)} gaps over 1 s).")
    if covered / data_span < 0.99:
        print("WARNING: motion data has gaps. Boundaries in grey areas are not reliable.")

    if boundaries_path.exists() and not args.redo:
        try:
            bounds = read_boundaries(boundaries_path)
        except ValueError as e:
            sys.exit(str(e))
        print(f"Using your {boundaries_path.name}.")
    else:
        bounds = suggest(starts, act, args.thr, args.merge_gap, args.min_len)
        write_boundaries(boundaries_path, bounds)
        print(f"Suggested {len(bounds)} sets (thr={args.thr} g, merge-gap={args.merge_gap} s, "
              f"min-len={args.min_len} s). Wrote {boundaries_path.name}.")

    out = plot(folder, starts, act, rot, bounds, plan, args.thr, gaps)
    print(count_report(bounds, plan))
    print(f"\nPlot: {out}")
    if len(bounds) == len(plan):
        print("Counts match. Check the plot, then run again with --write.")
    else:
        print("Counts differ. Edit boundaries.csv (or tune --thr/--merge-gap/--min-len with --redo), "
              "then run again.")


if __name__ == "__main__":
    main()
