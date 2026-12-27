"""Plot AirPods head motion next to the wrist for each marked set (decision 0011 device test, experiment, no spec).

    python plot_headphones.py data/labeled/<session> [--set N]

Reads <session>/sets.csv (set start and end marks), the wrist samples and headphones.csv. For each set (or only
--set N) it draws two waves from the set start: the head rotation (main direction of the 3 head gyro axes) and the
wrist rotation (main direction of the 3 wrist gyro axes), both through the same steps as count_reps.py. The orange dots
are the peaks count_reps.py would count on each wave, so "one head bob per rep" can be judged by eye.
Writes <session>/headphones_plot.png. Nothing here counts reps for real.
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

import count_reps as cr
from load_session import read_headphones, read_samples

GYRO = ["rotationRateX", "rotationRateY", "rotationRateZ"]


def wave_and_peaks(df, rate_hz):
    """df: one set's rows. The gyro is first put on a uniform cr.RATE_HZ grid (the head runs at about 25 Hz, the wrist at 200 Hz),
    so both waves have the same time axis and count_reps.py's period and peak code applies unchanged."""
    t = df["timestamp"].to_numpy()
    grid = np.arange(t[0], t[-1], 1.0 / cr.RATE_HZ)
    on_grid = np.column_stack([np.interp(grid, t, df[c].to_numpy()) for c in GYRO])
    wave = cr.to_wave(on_grid, cr.RATE_HZ)
    if len(wave) == 0:
        return wave, []
    period, _ = cr.find_period(wave)
    _, idx = cr.count_peaks(wave, period)
    return wave, idx


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("folder")
    p.add_argument("--set", type=int, help="only this set number (setIndex)")
    args = p.parse_args()
    folder = Path(args.folder)
    if not (folder / "sets.csv").exists():
        sys.exit(f"No sets.csv in {folder}. Run mark_sets.py first.")
    head = read_headphones(folder)
    if len(head) < 2:
        sys.exit(f"No head motion rows in {folder / 'headphones.csv'} (older build, or no AirPods were available).")
    samples = read_samples(folder)
    sets = pd.read_csv(folder / "sets.csv")
    if args.set is not None:
        sets = sets[sets["setIndex"] == args.set]
    sets = sets[sets["end"].notna()]
    if sets.empty:
        sys.exit("No closed set to plot.")

    wt = samples["timestamp"].to_numpy()
    wrist_rate = len(wt) / (wt[-1] - wt[0])
    ht = head["timestamp"].to_numpy()
    head_rate = len(ht) / (ht[-1] - ht[0])

    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    n = len(sets)
    fig, axes = plt.subplots(n, 1, figsize=(14, 2.8 * n), squeeze=False)
    for ax, r in zip(axes[:, 0], sets.itertuples()):
        hseg = head[(ht >= r.start) & (ht <= r.end)]
        wseg = samples[(wt >= r.start) & (wt <= r.end)]
        label = f"set {r.setIndex}" + (f" {r.exercise}" if isinstance(r.exercise, str) else "")
        if len(hseg) < 8:
            ax.set_title(f"{label}: no head motion in this set ({len(hseg)} rows)", fontsize=9)
            continue
        hw, hi = wave_and_peaks(hseg, head_rate)
        ww, wi = wave_and_peaks(wseg, wrist_rate)
        ax.plot(np.arange(len(ww)) / cr.RATE_HZ, ww / (np.abs(ww).max() or 1), lw=0.9, color="#718096", label=f"wrist ({len(wi)} peaks)")
        ax.plot(np.arange(len(hw)) / cr.RATE_HZ, hw / (np.abs(hw).max() or 1), lw=1.2, color="#2b6cb0", label=f"head ({len(hi)} peaks)")
        ax.plot(np.array(wi) / cr.RATE_HZ, [ww[i] / (np.abs(ww).max() or 1) for i in wi], "o", color="#a0aec0", ms=3)
        ax.plot(np.array(hi) / cr.RATE_HZ, [hw[i] / (np.abs(hw).max() or 1) for i in hi], "o", color="#c05621", ms=4)
        reps = f", logged {r.reps}" if not pd.isna(getattr(r, "reps", np.nan)) else ""
        ax.set_title(f"{label}{reps}, {r.end - r.start:.0f} s, head {len(hseg)} rows ({len(hseg) / (r.end - r.start):.0f} Hz)", fontsize=9)
        ax.legend(loc="upper right", fontsize=8)
        ax.tick_params(labelsize=7)
    fig.suptitle(f"{folder.name}: head and wrist rotation, each scaled to its own maximum", fontsize=10)
    fig.tight_layout()
    out = folder / "headphones_plot.png"
    fig.savefig(out, dpi=100)
    plt.close(fig)
    print(f"Wrote {out}")


if __name__ == "__main__":
    main()
