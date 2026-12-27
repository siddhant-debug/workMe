"""Basic checks for segment_session.py on a synthetic session. Run: python test_segment_session.py"""
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
import pandas as pd

import label_session as ls
import segment_session as sg

failures = 0


def check(ok, message):
    global failures
    print(("PASS  " if ok else "FAIL  ") + message)
    if not ok:
        failures += 1


# ---- a synthetic session at 100 Hz ----
# exercise 1: 2 sets (10 reps each) at 20-45 and 75-100 s, still rest between
# walk 100-160 s (arm hanging, 2 Hz steps)
# exercise 2: 3 sets (10 reps each) at 160-185, 215-240, 270-295 s, still rests between
HZ = 100
T = 320.0
t = np.arange(0, T, 1 / HZ)
ux = np.zeros_like(t)
gx = np.full_like(t, 1.0)   # arm hanging
gy = np.zeros_like(t)


def lift(a, b):
    m = (t >= a) & (t < b)
    ux[m] = 0.5 * np.sin(2 * np.pi * 0.4 * (t[m] - a))   # one rep every 2.5 s
    gx[m] = 0.0
    gy[m] = 1.0


TRUE_SETS = [(20, 45), (75, 100), (160, 185), (215, 240), (270, 295)]
for a, b in TRUE_SETS:
    lift(a, b)
w = (t >= 100) & (t < 160)
ux[w] = 0.35 * np.sin(2 * np.pi * 2.0 * t[w])               # walking, arm down
rng = np.random.default_rng(1)
ux = ux + rng.normal(0, 0.005, len(t))

df = pd.DataFrame({"timestamp": 5000 + t})
for c in ["userAccelerationY", "userAccelerationZ", "rotationRateX", "rotationRateY", "rotationRateZ",
          "attitudeX", "attitudeY", "attitudeZ", "attitudeW", "gravityZ"]:
    df[c] = 0.0
df["userAccelerationX"] = ux
df["gravityX"] = gx
df["gravityY"] = gy
t0 = 5000.0

f = sg.features(df, t0)
check(len(f) >= 318 and set(["move", "down", "step", "rep"]) <= set(f.columns), "features: one row per second with move, down, step, rep")
walk = f[(f.t >= 110) & (f.t < 150)]
lifting = f[(f.t >= 25) & (f.t < 40)]
check(walk["step"].mean() > 0.6 and walk["step"].mean() > walk["rep"].mean(), "walking: step rhythm high and above rep rhythm")
check(lifting["rep"].mean() > 0.6 and lifting["rep"].mean() > lifting["step"].mean(), "lifting: rep rhythm high and above step rhythm")
check(walk["down"].mean() > 0.9 and lifting["down"].mean() < 0.1, "arm down: high when walking, low when lifting")
check(f[(f.t >= 50) & (f.t < 70)]["move"].max() < 0.05, "still rest has almost no movement")

a = sg.rep_activity(f)
check(a[110:150].max() == 0.0, "walking gives no rep activity")
check(a[25:40].min() > 0.5, "a set gives strong rep activity")
check(a[50:70].max() == 0.0, "still rest gives no rep activity")

# ---- candidates, fitting, confidence ----
cands = sg.candidates(a)
check(len(cands) >= 5, f"at least the 5 sets are found as plateaus ({len(cands)})")
check(all(e - s_ >= sg.DEFAULTS["min_plateau"] for s_, e, _ in cands), "no plateau shorter than the minimum")

with tempfile.TemporaryDirectory() as d:
    p = Path(d) / "plan.txt"
    p.write_text("curls 10,10\nrows 10,10,10\n")
    plan = ls.parse_plan(p)

res = sg.segment(f, plan)
check(len(res["sets"]) == 5, "exactly the planned number of sets")
ok = all(abs(s_ - ta) < 5 and abs(e - tb) < 5 for (s_, e), (ta, tb) in zip(res["sets"], TRUE_SETS))
check(ok, "set boundaries within 5 s of the truth: " + str([(int(x), int(y)) for x, y in res["sets"]]))
check(res["names"] == ["curls", "rows"] and abs(res["blocks"][0][0] - 20) < 5 and abs(res["blocks"][1][1] - 295) < 5,
      "2 exercise blocks in plan order, spanning their sets")
check(all(c["confidence"] == "high" for c in res["conf"]), "clean synthetic sets are all high: " + str([c["reasons"] for c in res["conf"] if c["reasons"]]))
check(abs(res["conf"][0]["duration"] - 25) < 5 and res["conf"][0]["lo"] == 20 and res["conf"][0]["hi"] == 40,
      "duration and expected range (10 reps: 20 to 40 s) are reported")
check(res["conf"][1]["rest_before"] is not None and 20 < res["conf"][1]["rest_before"] < 40 and res["conf"][0]["rest_before"] is None,
      "rest before each set is reported, none for the first")

# duration rules
check(sg.expected_range(10) == (20.0, 40.0), "10 reps expect 20 to 40 s")
check(sg.expected_range(100)[1] == sg.MAX_SET_S, "no set is expected longer than 90 s")
check(sg._duration_cost(30, 10) == 0.0 and sg._duration_cost(5, 10) > 0 and sg._duration_cost(80, 10) > 0, "duration cost is zero inside the range, positive outside")

# a set that does not fit its rep count is low confidence
chosen = [(10, 16, 0.9), (60, 100, 0.9)]
plan2 = [{"exercise": "x", "reps": 10}, {"exercise": "x", "reps": 5}]
cf = sg.confidence(np.ones(200), chosen, plan2)
check(cf[0]["confidence"] == "low" and "too short" in cf[0]["reasons"], "6 s for 10 reps: low, too short")
check(cf[1]["confidence"] == "low" and "too long" in cf[1]["reasons"], "40 s for 5 reps: low, too long")
cf = sg.confidence(np.ones(200), [(10, 35, 0.3)], [{"exercise": "x", "reps": 10}])
check(cf[0]["confidence"] == "low" and "weak" in cf[0]["reasons"], "a weak plateau is low even when the duration fits")
a_rest = np.zeros(200)
a_rest[40:60] = 1.0   # a clear plateau left in the rest between two sets
cf = sg.confidence(a_rest, [(10, 35, 0.9), (100, 125, 0.9)], [{"exercise": "x", "reps": 10}] * 2)
check(cf[1]["confidence"] == "low" and "left in the rest" in cf[1]["reasons"], "a clear plateau in a rest makes the next set low")

# the fit takes the plateaus in order, and never overlaps
a3 = np.zeros(300)
for s_, e in ((10, 40), (100, 130), (200, 230)):
    a3[s_:e] = 0.9
c3 = sg.candidates(a3)
chosen, cost = sg.fit_plan(a3, c3, [{"exercise": "x", "reps": 10}] * 3)
check([(int(x), int(y)) for x, y, _ in chosen] == [(10, 40), (100, 130), (200, 230)], f"three clear plateaus, three sets, in order: {chosen}")
try:
    sg.fit_plan(a3, c3, [{"exercise": "x", "reps": 10}] * 9)
    raised = False
except ValueError:
    raised = True
check(raised, "a plan with more sets than plateaus is an error, never a guess")

# ---- command line: nothing written without --write ----
with tempfile.TemporaryDirectory() as d:
    d = Path(d).resolve()
    raw = d / "data" / "raw" / "s1"
    raw.mkdir(parents=True)
    df.to_csv(raw / "samples.csv", index=False)
    (raw / "header.json").write_text('{"complete": true}')
    (raw / "sets.csv").write_text("setIndex,start,end,exercise,reps\n")
    (raw / "plan.txt").write_text("curls 10,10\nrows 10,10,10\n")
    lab = d / "data" / "labeled" / "s1"
    cli = [sys.executable, str(Path(__file__).parent / "segment_session.py"), str(raw)]
    r = subprocess.run(cli, capture_output=True, text=True, cwd=Path(__file__).parent)
    check(r.returncode == 0 and "Chose 5 plateaus" in r.stdout, "command line proposes: " + r.stdout[-200:].replace("\n", " | ") if r.returncode else "command line proposes")
    check((lab / "segments.csv").exists() and (lab / "label_plot.png").exists(), "segments.csv and label_plot.png written")
    check((lab / "sets.csv").read_text() == "setIndex,start,end,exercise,reps\n", "sets.csv not written without --write")
    check(not (lab / "exercise_blocks.csv").exists(), "exercise_blocks.csv not written without --write")
    check((raw / "sets.csv").read_text() == "setIndex,start,end,exercise,reps\n" and not (raw / "segments.csv").exists(), "raw is untouched")
    seg = pd.read_csv(lab / "segments.csv")
    check(list(seg.columns) == ["set", "exercise", "block", "start_s", "end_s", "confidence", "reasons", "duration_s", "expected_s", "rest_before_s"] and len(seg) == 5, "segments.csv: one row per set with confidence, reasons, duration and expected range")

    r = subprocess.run(cli + ["--write"], capture_output=True, text=True, cwd=Path(__file__).parent)
    check(r.returncode == 0, "--write runs: " + r.stdout[-150:] + r.stderr[-150:])
    sets = pd.read_csv(lab / "sets.csv")
    check(list(sets.columns) == ["setIndex", "start", "end", "exercise", "reps"] and len(sets) == 5, "sets.csv: same format, one row per set")
    check(list(sets["exercise"]) == ["curls"] * 2 + ["rows"] * 3 and list(sets["reps"]) == [10] * 5, "exercise and reps come from plan.txt, in order")
    check(abs(sets["start"].iloc[0] - (5000 + 20)) < 5, "start is on the sample clock, not seconds from start")
    blocks = pd.read_csv(lab / "exercise_blocks.csv")
    check(list(blocks.columns) == ["block", "exercise", "start", "end", "sets"] and list(blocks["sets"]) == [2, 3], "exercise_blocks.csv: one row per exercise with its set count")
    check(abs(blocks["start"].iloc[0] - 5020) < 5 and blocks["end"].iloc[1] > 5290, "block spans first set start to last set end")

    r = subprocess.run(cli + ["--write"], capture_output=True, text=True, cwd=Path(__file__).parent)
    check(r.returncode != 0 and "already has" in (r.stdout + r.stderr), "a second --write refuses to replace sets.csv without --force")
    r = subprocess.run(cli + ["--write", "--force"], capture_output=True, text=True, cwd=Path(__file__).parent)
    check(r.returncode == 0, "--force replaces it")

    seg = pd.read_csv(lab / "segments.csv")
    seg.iloc[:4].to_csv(lab / "segments.csv", index=False)
    r = subprocess.run(cli + ["--write", "--force"], capture_output=True, text=True, cwd=Path(__file__).parent)
    check(r.returncode != 0 and "MISMATCH" in (r.stdout + r.stderr), "segments.csv with 4 sets against a plan of 5 is refused")
    seg2 = pd.read_csv(lab / "segments.csv")
    seg2.loc[1, "start_s"] = seg2.loc[0, "end_s"] - 5
    seg2.to_csv(lab / "segments.csv", index=False)

    lab2 = d / "data" / "labeled" / "s2"
    r = subprocess.run([sys.executable, str(Path(__file__).parent / "segment_session.py"), str(d / "nothing")],
                       capture_output=True, text=True, cwd=Path(__file__).parent)
    check(r.returncode != 0, "a folder without samples is a clear error")

# ---- reading segments ----
with tempfile.TemporaryDirectory() as d:
    pth = Path(d) / "segments.csv"
    pth.write_text("set,exercise,block,start_s,end_s,confidence,reasons\n1,a,1,10,5,high,\n")
    try:
        sg.read_segments(pth)
        raised = False
    except ValueError as e:
        raised = "after start_s" in str(e)
    check(raised, "end before start is rejected")
    pth.write_text("set,exercise,block,start_s,end_s,confidence,reasons\n1,a,1,10,40,high,\n2,a,1,30,50,high,\n")
    try:
        sg.read_segments(pth)
        raised = False
    except ValueError as e:
        raised = "starts before" in str(e)
    check(raised, "overlapping sets are rejected")

print("\nALL PASSED" if failures == 0 else f"\n{failures} FAILED")
raise SystemExit(1 if failures else 0)
