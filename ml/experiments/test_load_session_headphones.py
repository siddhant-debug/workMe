"""Checks for the headphones.csv part of load_session.py (decision 0011), on synthetic sessions.

    python test_load_session_headphones.py
"""
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import pandas as pd

import load_session as ls

failures = 0


def check(ok, message):
    global failures
    print(("PASS  " if ok else "FAIL  ") + message)
    if not ok:
        failures += 1


MOTION = ["gravityX", "gravityY", "gravityZ", "userAccelerationX", "userAccelerationY", "userAccelerationZ",
          "rotationRateX", "rotationRateY", "rotationRateZ", "attitudeX", "attitudeY", "attitudeZ", "attitudeW"]
HEADER = ["timestamp", "uptime"] + MOTION + ["location"]


def head_frame(rate=25.0, seconds=60.0, start=1000.0, delay=0.02, gap=None):
    t = start + np.arange(int(rate * seconds)) / rate
    if gap:
        t = t[(t < gap[0]) | (t > gap[1])]
    df = pd.DataFrame(0.0, index=range(len(t)), columns=HEADER)
    df["timestamp"] = t
    df["uptime"] = t + delay + np.random.default_rng(1).uniform(0, 0.004, len(t))
    df["location"] = "left"
    return df


def session(folder, head=None, header_only=False, wrist_rate=100.0, seconds=60.0, start=1000.0):
    folder.mkdir(parents=True)
    t = start + np.arange(int(wrist_rate * seconds)) / wrist_rate
    pd.DataFrame({"timestamp": t, "gravityX": 0.0}).to_csv(folder / "samples.csv", index=False)
    (folder / "header.json").write_text("{}")
    (folder / "sets.csv").write_text("setIndex,start,end,exercise,reps\n")
    if head is not None:
        head.to_csv(folder / "headphones.csv", index=False)
    elif header_only:
        (folder / "headphones.csv").write_text(",".join(HEADER) + "\n")


with tempfile.TemporaryDirectory() as tmp:
    tmp = Path(tmp)

    # full file: 25 Hz for the whole 60 s
    session(tmp / "full", head=head_frame())
    samples = ls.read_samples(tmp / "full")
    rep = ls.headphones_report(ls.read_headphones(tmp / "full"), samples)
    check(rep is not None and rep["rows"] == 1500, f"rows read: {rep and rep['rows']}")
    check(abs(rep["rate_hz"] - 25.0) < 0.5, f"rate about 25 Hz: {rep['rate_hz']:.1f}")
    check(rep["gap_count"] == 0 and rep["longest_gap"] < 0.05, "no gaps")
    check(rep["share_of_session"] is not None and rep["share_of_session"] > 0.95, f"covers the whole session: {rep['share_of_session']:.2f}")
    check(abs(rep["delay_median"] - 0.022) < 0.005 and rep["delay_spread"] < 0.01, f"arrival delay about 22 ms: {rep['delay_median'] * 1000:.1f} ms")
    check(rep["locations"] == ["left"], "sensor location reported")

    # a 10 s hole (AirPods out of range): flagged, share drops
    session(tmp / "gap", head=head_frame(gap=(1020.0, 1030.0)))
    rep = ls.headphones_report(ls.read_headphones(tmp / "gap"), ls.read_samples(tmp / "gap"))
    check(rep["gap_count"] == 1 and rep["longest_gap"] > 9.5, f"a 10 s gap is found: {rep['longest_gap']:.1f} s")
    check(rep["share_of_session"] < 0.9, f"coverage share drops: {rep['share_of_session']:.2f}")

    # header only: no rows, no report, no crash
    session(tmp / "empty", header_only=True)
    head = ls.read_headphones(tmp / "empty")
    check(len(head) == 0 and ls.headphones_report(head, ls.read_samples(tmp / "empty")) is None, "header-only file gives no report")

    # absent: older build
    session(tmp / "old")
    check(len(ls.read_headphones(tmp / "old")) == 0 and ls.headphones_report(ls.read_headphones(tmp / "old"), ls.read_samples(tmp / "old")) is None,
          "no headphones.csv gives an empty frame and no report")

    # the command line prints the right line for each case
    here = Path(__file__).parent
    def run(name):
        return subprocess.run([sys.executable, "-I", str(here / "load_session.py"), str(tmp / name)],
                              capture_output=True, text=True, cwd=here).stdout
    check("Headphones: 1500 rows" in run("full"), "load_session.py prints the head motion line")
    check("header only (no AirPods" in run("empty"), "load_session.py says header only")
    check("no headphones.csv: recorded by an older build" in run("old"), "load_session.py says older build")

print("\nALL PASSED" if failures == 0 else f"\n{failures} FAILED")
sys.exit(0 if failures == 0 else 1)
