"""Basic checks for count_reps.py on synthetic sets. Run: python test_count_reps.py"""
import numpy as np
import pandas as pd

import count_reps as cr

failures = 0


def check(ok, message):
    global failures
    print(("PASS  " if ok else "FAIL  ") + message)
    if not ok:
        failures += 1


RATE = 200.0
rng = np.random.default_rng(0)


def make_set(reps, period_s, noise=0.05, lead_s=2.0):
    """A set of `reps` swings: a sine of period_s on one axis, lead_s of quiet at each end (the trimmed part)."""
    n_move = int(reps * period_s * RATE)
    n_quiet = int(lead_s * RATE)
    t = np.arange(n_move) / RATE
    swing = np.sin(2 * np.pi * t / period_s)
    cols = np.zeros((n_quiet + n_move + n_quiet, 3))
    cols[n_quiet:n_quiet + n_move, 0] = swing
    cols[:, 1] = 0.3 * cols[:, 0]
    cols += rng.normal(0, noise, cols.shape)
    df = pd.DataFrame(cols, columns=cr.STREAMS["gyro"])
    for s in ("uacc", "grav"):
        for name in cr.STREAMS[s]:
            df[name] = 0.0
    return df


for reps, period in [(10, 3.0), (15, 2.0), (6, 4.0), (8, 2.5)]:
    seg = make_set(reps, period)
    res = cr.count_set(seg, "gyro", RATE)
    check(abs(res["peaks"] - reps) <= 1, f"{reps} swings of {period} s counted by peaks: {res['peaks']}")
    check(res["period_s"] is not None and abs(res["period_s"] - period) < 0.3, f"period {period} s found: {res['period_s']}")

flat = make_set(0, 3.0)
check(cr.count_set(flat, "gyro", RATE)["peaks"] <= 1 or cr.count_set(flat, "gyro", RATE)["strength"] < 0.5,
      "a still set gives no strong rhythm")
check(len(cr.to_wave(np.zeros((5, 3)), RATE)) == 0, "a very short piece gives an empty wave")
check(cr.find_period(np.zeros(200))[0] is None, "a flat wave has no period")

df = pd.DataFrame({"low": [10, 8, np.nan, 8], "high": [10, 8, np.nan, 10], "gyro_peaks": [10, 10, 5, 9]})
n, within, mae = cr.score(df, "gyro_peaks")
check(n == 3 and abs(within - 2 / 3) < 1e-9 and abs(mae - 2 / 3) < 1e-9,
      "score skips '?', counts inside a range as right, and measures a miss from the nearest end")

print("\nALL PASSED" if failures == 0 else f"\n{failures} FAILED")
raise SystemExit(1 if failures else 0)
