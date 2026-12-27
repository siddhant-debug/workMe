"""Basic checks for label_session.py and load_session.py. Run: python test_label_session.py"""
import tempfile
import zlib
from pathlib import Path

import numpy as np
import pandas as pd

import label_session as ls
import load_session as lo

failures = 0


def check(ok, message):
    global failures
    print(("PASS  " if ok else "FAIL  ") + message)
    if not ok:
        failures += 1


def raises(fn, text):
    try:
        fn()
    except ValueError as e:
        return text in str(e)
    return False


def plan_from(text):
    with tempfile.TemporaryDirectory() as d:
        p = Path(d) / "plan.txt"
        p.write_text(text)
        return ls.parse_plan(p)


# ---- plan.txt ----
sets = plan_from("pushups 15,12,10\nflies 12,10,4+4\n")
check(len(sets) == 6, "two exercises give 6 sets")
check([s["reps"] for s in sets] == [15, 12, 10, 12, 10, 8], "4+4 counts as one set of 8 reps")
check(sets[5]["text"] == "4+4" and sets[5]["exercise"] == "flies", "drop set keeps its text and exercise")
check(len(plan_from("flies 12, 10, 4+4")) == 3, "spaces after commas are fine")
check(plan_from("# note\n\nlateral raises 12,12,12\n")[0]["exercise"] == "lateral raises", "comments and blanks ignored, names with spaces")
check(plan_from("21s curls 21")[0]["exercise"] == "21s curls", "digits inside a name")
check(raises(lambda: plan_from("pushups\n"), "line 1"), "a line without reps is an error that names the line")
check(raises(lambda: plan_from("pushups fifteen\n"), "cannot read"), "non-numeric reps are an error")

# ---- suggesting boundaries ----
starts = np.arange(0, 600, ls.BIN_SECONDS)
act = np.full(len(starts), 0.03)


def burst(a, b):
    act[(starts >= a) & (starts < b)] = 0.5


burst(20, 50)    # set 1
burst(100, 115)  # set 2, with a 5 s pause inside
act[(starts >= 106) & (starts < 111)] = 0.03
burst(200, 203)  # 3 s blip: too short
burst(300, 340)  # set 3
bounds = ls.suggest(starts, act, thr=0.12, merge_gap=8.0, min_len=8.0)
check(len(bounds) == 3, f"3 sets found: two bursts, one with a 5 s pause, blip dropped (got {len(bounds)})")
check(abs(bounds[1][0] - 100) < 1 and abs(bounds[1][1] - 115) < 1, "pause inside a set is merged, set 2 spans 100-115 s")
act[:] = np.nan
check(ls.suggest(starts, act, 0.12, 8.0, 8.0) == [], "no data gives no sets, no crash")

# ---- boundaries.csv ----
with tempfile.TemporaryDirectory() as d:
    p = Path(d) / "boundaries.csv"
    p.write_text("set,start_s,end_s\n1,10,20\n2,30,25\n")
    check(raises(lambda: ls.read_boundaries(p), "ends"), "end before start is rejected")
    p.write_text("set,start_s,end_s\n1,10,40\n2,30,50\n")
    check(raises(lambda: ls.read_boundaries(p), "before set 1 ends"), "overlapping sets are rejected")
    p.write_text("set,start_s,end_s\n2,30,40\n1,10,20\n")
    check(ls.read_boundaries(p) == [(10.0, 20.0), (30.0, 40.0)], "rows are sorted by time")

# ---- folders ----
with tempfile.TemporaryDirectory() as d:
    raw = Path(d).resolve() / "data" / "raw" / "s1"
    raw.mkdir(parents=True)
    check(ls.labeled_folder(raw) == Path(d).resolve() / "data" / "labeled" / "s1", "data/raw/<s> maps to data/labeled/<s>")
    other = Path(d).resolve() / "elsewhere"
    other.mkdir()
    check(ls.labeled_folder(other) == other, "a folder not in raw is used as it is")

# ---- end to end on a synthetic session ----
with tempfile.TemporaryDirectory() as d:
    d = Path(d).resolve()
    raw = d / "data" / "raw" / "s1"
    raw.mkdir(parents=True)
    t = 5000 + np.arange(0, 400, 0.01)
    a = np.where(((t - 5000) % 100 > 20) & ((t - 5000) % 100 < 50), 0.5, 0.02)  # 4 sets of 30 s
    df = pd.DataFrame({"timestamp": t})
    for c in ["gravityX", "gravityY", "gravityZ", "rotationRateX", "rotationRateY", "rotationRateZ",
              "attitudeX", "attitudeY", "attitudeZ", "attitudeW", "userAccelerationY", "userAccelerationZ"]:
        df[c] = 0.0
    df["userAccelerationX"] = a
    df.to_csv(raw / "samples.csv", index=False)
    (raw / "header.json").write_text('{"complete": true}')
    (raw / "sets.csv").write_text("setIndex,start,end,exercise,reps\n")
    (raw / "plan.txt").write_text("pushups 10,10\nflies 12,4+4\n")
    labeled = ls.labeled_folder(raw)
    ls.prepare(raw, labeled)
    check((labeled / "samples.csv").exists() and (labeled / "plan.txt").exists(), "session files and plan.txt copied to labeled")
    samples, t0 = ls.load_samples(labeled)
    st, ac, _ = ls.activity(samples, t0)
    found = ls.suggest(st, ac, 0.12, 8.0, 8.0)
    check(len(found) == 4, f"4 synthetic sets found (got {len(found)})")
    plan = ls.parse_plan(labeled / "plan.txt")
    out = ls.write_sets(labeled, t0, found, plan, force=False)
    written = pd.read_csv(out)
    check(list(written.columns) == ["setIndex", "start", "end", "exercise", "reps"], "sets.csv has the Recorder columns")
    check(list(written["exercise"]) == ["pushups", "pushups", "flies", "flies"], "sets matched to the plan in order")
    check(list(written["reps"]) == [10, 10, 12, 8], "reps taken from the plan, drop set is 8")
    check(abs(written["start"].iloc[0] - (5000 + 20)) < 1.0, "start is a sample timestamp (seconds since boot), not seconds from start")
    check((raw / "sets.csv").read_text() == "setIndex,start,end,exercise,reps\n", "raw sets.csv untouched")
    check(not (raw / "boundaries.csv").exists(), "nothing but the originals in raw")

    # coverage check
    cov = lo.coverage(samples)
    check(cov["fraction"] > 0.999 and cov["gap_count"] == 0, "gap-free data has coverage ~100 % and no gaps")
    check(abs(cov["median_rate_hz"] - 100) < 1, "real rate about 100 Hz")
    gappy = samples.drop(samples.index[10000:20000]).reset_index(drop=True)
    cov = lo.coverage(gappy)
    check(cov["gap_count"] == 1 and abs(cov["longest_gap"] - 100.0) < 0.1, "a 100 s hole is one gap of about 100 s")
    check(0.7 < cov["fraction"] < 0.8, f"coverage drops with the hole (got {cov['fraction']:.2f})")


# ---- compressed samples (samples.csv.z, raw deflate as written by the watch) ----
with tempfile.TemporaryDirectory() as d:
    d = Path(d).resolve()
    raw = d / "data" / "raw" / "s2"
    raw.mkdir(parents=True)
    csv_bytes = samples.to_csv(index=False).encode()
    comp = zlib.compressobj(6, zlib.DEFLATED, -15)  # raw deflate, no header
    (raw / "samples.csv.z").write_bytes(comp.compress(csv_bytes) + comp.flush())
    (raw / "header.json").write_text('{"complete": true}')
    (raw / "sets.csv").write_text("setIndex,start,end,exercise,reps\n")
    check(lo.samples_path(raw).name == "samples.csv.z", "only .z present: the .z file is used")
    back = lo.read_samples(raw)
    check(len(back) == len(samples) and abs(back["timestamp"].iloc[-1] - samples["timestamp"].iloc[-1]) < 1e-6,
          "samples.csv.z reads back to the same rows")
    header, s3, sets3 = lo.load_session(raw)
    check(len(s3) == len(samples), "load_session works with only samples.csv.z")
    (raw / "plan.txt").write_text("pushups 10,10\nflies 12,4+4\n")
    labeled = ls.labeled_folder(raw)
    ls.prepare(raw, labeled)
    check((labeled / "samples.csv.z").exists(), "prepare copies samples.csv.z to labeled")
    smp, t0b = ls.load_samples(labeled)
    check(len(smp) == len(samples), "label_session loads from samples.csv.z")
    (raw / "samples.csv").write_bytes(csv_bytes)
    check(lo.samples_path(raw).name == "samples.csv", "both present: samples.csv wins")
    empty = d / "none"
    empty.mkdir()
    check(lo.samples_path(empty) is None, "neither present gives None")
    try:
        lo.read_samples(empty)
        ok = False
    except FileNotFoundError:
        ok = True
    check(ok, "reading a folder with no samples is a clear error")

# ---- exercise names must be in exercises.csv ----
import subprocess
import sys

with tempfile.TemporaryDirectory() as d:
    raw = Path(d).resolve() / "data" / "raw" / "s3"
    raw.mkdir(parents=True)
    samples.to_csv(raw / "samples.csv", index=False)
    (raw / "header.json").write_text('{"complete": true}')
    (raw / "sets.csv").write_text("setIndex,start,end,exercise,reps\n")
    (raw / "plan.txt").write_text("pushupz 10,10\n")
    here = Path(__file__).parent
    result = subprocess.run([sys.executable, str(here / "label_session.py"), str(raw)], capture_output=True, text=True, cwd=here)
    check(result.returncode != 0 and "pushupz" in result.stderr and "exercises.csv" in result.stderr,
          "a name not in exercises.csv stops label_session and names it")
    check(not (ls.labeled_folder(raw) / "boundaries.csv").exists(), "nothing suggested for an unknown name")

print("\nALL PASSED" if failures == 0 else f"\n{failures} FAILED")
raise SystemExit(1 if failures else 0)
