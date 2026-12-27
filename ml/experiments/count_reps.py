"""Count reps inside the sets marked on the watch (build-order step 3 experiment, no spec).

Baseline from the MM-Fit paper (Morris / RecoFit style): find the repeating rhythm of the set,
then count the peaks. One fixed setting for every set, never tuned per set.

    python count_reps.py data/labeled/<session>

Reads <session>/sets.csv (written by mark_sets.py), <session>/plan.txt (exact reps, a range like 8-10, or ?) and the samples. For each set it tries three
streams of the watch, each 3 axes: gyro (rotationRate), userAcceleration and gravity.
For one stream:
  1. cut the set from the mark times and drop TRIM_S at each end (the pinch and settling);
  2. average to 20 Hz, smooth 0.5 s, subtract the mean;
  3. project the 3 axes on their main direction (PCA), giving one wave;
  4. period = the strongest autocorrelation peak between MIN_PERIOD_S and MAX_PERIOD_S;
  5. reps (peaks) = peaks of the wave at least 0.6 x period apart and above PEAK_MIN_STD standard deviations;
     reps (period) = (trimmed length) / period, rounded.
Prints, per set, the counts, then for the sets with a logged number or range (only '?' is skipped) the share
within +-1 of the logged number or range, and the mean error, per stream. Writes reps.csv and reps_plot.png
in the session folder. The log can be wrong too (ranges, "per hand"), so errors are not all the counter's.
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

import label_session as ls
from load_session import read_samples

TRIM_S = 2.0
# Two fixes added 14 Nov after reading the plots of ONE session (20261114-110625-26f7). They are fitted
# to that session, so the score they give is not a real score until a second marked session confirms it.
# `--baseline` switches both off (end trim = TRIM_S, no relative floor) to reproduce the first result.
TRIM_END_S = 5.0            # fix 1: the end-of-set bump (weight down, letting go) is longer than 2 s
PEAK_REL = 0.4              # fix 2: a peak must reach this share of the median peak height (quiet-stretch wobbles drop out)
RATE_HZ = 20
SMOOTH_S = 0.5
MIN_PERIOD_S = 1.0
MAX_PERIOD_S = 6.0
PEAK_MIN_STD = 0.25
MIN_DISTANCE = 0.6          # of the period
STREAMS = {
    "gyro": ["rotationRateX", "rotationRateY", "rotationRateZ"],
    "uacc": ["userAccelerationX", "userAccelerationY", "userAccelerationZ"],
    "grav": ["gravityX", "gravityY", "gravityZ"],
    # Option A (14 Nov): the hand's up-down movement. userAcceleration projected on the gravity direction,
    # one value per sample. Meant for presses, where the wrist moves straight but barely rotates.
    "vert": ["userAccelerationX", "userAccelerationY", "userAccelerationZ", "gravityX", "gravityY", "gravityZ"],
}


def vertical(cols):
    """cols: N x 6 (userAcceleration xyz, gravity xyz). Returns N x 1: acceleration along gravity, in g."""
    acc, grav = cols[:, :3], cols[:, 3:]
    norm = np.linalg.norm(grav, axis=1, keepdims=True)
    norm[norm == 0] = 1.0
    return np.sum(acc * grav / norm, axis=1, keepdims=True)


def to_wave(xyz, sample_rate_hz):
    """xyz: N x 3 at sample_rate_hz. Returns (wave at RATE_HZ, one value per sample), main-direction projection."""
    step = max(1, int(round(sample_rate_hz / RATE_HZ)))
    n = (len(xyz) // step) * step
    if n < step * 4:
        return np.array([])
    axes = xyz.shape[1]
    binned = xyz[:n].reshape(-1, step, axes).mean(axis=1)
    k = max(1, int(round(SMOOTH_S * RATE_HZ)))
    kernel = np.ones(k) / k
    smooth = np.column_stack([np.convolve(binned[:, i], kernel, mode="same") for i in range(axes)])
    smooth = smooth - smooth.mean(axis=0)
    _, _, vt = np.linalg.svd(smooth, full_matrices=False)
    return smooth @ vt[0]


def find_period(wave):
    """Strongest autocorrelation peak in MIN_PERIOD_S..MAX_PERIOD_S. Returns (period in s, strength 0..1) or (None, 0)."""
    n = len(wave)
    lo, hi = int(MIN_PERIOD_S * RATE_HZ), min(int(MAX_PERIOD_S * RATE_HZ), n // 2)
    if hi <= lo + 2 or wave.std() == 0:
        return None, 0.0
    w = wave - wave.mean()
    acf = np.correlate(w, w, mode="full")[n - 1:]
    acf = acf / acf[0]
    best, best_val = None, 0.0
    for lag in range(lo + 1, hi):
        if acf[lag] > acf[lag - 1] and acf[lag] >= acf[lag + 1] and acf[lag] > best_val:
            best, best_val = lag, float(acf[lag])
    return (best / RATE_HZ if best else None), best_val


def count_peaks(wave, period_s):
    """Peaks above PEAK_MIN_STD x std and at least MIN_DISTANCE x period apart; the highest ones win."""
    if period_s is None or len(wave) < 3:
        return 0, []
    floor = PEAK_MIN_STD * wave.std()
    cand = [i for i in range(1, len(wave) - 1) if wave[i] > wave[i - 1] and wave[i] >= wave[i + 1] and wave[i] > floor]
    gap = MIN_DISTANCE * period_s * RATE_HZ
    chosen = []
    for i in sorted(cand, key=lambda j: -wave[j]):
        if all(abs(i - j) >= gap for j in chosen):
            chosen.append(i)
    if PEAK_REL > 0 and len(chosen) >= 3:
        typical = float(np.median([wave[i] for i in chosen]))
        chosen = [i for i in chosen if wave[i] >= PEAK_REL * typical]
    return len(chosen), sorted(chosen)


def count_set(seg, stream, sample_rate_hz):
    """seg: samples DataFrame of one set (already trimmed). Returns dict(peaks, by_period, period_s, strength, wave, idx)."""
    cols = seg[STREAMS[stream]].to_numpy()
    wave = to_wave(vertical(cols) if stream == "vert" else cols, sample_rate_hz)
    period, strength = find_period(wave) if len(wave) else (None, 0.0)
    if period is None:
        return {"peaks": 0, "by_period": 0, "period_s": None, "strength": 0.0, "wave": wave, "idx": []}
    n, idx = count_peaks(wave, period)
    return {"peaks": n, "by_period": int(round(len(wave) / RATE_HZ / period)), "period_s": period,
            "strength": strength, "wave": wave, "idx": idx}


def run(folder):
    folder = Path(folder)
    samples = read_samples(folder)
    sets = pd.read_csv(folder / "sets.csv")
    plan = ls.parse_plan(folder / "plan.txt") if (folder / "plan.txt").exists() else []
    t = samples["timestamp"].to_numpy()
    rate = len(t) / (t[-1] - t[0])
    rows, detail = [], {}
    for k, r in enumerate(sets.itertuples()):
        m = (t >= r.start + TRIM_S) & (t <= r.end - TRIM_END_S)
        seg = samples[m]
        p = plan[k] if k < len(plan) else {"low": r.reps, "high": r.reps, "text": "?" if pd.isna(r.reps) else str(int(r.reps))}
        row = {"set": r.setIndex, "exercise": r.exercise, "logged": p["text"], "low": p["low"], "high": p["high"],
               "length_s": round(r.end - r.start, 1)}
        for s in STREAMS:
            res = count_set(seg, s, rate)
            row[f"{s}_peaks"], row[f"{s}_period"] = res["peaks"], res["by_period"]
            row[f"{s}_T"] = None if res["period_s"] is None else round(res["period_s"], 2)
            row[f"{s}_strength"] = round(res["strength"], 2)
            detail[(r.setIndex, s)] = res
        rows.append(row)
    return pd.DataFrame(rows), detail


def score(df, column):
    """Error = 0 inside the logged range (or at the logged number), otherwise the distance to its nearest end.
    Sets with no number ('?') are skipped. Returns (sets scored, share with error <= 1, mean error)."""
    known = df[df["low"].notna()]
    err = np.maximum(np.maximum(known["low"] - known[column], known[column] - known["high"]), 0)
    return len(known), float((err <= 1).mean()) if len(known) else float("nan"), float(err.mean()) if len(known) else float("nan")


def plot(folder, df, detail, stream):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    rows = df.to_dict("records")
    cols = 3
    fig, axes = plt.subplots((len(rows) + cols - 1) // cols, cols, figsize=(18, 2.6 * ((len(rows) + cols - 1) // cols)))
    for ax, row in zip(axes.flat, rows):
        res = detail[(row["set"], stream)]
        wave = res["wave"]
        ax.plot(np.arange(len(wave)) / RATE_HZ, wave, lw=0.8, color="#2b6cb0")
        ax.plot(np.array(res["idx"]) / RATE_HZ, [wave[i] for i in res["idx"]], "o", color="#c05621", ms=4)
        logged = row["logged"]
        ax.set_title(f"set {row['set']} {row['exercise']}: logged {logged}, counted {res['peaks']}", fontsize=8)
        ax.tick_params(labelsize=7)
    for ax in list(axes.flat)[len(rows):]:
        ax.axis("off")
    fig.suptitle(f"{Path(folder).name}: peaks found on the {stream} stream (main direction)", fontsize=10)
    fig.tight_layout()
    out = Path(folder) / f"reps_plot_{stream}.png"
    fig.savefig(out, dpi=100)
    plt.close(fig)
    return out


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("folder")
    p.add_argument("--plot", choices=list(STREAMS), default="gyro", help="stream to draw (default gyro)")
    p.add_argument("--baseline", action="store_true", help="switch off the 14 Nov fixes (first result)")
    args = p.parse_args()
    if args.baseline:
        global TRIM_END_S, PEAK_REL
        TRIM_END_S, PEAK_REL = TRIM_S, 0.0
    folder = Path(args.folder)
    if not (folder / "sets.csv").exists():
        sys.exit(f"No sets.csv in {folder}. Run mark_sets.py first.")
    df, detail = run(folder)
    print(f"Settings: trim {TRIM_S} s at the start, {TRIM_END_S} s at the end, relative peak floor {PEAK_REL}, {RATE_HZ} Hz, smooth {SMOOTH_S} s, period {MIN_PERIOD_S} to {MAX_PERIOD_S} s, "
          f"peak floor {PEAK_MIN_STD} std, min distance {MIN_DISTANCE} x period\n")
    show = ["set", "exercise", "logged", "length_s"] + [f"{s}_{k}" for s in STREAMS for k in ("peaks", "period")]
    print(df[show].to_string(index=False))
    print()
    for s in STREAMS:
        for kind in ("peaks", "period"):
            n, within, mae = score(df, f"{s}_{kind}")
            print(f"{s:5s} by {kind:6s}: {n} sets with a logged count, within +-1: {within:.0%}, mean abs error {mae:.1f}")
    df.to_csv(folder / "reps.csv", index=False)
    print(f"\nWrote {folder / 'reps.csv'} and {plot(folder, df, detail, args.plot)}")


if __name__ == "__main__":
    main()
