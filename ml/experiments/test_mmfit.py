"""Checks for mmfit_loader.py and mmfit_plateau.py on small synthetic arrays (no dataset needed).

Run: python test_mmfit.py
"""
import tempfile
from pathlib import Path

import numpy as np

import mmfit_loader as mm
import mmfit_plateau as mp

failures = 0


def check(name, ok):
    global failures
    print(("ok   " if ok else "FAIL ") + name)
    if not ok:
        failures += 1


def fake_arrays(n=1000, rate=100.0):
    """Watch lying flat, face up, still: Android acc = (0, 0, +9.80665); slow spin about z."""
    t_ms = np.arange(n) / rate * 1000.0
    frames = np.floor(t_ms / 1000.0 * mm.CAMERA_FPS)
    acc = np.column_stack([frames, t_ms, np.zeros(n), np.zeros(n), np.full(n, mm.G)])
    gyr = np.column_stack([frames, t_ms + 3.0, np.zeros(n), np.zeros(n), np.full(n, 0.5)])
    return acc, gyr


acc, gyr = fake_arrays()
df, frames = mm.to_samples(acc, gyr)
check("columns are the Recorder samples.csv columns", list(df.columns) == mm.COLUMNS)
check("timestamp in seconds", abs(df["timestamp"].iloc[-1] - 9.99) < 1e-9)
check("gravity z = -1 g when flat face up (Core Motion sign)", np.allclose(df["gravityZ"], -1.0))
check("gravity x, y = 0", np.allclose(df[["gravityX", "gravityY"]], 0.0))
check("user acceleration = 0 when still", np.allclose(df[["userAccelerationX", "userAccelerationY", "userAccelerationZ"]], 0.0))
check("rotation rate kept in rad/s, same sign", np.allclose(df["rotationRateZ"], 0.5))
check("attitude is NaN (not in MM-Fit)", df[["attitudeX", "attitudeY", "attitudeZ", "attitudeW"]].isna().all().all())
check("frame column returned row for row", len(frames) == len(df))

# a 2 Hz shake on x: shows up in user acceleration, not in gravity (1 s low-pass)
acc2 = acc.copy()
acc2[:, 2] = 2.0 * np.sin(2 * np.pi * 2.0 * acc[:, 1] / 1000.0)
df2, _ = mm.to_samples(acc2, gyr)
mid = slice(200, 800)
check("2 Hz shake goes to user acceleration", np.std(df2["userAccelerationX"][mid]) > 0.1)
check("2 Hz shake mostly not in gravity", np.std(df2["gravityX"][mid]) < 0.02)
check("acc sign flipped and scaled to g", np.isclose(np.std(df2["userAccelerationX"][mid] + df2["gravityX"][mid]),
                                                    np.std(acc2[mid, 2] / mm.G)))

# repeated timestamps are dropped, out-of-order rows sorted
acc3 = np.vstack([acc[:5], acc[4:5], acc[5:10]])[::-1]
df3, _ = mm.to_samples(acc3, gyr)
check("repeated timestamp dropped and rows sorted", len(df3) == 10 and np.all(np.diff(df3["timestamp"]) > 0))

# frame -> time
t = np.arange(100) / 10.0
fr = np.arange(100) * 3.0
check("frame_to_time interpolates", np.allclose(mm.frame_to_time(fr, t, np.array([0.0, 30.0, 45.0])), [0.0, 1.0, 1.5]))

# labels file
with tempfile.TemporaryDirectory() as d:
    w = Path(d) / "w99"
    w.mkdir()
    (w / "w99_labels.csv").write_text("300,600,10,squats\n30,200,8, bicep_curls\n")
    lab = mm.read_labels("w99", root=d)
    check("labels sorted by start frame", list(lab["start_frame"]) == [30, 300])
    check("exercise names stripped", list(lab["exercise"]) == ["bicep_curls", "squats"])
    np.save(w / "w99_sw_l_acc.npy", acc)
    np.save(w / "w99_sw_l_gyr.npy", gyr)
    s, sets, info = mm.load_workout("w99", "l", root=d)
    check("set times on the samples clock", np.allclose(sets["start"], [1.0, 10.0], atol=0.05))
    check("plan from labels", mm.plan_from_sets(sets) == [{"exercise": "bicep_curls", "reps": 8}, {"exercise": "squats", "reps": 10}])
    check("info: rate about 100 Hz", abs(info["rate_hz"] - 100) < 1e-6)
    check("info: |acc| about 1 g", abs(info["acc_norm_g"] - 1) < 1e-9)

# scoring
check("iou of identical spans", mp.iou((0, 10), (0, 10)) == 1.0)
check("iou of half overlap", abs(mp.iou((0, 10), (5, 15)) - 5 / 15) < 1e-12)
check("iou of disjoint spans", mp.iou((0, 10), (20, 30)) == 0.0)
m = mp.match([(0, 10), (100, 120), (200, 230)], [(1, 11), (205, 228), (300, 320)])
check("match: two found, one missed, one extra", [(i, j) for i, j, _ in m] == [(0, 0), (2, 1)])
m = mp.match([(0, 10), (12, 22)], [(0, 21)])
check("match is one to one", len(m) == 1)

print(f"\n{'All checks passed' if failures == 0 else f'{failures} FAILED'}")
raise SystemExit(1 if failures else 0)
