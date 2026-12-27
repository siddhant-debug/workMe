"""Basic checks for mark_sets.py (decision 0010) and '?' reps in plan.txt. Run: python test_mark_sets.py"""
import hashlib
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import pandas as pd

import label_session as ls
import mark_sets as ms

failures = 0
HERE = Path(__file__).parent


def check(ok, message):
    global failures
    print(("PASS  " if ok else "FAIL  ") + message)
    if not ok:
        failures += 1


def plan_from(text):
    with tempfile.TemporaryDirectory() as d:
        p = Path(d) / "plan.txt"
        p.write_text(text)
        return ls.parse_plan(p)


# ---- '?' in plan.txt ----
sets = plan_from("dips 10,?,8\n")
check([s["reps"] for s in sets] == [10, None, 8], "'?' gives unknown reps (None), never a number")
check(sets[1]["text"] == "?", "'?' keeps its text")
check(len(plan_from("rope 12, ?, 10")) == 3, "spaces around '?' are fine")
ranged = plan_from("press 8-10,7,?\n")
check([(s["reps"], s["low"], s["high"]) for s in ranged] == [(None, 8, 10), (7, 7, 7), (None, None, None)],
      "a range keeps its low and high, an exact number both, '?' neither")
check(ranged[0]["text"] == "8-10", "a range keeps its text for the plot")

# ---- check_marks (first = 100 s, last = 700 s) ----
plan = plan_from("dips 10,8\n")
good = [(110.0, 140.0), (200.0, 230.0)]
check(ms.check_marks(good, plan, 100.0, 700.0) == [], "matching marks give no problems")
check(any("No set marks" in m for m in ms.check_marks([], plan, 100.0, 700.0)), "no marks is a problem")
open_set = ms.check_marks([(110.0, 140.0), (200.0, None)], plan, 100.0, 700.0)
check(len(open_set) == 1 and "set 2 has no end" in open_set[0], "an open set is named")
check(any("before it starts" in m for m in ms.check_marks([(110.0, 105.0), (200.0, 230.0)], plan, 100.0, 700.0)),
      "end before start is a problem")
check(any("overlaps" in m or "before set 1 ends" in m for m in ms.check_marks([(110.0, 160.0), (150.0, 230.0)], plan, 100.0, 700.0)),
      "overlapping sets are a problem")
check(any("outside the recorded data" in m for m in ms.check_marks([(50.0, 140.0), (200.0, 230.0)], plan, 100.0, 700.0)),
      "a mark before the first sample is a problem")
check(any("outside the recorded data" in m for m in ms.check_marks([(110.0, 140.0), (200.0, 800.0)], plan, 100.0, 700.0)),
      "a mark after the last sample is a problem")
mismatch = ms.check_marks(good + [(300.0, 330.0)], plan, 100.0, 700.0)
check(mismatch == ["3 marked sets but plan.txt has 2"], "a count mismatch is reported with both numbers")
table = ms.side_by_side(good + [(300.0, 330.0)], plan, 100.0)
check("dips 10" in table and table.strip().endswith("-"), "side by side shows the extra mark against '-'")

# ---- build_rows ----
rows = ms.build_rows(good, plan_from("dips 10,?\n"))
check(list(rows.columns) == ms.COLUMNS, "rows have the Recorder sets.csv columns")
check(rows["reps"].iloc[0] == 10 and pd.isna(rows["reps"].iloc[1]), "unknown reps stay empty")

# ---- end to end on a synthetic raw folder ----
def tree_hash(folder):
    h = hashlib.sha256()
    for p in sorted(Path(folder).rglob("*")):
        if p.is_file():
            h.update(p.name.encode() + p.read_bytes())
    return h.hexdigest()


def make_raw(root, marks_text, plan_text):
    raw = root / "raw" / "20261113-000000-test"
    raw.mkdir(parents=True)
    t = np.arange(0, 400, 0.05) + 5000.0
    rng = np.random.default_rng(1)
    cols = ["timestamp", "gravityX", "gravityY", "gravityZ", "userAccelerationX", "userAccelerationY",
            "userAccelerationZ", "rotationRateX", "rotationRateY", "rotationRateZ",
            "attitudeX", "attitudeY", "attitudeZ", "attitudeW"]
    data = rng.normal(0, 0.05, (len(t), 14))
    data[:, 0] = t
    pd.DataFrame(data, columns=cols).to_csv(raw / "samples.csv", index=False, float_format="%.6f")
    (raw / "header.json").write_text("{}")
    (raw / "sets.csv").write_text("setIndex,start,end,exercise,reps\n" + marks_text)
    (raw / "plan.txt").write_text(plan_text)
    return raw


def run(raw):
    return subprocess.run([sys.executable, str(HERE / "mark_sets.py"), str(raw)], capture_output=True, text=True, cwd=HERE)


with tempfile.TemporaryDirectory() as d:
    root = Path(d)
    raw = make_raw(root, "1,5100.000000,5130.000000,,\n2,5200.000000,5240.000000,,\n3,5300.000000,5330.000000,,\n",
                   "dips 10,?\nrope extension 12\n")
    before = tree_hash(raw)
    result = run(raw)
    out = root / "labeled" / raw.name
    check(result.returncode == 0, f"matching marks run cleanly ({result.stderr.strip()[:80]})")
    check(tree_hash(raw) == before, "the raw folder is unchanged")
    filled = pd.read_csv(out / "sets.csv")
    check(list(filled["exercise"]) == ["dips", "dips", "rope extension"], "exercises are filled in plan order")
    check(filled["reps"].iloc[0] == 10 and pd.isna(filled["reps"].iloc[1]) and filled["reps"].iloc[2] == 12,
          "reps are filled from the plan, '?' stays empty")
    check(abs(filled["start"].iloc[0] - 5100.0) < 1e-6 and abs(filled["end"].iloc[2] - 5330.0) < 1e-6,
          "times are the watch's, unchanged")
    check("10.000" not in (out / "sets.csv").read_text().split("\n")[1].split(",")[4], "reps are written as whole numbers")
    check((out / "marks_plot.png").exists(), "a plot is written")

with tempfile.TemporaryDirectory() as d:
    root = Path(d)
    raw = make_raw(root, "1,5100.000000,5130.000000,,\n2,5200.000000,5240.000000,,\n", "dips 10,8,6\n")
    result = run(raw)
    check(result.returncode != 0 and "2 marked sets but plan.txt has 3" in result.stdout, "a count mismatch stops and says why")
    check("Nothing written" in result.stderr, "it says nothing was written")
    check(not (root / "labeled" / raw.name / "marks_plot.png").exists(), "no plot on a mismatch")
    written = pd.read_csv(root / "labeled" / raw.name / "sets.csv")
    check(written["exercise"].isna().all(), "labeled sets.csv still has no exercises after a mismatch")

with tempfile.TemporaryDirectory() as d:
    raw = make_raw(Path(d), "1,5100.000000,,,\n", "dips 10\n")
    result = run(raw)
    check(result.returncode != 0 and "set 1 has no end" in result.stdout, "an open set stops the script")

with tempfile.TemporaryDirectory() as d:
    root = Path(d)
    raw = make_raw(root, "1,5100.000000,5130.000000,,\n", "dipz 10\n")
    result = run(raw)
    check(result.returncode != 0 and "dipz" in result.stderr and "exercises.csv" in result.stderr,
          "a name not in exercises.csv stops the script and names it")
    written = pd.read_csv(root / "labeled" / raw.name / "sets.csv")
    check(written["exercise"].isna().all(), "nothing is filled in for an unknown name")

print("\nALL PASSED" if failures == 0 else f"\n{failures} FAILED")
raise SystemExit(1 if failures else 0)
