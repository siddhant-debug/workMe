"""Load one MM-Fit workout's smartwatch data and labels in the columns and units of a Recorder samples.csv.

Usage:
    python mmfit_loader.py w01            # prints a summary of the converted session
    python mmfit_loader.py w01 --wrist r  # the right-wrist watch instead of the left

Exploration script (ml/experiments). The dataset lives in data/external/mmfit/ (see its README).
The downloaded files are only read.

What MM-Fit gives (TicWatch Pro, Wear OS, about 100 Hz):
    wNN_sw_<l|r>_acc.npy  (frame, timestamp ms, x, y, z)  raw accelerometer, m/s^2, gravity included
    wNN_sw_<l|r>_gyr.npy  (frame, timestamp ms, x, y, z)  gyroscope, rad/s
    wNN_labels.csv        start frame, end frame, reps, exercise (one row per set)
Frames are the left RGB-D camera's frames (30 fps); every sensor row carries the frame it is synced to.

What a Recorder samples.csv has (Sample spec): timestamp (s), gravity xyz (g), userAcceleration xyz (g),
rotationRate xyz (rad/s), attitude xyzw. Core Motion splits gravity from user acceleration with sensor
fusion. MM-Fit has no such split, so here:
    accel_g   = -acc / 9.80665            Android reports +g upward at rest, Core Motion -g (sign flip)
    gravity   = low-pass of accel_g (centred mean over GRAVITY_WINDOW_S), an estimate, not Core Motion's
    userAccel = accel_g - gravity
    rotation  = gyr (rad/s; Android and Apple both use the right-hand rule, so no sign change)
    attitude  = not available (NaN)
The device axes are kept as they are. Android's x/y/z on a TicWatch on the wrist need not match an Apple
Watch's x/y/z on the wrist (see "What cannot be matched" in data/external/mmfit/README.md).
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[2] / "data" / "external" / "mmfit" / "mm-fit"
G = 9.80665
GRAVITY_WINDOW_S = 1.0
CAMERA_FPS = 30.0
COLUMNS = ["timestamp", "gravityX", "gravityY", "gravityZ",
           "userAccelerationX", "userAccelerationY", "userAccelerationZ",
           "rotationRateX", "rotationRateY", "rotationRateZ",
           "attitudeX", "attitudeY", "attitudeZ", "attitudeW"]
# The names in MM-Fit's labels file, as they appear there.
EXERCISES = ["squats", "pushups", "dumbbell_shoulder_press", "lunges", "dumbbell_rows", "situps",
             "tricep_extensions", "bicep_curls", "lateral_shoulder_raises", "jumping_jacks"]


def _load_npy(path):
    return np.load(path, allow_pickle=False)


def read_labels(workout, root=ROOT):
    """One row per set: start_frame, end_frame, reps, exercise (in the file's order)."""
    path = Path(root) / workout / f"{workout}_labels.csv"
    df = pd.read_csv(path, header=None, names=["start_frame", "end_frame", "reps", "exercise"])
    df["exercise"] = df["exercise"].str.strip()
    return df.sort_values("start_frame").reset_index(drop=True)


def frame_to_time(frames, timestamp_s, query):
    """Sensor time (s) at the given camera frames, by interpolating the sensor's own frame column."""
    order = np.argsort(frames, kind="stable")
    return np.interp(query, frames[order], timestamp_s[order])


def to_samples(acc, gyr, gravity_window_s=GRAVITY_WINDOW_S):
    """MM-Fit acc and gyr arrays (frame, ms, x, y, z) -> DataFrame with Recorder samples.csv columns.

    The gyroscope is put on the accelerometer's timestamps by linear interpolation.
    Also returns the frame column (on the same rows) for mapping labels.
    """
    acc = acc[np.argsort(acc[:, 1], kind="stable")]
    gyr = gyr[np.argsort(gyr[:, 1], kind="stable")]
    t = acc[:, 1] / 1000.0
    keep = np.concatenate([[True], np.diff(t) > 0])  # drop repeated timestamps
    acc, t = acc[keep], t[keep]
    a = -acc[:, 2:5] / G
    rate = 1.0 / np.median(np.diff(t))
    win = max(1, int(round(gravity_window_s * rate)))
    grav = pd.DataFrame(a).rolling(win, center=True, min_periods=1).mean().to_numpy()
    user = a - grav
    tg = gyr[:, 1] / 1000.0
    rot = np.stack([np.interp(t, tg, gyr[:, 2 + i]) for i in range(3)], axis=1)
    nan = np.full(len(t), np.nan)
    df = pd.DataFrame({"timestamp": t,
                       "gravityX": grav[:, 0], "gravityY": grav[:, 1], "gravityZ": grav[:, 2],
                       "userAccelerationX": user[:, 0], "userAccelerationY": user[:, 1], "userAccelerationZ": user[:, 2],
                       "rotationRateX": rot[:, 0], "rotationRateY": rot[:, 1], "rotationRateZ": rot[:, 2],
                       "attitudeX": nan, "attitudeY": nan, "attitudeZ": nan, "attitudeW": nan})
    return df[COLUMNS], acc[:, 0]


def load_workout(workout, wrist="l", root=ROOT):
    """-> (samples DataFrame, sets DataFrame, info dict).

    sets: set, exercise, reps, start, end (start/end in seconds on the samples' timestamp clock, like sets.csv).
    """
    folder = Path(root) / workout
    acc = _load_npy(folder / f"{workout}_sw_{wrist}_acc.npy")
    gyr = _load_npy(folder / f"{workout}_sw_{wrist}_gyr.npy")
    samples, frames = to_samples(acc, gyr)
    labels = read_labels(workout, root)
    t = samples["timestamp"].to_numpy()
    start = frame_to_time(frames, t, labels["start_frame"].to_numpy(dtype=float))
    end = frame_to_time(frames, t, labels["end_frame"].to_numpy(dtype=float))
    sets = pd.DataFrame({"set": np.arange(1, len(labels) + 1), "exercise": labels["exercise"],
                         "reps": labels["reps"].astype(int), "start": start, "end": end})
    dt = np.diff(t)
    info = {"workout": workout, "wrist": wrist, "rows": len(samples), "duration_s": float(t[-1] - t[0]),
            "rate_hz": float(1 / np.median(dt)), "gaps_over_1s": int((dt > 1.0).sum()),
            "max_gap_s": float(dt.max()), "acc_norm_g": float(np.median(np.linalg.norm(-acc[:, 2:5] / G, axis=1))),
            "gyr_abs_p99": float(np.percentile(np.abs(gyr[:, 2:5]), 99))}
    return samples, sets, info


def plan_from_sets(sets):
    """The labels as a plan (the same dicts label_session.parse_plan returns): exercise and reps per set, in order."""
    return [{"exercise": e, "reps": int(r)} for e, r in zip(sets["exercise"], sets["reps"])]


def main():
    parser = argparse.ArgumentParser(description="Convert one MM-Fit workout to Recorder columns and print a summary.")
    parser.add_argument("workout", help="e.g. w01")
    parser.add_argument("--wrist", choices=["l", "r"], default="l")
    args = parser.parse_args()
    if not (ROOT / args.workout).exists():
        sys.exit(f"No {ROOT / args.workout}. See data/external/mmfit/README.md.")
    samples, sets, info = load_workout(args.workout, args.wrist)
    for k, v in info.items():
        print(f"{k:14s} {v:.3f}" if isinstance(v, float) else f"{k:14s} {v}")
    t0 = samples["timestamp"].iloc[0]
    print(f"\n{len(sets)} sets:")
    for _, r in sets.iterrows():
        print(f"  {r['set']:2d}  {r['exercise']:26s} {r['reps']:3d} reps  {r['start'] - t0:7.1f}-{r['end'] - t0:7.1f} s"
              f"  ({r['end'] - r['start']:.1f} s)")
    print("\nNot available from MM-Fit: attitude (NaN). Gravity and user acceleration are a low-pass split, "
          "not Core Motion's fusion.")


if __name__ == "__main__":
    main()
