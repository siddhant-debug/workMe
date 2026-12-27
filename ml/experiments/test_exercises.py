"""Checks for exercises.py and exercises.csv (the one list of exercise names, decision of 17 Nov 2026).
Run: python test_exercises.py"""
import tempfile
from pathlib import Path

import exercises as ex

failures = 0


def check(ok, message):
    global failures
    print(("PASS  " if ok else "FAIL  ") + message)
    if not ok:
        failures += 1


# ---- the real list ----
names = ex.load()
scope = {n for n, s in names.items() if s}
check(scope == {"lat pull down", "rows", "barbell rows", "barbell curls", "smith machine bar curls", "shrugs", "rear delt"},
      f"in scope: lat pull down, rows, curls (barbell or Smith), shrugs, rear delt ({sorted(scope)})")
for old in ["pull ups", "barbell rows", "hammer strength extension", "hammer curls", "overhead extension", "rope extension",
            "dips", "warmup", "pushups", "barbell shoulder press", "cable lateral raises", "bench press", "v bar push down",
            "wide grip curls", "flies", "incline press", "smith flies", "lateral raises", "front delts"]:
    check(old in names, f"name used in an existing plan.txt is listed: {old}")

# ---- reading a list ----
with tempfile.TemporaryDirectory() as d:
    p = Path(d) / "exercises.csv"
    p.write_text("name,in_scope\nrows,yes\ndips,no\n")
    small = ex.load(p)
    check(small == {"rows": True, "dips": False}, "yes/no read as in scope or not")
    plan = [{"exercise": "rows"}, {"exercise": "dips"}, {"exercise": "row"}, {"exercise": "row"}]
    check(ex.unknown_names(plan, p) == ["row"], "unknown names are listed once, in plan order")
    check(ex.unknown_names(plan[:2], p) == [], "known names give nothing")
    p.write_text("name,in_scope\nrows,yes\nrows,no\n")
    try:
        ex.load(p)
        check(False, "a name listed twice is an error")
    except ValueError as e:
        check("rows" in str(e), "a name listed twice is an error that names it")
    p.write_text("name,in_scope\nrows,maybe\n")
    try:
        ex.load(p)
        check(False, "in_scope other than yes/no is an error")
    except ValueError as e:
        check("maybe" in str(e), "in_scope other than yes/no is an error that shows the value")

print("\nALL PASSED" if failures == 0 else f"\n{failures} FAILED")
raise SystemExit(1 if failures else 0)
