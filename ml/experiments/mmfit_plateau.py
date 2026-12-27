"""Run the rep-rhythm plateau set finder (segment_session.py) on MM-Fit workouts and compare with the true sets.

Usage:
    python mmfit_plateau.py w00 w05 w13            # left-wrist watch, one fixed setting for all
    python mmfit_plateau.py w00 w05 w13 --plot w00 # also draw true vs detected for one workout

Exploration script (ml/experiments). Watch data only (MM-Fit's smartwatch). The settings are the
defaults in segment_session.py, the same for every workout. Nothing is tuned per workout.

The plan given to the set finder is MM-Fit's own label list (exercise and reps per set, in order),
the same thing plan.txt gives for a Recorder session. The true start/end times are used only to score.

Scoring. A true set and a detected set match if they overlap with intersection over union (IoU) of at
least MATCH_IOU, one to one, best overlap first. Found = matched true sets. Missed = true sets with no
match. Extra = detected sets with no match. Boundary error = |detected - true| for the start and the
end of each matched pair, in seconds.

Outputs (results.csv, the plot) go to --out, default data/external/mmfit-results/ (gitignored, outside
the downloaded folder). The downloaded files in data/external/mmfit/ are only read.
"""
import argparse
from pathlib import Path

import numpy as np
import pandas as pd

import mmfit_loader as mm
import segment_session as ss

MATCH_IOU = 0.3


def iou(a, b):
    inter = max(0.0, min(a[1], b[1]) - max(a[0], b[0]))
    union = max(a[1], b[1]) - min(a[0], b[0])
    return inter / union if union > 0 else 0.0


def match(true, found, min_iou=MATCH_IOU):
    """[(true_index, found_index, iou)] one to one, greedy on the best IoU."""
    pairs = sorted(((iou(t, f), i, j) for i, t in enumerate(true) for j, f in enumerate(found)), reverse=True)
    used_t, used_f, out = set(), set(), []
    for v, i, j in pairs:
        if v < min_iou:
            break
        if i in used_t or j in used_f:
            continue
        used_t.add(i)
        used_f.add(j)
        out.append((i, j, v))
    return sorted(out)


def run(workout, wrist="l"):
    samples, sets, info = mm.load_workout(workout, wrist)
    t0 = float(samples["timestamp"].iloc[0])
    plan = mm.plan_from_sets(sets)
    f = ss.features(samples, t0)
    result = ss.segment(f, plan)
    true = list(zip(sets["start"] - t0, sets["end"] - t0))
    found = result["sets"]
    pairs = match(true, found)
    rows = []
    matched_t = {i: (j, v) for i, j, v in pairs}
    for i, (ts, te) in enumerate(true):
        row = {"workout": workout, "set": i + 1, "exercise": plan[i]["exercise"], "reps": plan[i]["reps"],
               "true_start": ts, "true_end": te, "true_dur": te - ts,
               "conf": result["conf"][i]["confidence"], "det_start": found[i][0], "det_end": found[i][1]}
        if i in matched_t:
            j, v = matched_t[i]
            row.update({"matched": True, "iou": v, "start_err": abs(found[j][0] - ts), "end_err": abs(found[j][1] - te),
                        "same_index": j == i})
        else:
            row.update({"matched": False, "iou": 0.0, "start_err": np.nan, "end_err": np.nan, "same_index": False})
        rows.append(row)
    df = pd.DataFrame(rows)
    extra = len(found) - len(pairs)
    return df, extra, info, f, result, true, plan


def plot(path, workout, f, result, true, plan):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, axes = plt.subplots(3, 1, figsize=(20, 9), sharex=True, gridspec_kw={"height_ratios": [1.2, 2, 2]})
    t = f["t"].to_numpy()
    ax = axes[0]
    for (a, b), p in zip(true, plan):
        ax.axvspan(a, b, ymin=0.55, ymax=0.95, color="#2b6cb0", alpha=0.6)
        ax.text((a + b) / 2, 0.97, f"{p['exercise'][:10]}\n{p['reps']}", ha="center", va="bottom", fontsize=6,
                transform=ax.get_xaxis_transform())
    colors = {"high": "#2e8b57", "low": "#e07b00"}
    for (a, b), c in zip(result["sets"], result["conf"]):
        ax.axvspan(a, b, ymin=0.05, ymax=0.45, color=colors[c["confidence"]], alpha=0.7)
    ax.set_yticks([0.25, 0.75])
    ax.set_yticklabels(["detected", "true (MM-Fit)"])
    ax.set_ylim(0, 1)
    axes[1].plot(t, f["move"], color="#2b6cb0", lw=0.7)
    axes[1].set_ylabel("arm movement (g)")
    axes[2].plot(t, f["rep"], color="#2f855a", lw=0.7, label="rep rhythm share 0.2-0.7 Hz")
    axes[2].plot(t, result["a"], color="black", lw=0.9, label="rep activity used")
    axes[2].axhline(ss.CLEAR_AT, color="#c05621", ls="--", lw=0.8)
    axes[2].legend(loc="upper right", fontsize=7)
    axes[2].set_xlabel("seconds from first sample")
    for x in axes[1:]:
        for a, b in true:
            x.axvspan(a, b, color="#2b6cb0", alpha=0.10)
    low = sum(c["confidence"] == "low" for c in result["conf"])
    axes[0].set_title(f"MM-Fit {workout}, left-wrist watch: true sets (blue, top row) vs detected "
                      f"(green = high, orange = low confidence; {low} of {len(true)} low)", pad=30)
    fig.savefig(path, dpi=80, bbox_inches="tight")
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser(description="Plateau set finder on MM-Fit, scored against the true sets.")
    parser.add_argument("workouts", nargs="+")
    parser.add_argument("--wrist", choices=["l", "r"], default="l")
    parser.add_argument("--plot", help="workout to plot")
    parser.add_argument("--out", default=str(Path(__file__).resolve().parents[2] / "data" / "external" / "mmfit-results"))
    args = parser.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    print("Fixed setting for all workouts (segment_session.py defaults):")
    print(f"  rep band {ss.REP_BAND} Hz, step band {ss.STEP_BAND} Hz, window {ss.WINDOW_S} s, features at {ss.FS} Hz")
    print(f"  set = reps x {ss.SECONDS_PER_REP} s, max {ss.MAX_SET_S} s; rest {ss.REST_S} s within an exercise")
    print(f"  plateau cuts {ss.THRESHOLDS}, clear at {ss.CLEAR_AT}, swing full at {ss.GRAV_FULL} g, {ss.DEFAULTS}")
    print(f"  match IoU >= {MATCH_IOU}; gravity low-pass {mm.GRAVITY_WINDOW_S} s; wrist {args.wrist}\n")

    all_rows, totals = [], {"true": 0, "found": 0, "extra": 0}
    for w in args.workouts:
        df, extra, info, f, result, true, plan = run(w, args.wrist)
        all_rows.append(df)
        n, k = len(df), int(df["matched"].sum())
        totals["true"] += n
        totals["found"] += k
        totals["extra"] += extra
        low = int((df["conf"] == "low").sum())
        print(f"{w}: {info['duration_s'] / 60:.1f} min at {info['rate_hz']:.0f} Hz, |acc| {info['acc_norm_g']:.2f} g, "
              f"{info['gaps_over_1s']} gaps > 1 s (max {info['max_gap_s']:.2f} s)")
        print(f"   true sets {n}: found {k}, missed {n - k}, extra {extra}; low confidence {low} of {n}; "
              f"start error {df['start_err'].mean():.1f} s, end error {df['end_err'].mean():.1f} s (matched only)")
        print(f"   true set length {df['true_dur'].median():.0f} s median; rest between true sets "
              f"{np.median(np.diff(df['true_start'])[:] - df['true_dur'].to_numpy()[:-1]):.0f} s median")
        if args.plot == w:
            plot(out / f"{w}_true_vs_detected.png", w, f, result, true, plan)

    df = pd.concat(all_rows, ignore_index=True)
    df.to_csv(out / "results.csv", index=False, float_format="%.2f")
    n, k = totals["true"], totals["found"]
    print(f"\nAll: true {n}, found {k} ({k / n:.0%}), missed {n - k}, extra {totals['extra']}; "
          f"start error {df['start_err'].mean():.1f} s, end error {df['end_err'].mean():.1f} s (matched only); "
          f"low confidence {(df['conf'] == 'low').sum()} of {n}")
    print("\nPer exercise (all workouts):")
    g = df.groupby("exercise").agg(sets=("set", "size"), found=("matched", "sum"),
                                   start_err=("start_err", "mean"), end_err=("end_err", "mean"),
                                   iou=("iou", "mean"), reps=("reps", "median"), true_len=("true_dur", "median"),
                                   low=("conf", lambda c: int((c == "low").sum())))
    print(g.to_string(float_format=lambda x: f"{x:.1f}"))
    print(f"\nWrote {out / 'results.csv'}" + (f" and {out / (args.plot + '_true_vs_detected.png')}" if args.plot else ""))


if __name__ == "__main__":
    main()
