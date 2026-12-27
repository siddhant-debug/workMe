"""Checks for benchmark.py on a synthetic labelled session. Run: python test_benchmark.py"""
import tempfile
from pathlib import Path

import numpy as np
import pandas as pd

import benchmark as bm
import count_reps as cr

failures = 0


def check(ok, message):
    global failures
    print(("PASS  " if ok else "FAIL  ") + message)
    if not ok:
        failures += 1


# ---- error against the truth ----
check(bm.error(10, 10, 10) == 0 and bm.error(11, 10, 10) == 1 and bm.error(7, 10, 10) == 3, "error against an exact number")
check(bm.error(9, 8, 10) == 0 and bm.error(12, 8, 10) == 2 and bm.error(6, 8, 10) == 2, "error against a range")

# ---- which truth a set gets ----
plan = [{"exercise": "rows", "low": 10, "high": 10, "text": "10"},
        {"exercise": "rows", "low": 8, "high": 10, "text": "8-10"},
        {"exercise": "rows", "low": None, "high": None, "text": "?"},
        {"exercise": "dips", "low": 12, "high": 12, "text": "12"}]
truth = {1: 11, 3: 9}
t = bm.truth_for_sets(plan, truth)
check(t[0] == ("exact", 11, 11), "a set in truth.csv is exact, and the written count wins over the memory number")
check(t[1] == ("memory", 8, 10), "a set not in truth.csv keeps the memory range")
check(t[2] == ("exact", 9, 9), "a '?' set with a written count is exact")
check(t[3] == ("memory", 12, 12), "a memory number stays memory")
check(bm.truth_for_sets([plan[2]], {})[0] == ("none", None, None), "a '?' set with no written count has no truth")

# ---- truth.csv ----
with tempfile.TemporaryDirectory() as d:
    p = Path(d) / "truth.csv"
    check(bm.read_truth(p) == {}, "no truth.csv means no exact sets")
    p.write_text("setIndex,reps\n1,12\n3,10\n")
    check(bm.read_truth(p) == {1: 12, 3: 10}, "truth.csv is read as set number -> reps")

# ---- methods ----
methods = bm.METHODS
check(len(methods) == 2 * len(cr.STREAMS) * 2, "every stream x (peaks, period) x (current, baseline)")
check(len(set(m["name"] for m in methods)) == len(methods), "method names are unique")


# ---- a whole run on a synthetic session ----
RATE = 200.0


def write_session(folder, reps_list, period_s=3.0):
    """One sine swing per rep on the gyro, quiet between sets. Returns nothing; writes samples.csv, sets.csv, plan.txt."""
    folder.mkdir(parents=True)
    rng = np.random.default_rng(2)
    pieces, marks, t = [], [], 0.0
    quiet = np.zeros(int(20 * RATE))
    for reps in reps_list:
        pieces.append(quiet)
        start = t + len(quiet) / RATE
        lead, tail = np.zeros(int(2.5 * RATE)), np.zeros(int(5.5 * RATE))
        move = np.sin(2 * np.pi * np.arange(int(reps * period_s * RATE)) / RATE / period_s)
        pieces += [lead, move, tail]
        end = start + (len(lead) + len(move) + len(tail)) / RATE
        marks.append((start, end))
        t = end
    pieces.append(quiet)
    wave = np.concatenate(pieces)
    n = len(wave)
    cols = ["gravityX", "gravityY", "gravityZ", "userAccelerationX", "userAccelerationY", "userAccelerationZ",
            "rotationRateX", "rotationRateY", "rotationRateZ", "attitudeX", "attitudeY", "attitudeZ", "attitudeW"]
    df = pd.DataFrame(rng.normal(0, 0.02, (n, len(cols))), columns=cols)
    df["rotationRateX"] += wave
    df["gravityZ"] -= 1.0
    df.insert(0, "timestamp", 1000.0 + np.arange(n) / RATE)
    df.to_csv(folder / "samples.csv", index=False, float_format="%.6f")
    rows = [f"{k},{1000.0 + a:.6f},{1000.0 + b:.6f},rows,{r}" for k, ((a, b), r) in enumerate(zip(marks, reps_list), start=1)]
    (folder / "sets.csv").write_text("setIndex,start,end,exercise,reps\n" + "\n".join(rows) + "\n")
    (folder / "plan.txt").write_text("rows " + ",".join(str(r) for r in reps_list) + "\n")


with tempfile.TemporaryDirectory() as d:
    root = Path(d)
    labeled, results = root / "labeled", root / "results"
    write_session(labeled / "20261120-000000-aaaa", [10, 8])
    (labeled / "20261120-000000-aaaa" / "truth.csv").write_text("setIndex,reps\n1,10\n")
    (labeled / "20261121-000000-bbbb").mkdir(parents=True)   # no sets.csv: skipped, not an error
    (labeled / "README.md").write_text("not a session\n")

    per_set, skipped = bm.run_all(labeled)
    check(skipped == ["20261121-000000-bbbb"], f"a folder without marked sets is skipped and named ({skipped})")
    check(len(per_set) == 2 * len(bm.METHODS), "one row per set and method")
    gp = per_set[(per_set.method == "gyro_peaks") & (per_set.set == 1)].iloc[0]
    check(gp.truth == "exact" and gp.low == 10 and gp.in_scope, "set 1 is exact truth and in scope")
    check(gp.counted == 10, f"gyro peaks counts the clean synthetic set right ({gp.counted})")
    check((per_set[per_set.set == 2].truth == "memory").all(), "set 2 has no written count, so it is memory")

    table = bm.pooled(per_set)
    row = table[(table.method == "gyro_peaks") & (table.group == "exact, in scope")].iloc[0]
    check(row.sets == 1 and row.within1 == 1.0, "pooled exact in-scope score counts only the exact set")
    mem = table[(table.method == "gyro_peaks") & (table.group == "memory, in scope")].iloc[0]
    check(mem.sets == 1, "memory sets are reported in their own group")

    bm.save(table, per_set, results, "first run")
    bm.save(table, per_set, results, "second run")
    hist = pd.read_csv(results / "benchmark_results.csv")
    check(set(hist.label) == {"first run", "second run"}, "each run is appended with its label")
    check(len(hist) == 2 * len(table), "earlier runs are kept")
    check(len(pd.read_csv(results / "benchmark_sets.csv")) == len(per_set), "the per-set file holds only the latest run")
    prev = bm.best_before(hist[hist.label == "first run"], "gyro_peaks")
    check(prev == 1.0, "best earlier exact in-scope score is found per method")
    check(bm.best_before(hist.iloc[0:0], "gyro_peaks") is None, "no earlier run gives None")

print("\nALL PASSED" if failures == 0 else f"\n{failures} FAILED")
raise SystemExit(1 if failures else 0)
