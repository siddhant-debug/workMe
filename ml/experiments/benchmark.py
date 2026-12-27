"""Benchmark: re-score every labelled session with every rep-counting method (user decision, 17 Nov 2026).

    python benchmark.py --label "what changed"

Truth, per set:
  exact  = data/labeled/<session>/truth.csv (setIndex,reps), reps written down right after each set
           (.claude/plans/rep-truth.md). Only these sets count toward the score.
  memory = the number or range in plan.txt. Reported separately, never part of the score.
  none   = '?' and no written count. Not scored.
Scope: exercises.csv, in_scope=yes. Interim target: 80 % within +-1 on exact, in-scope sets (95 % stays the goal).

Methods: every count_reps.py stream x (peaks, period) x (current settings, --baseline settings).
count_reps.py is only called, never changed here.

Writes results/benchmark_sets.csv (one row per set and method, this run only) and appends to
results/benchmark_results.csv (one row per method and group, every run kept). Prints the pooled table
and, per method, the exact in-scope score against the best earlier run.
Rule: a change to a method is kept only if the pooled exact-truth score rises.
"""
import argparse
from datetime import datetime
from pathlib import Path

import pandas as pd

import count_reps as cr
import exercises as ex
import label_session as ls
from load_session import read_samples, samples_path

HERE = Path(__file__).parent
LABELED = HERE.parent.parent / "data" / "labeled"
RESULTS = HERE / "results"
TARGET = 0.80
SETTINGS = {"current": (cr.TRIM_END_S, cr.PEAK_REL), "baseline": (cr.TRIM_S, 0.0)}
METHODS = [{"name": f"{s}_{k}" + ("" if setting == "current" else "_baseline"), "stream": s, "kind": k, "setting": setting}
           for setting in SETTINGS for s in cr.STREAMS for k in ("peaks", "period")]
GROUPS = [("exact, in scope", "exact", True), ("exact, all", "exact", None),
          ("memory, in scope", "memory", True), ("memory, all", "memory", None)]


def error(counted, low, high):
    """0 inside the truth (a number or a range), otherwise the distance to its nearest end."""
    return max(low - counted, counted - high, 0)


def read_truth(path):
    """truth.csv -> {setIndex: reps}. No file means no exact sets."""
    if not Path(path).exists():
        return {}
    df = pd.read_csv(path)
    return {int(r.setIndex): int(r.reps) for r in df.itertuples()}


def truth_for_sets(plan, truth):
    """For each planned set (in order, set numbers from 1): (kind, low, high). A written count beats the memory number."""
    out = []
    for k, p in enumerate(plan, start=1):
        if k in truth:
            out.append(("exact", truth[k], truth[k]))
        elif p["low"] is not None:
            out.append(("memory", p["low"], p["high"]))
        else:
            out.append(("none", None, None))
    return out


def session_rows(folder, scope):
    """Count every set of one session with every method. Returns a list of dicts, one per set and method."""
    samples = read_samples(folder)
    sets = pd.read_csv(folder / "sets.csv")
    plan = ls.parse_plan(folder / "plan.txt")
    truths = truth_for_sets(plan, read_truth(folder / "truth.csv"))
    t = samples["timestamp"].to_numpy()
    rate = len(t) / (t[-1] - t[0])
    rows = []
    saved = (cr.TRIM_END_S, cr.PEAK_REL)
    try:
        for setting, (trim_end, peak_rel) in SETTINGS.items():
            cr.TRIM_END_S, cr.PEAK_REL = trim_end, peak_rel
            for k, r in enumerate(sets.itertuples()):
                exercise = plan[k]["exercise"] if k < len(plan) else r.exercise
                kind, low, high = truths[k] if k < len(truths) else ("none", None, None)
                seg = samples[(t >= r.start + cr.TRIM_S) & (t <= r.end - trim_end)]
                for stream in cr.STREAMS:
                    res = cr.count_set(seg, stream, rate)
                    for what in ("peaks", "period"):
                        counted = res["peaks"] if what == "peaks" else res["by_period"]
                        rows.append({"session": folder.name, "set": int(r.setIndex), "exercise": exercise,
                                     "in_scope": bool(scope.get(exercise, False)),
                                     "method": f"{stream}_{what}" + ("" if setting == "current" else "_baseline"),
                                     "truth": kind, "low": low, "high": high, "counted": int(counted),
                                     "error": None if low is None else error(counted, low, high)})
    finally:
        cr.TRIM_END_S, cr.PEAK_REL = saved
    return rows


def run_all(labeled=LABELED):
    """Score every session folder that has samples, plan.txt and a sets.csv with rows. Returns (per-set table, skipped names)."""
    scope = ex.load()
    rows, skipped = [], []
    for folder in sorted(p for p in Path(labeled).iterdir() if p.is_dir()):
        sets_path = folder / "sets.csv"
        if samples_path(folder) is None or not (folder / "plan.txt").exists() or not sets_path.exists() \
                or len(pd.read_csv(sets_path)) == 0:
            skipped.append(folder.name)
            continue
        rows += session_rows(folder, scope)
    return pd.DataFrame(rows), skipped


def pooled(per_set):
    """One row per method and group: sets, share within +-1, mean error."""
    out = []
    for m in METHODS:
        d = per_set[per_set.method == m["name"]]
        for group, kind, in_scope in GROUPS:
            g = d[d.truth == kind]
            if in_scope:
                g = g[g.in_scope]
            n = len(g)
            out.append({"method": m["name"], "group": group, "sets": n,
                        "within1": float((g.error <= 1).mean()) if n else None,
                        "mae": float(g.error.mean()) if n else None})
    return pd.DataFrame(out)


def best_before(history, method):
    """Best earlier exact in-scope share within +-1 for this method, or None."""
    h = history[(history.method == method) & (history.group == "exact, in scope")].dropna(subset=["within1"])
    return None if h.empty else float(h.within1.max())


def save(table, per_set, results, label):
    results = Path(results)
    results.mkdir(parents=True, exist_ok=True)
    per_set.to_csv(results / "benchmark_sets.csv", index=False)
    stamped = table.copy()
    stamped.insert(0, "label", label)
    stamped.insert(0, "run_at", datetime.now().isoformat(timespec="seconds"))
    path = results / "benchmark_results.csv"
    stamped.to_csv(path, mode="a", header=not path.exists(), index=False)


def pct(x):
    return "   -" if x is None or pd.isna(x) else f"{x * 100:3.0f} %"


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--label", required=True, help="what changed since the last run, e.g. 'baseline' or 'end trim 6 s'")
    p.add_argument("--labeled", default=str(LABELED), help="folder of labelled sessions (default data/labeled)")
    p.add_argument("--results", default=str(RESULTS), help="where the result files go (default ml/experiments/results)")
    args = p.parse_args()

    per_set, skipped = run_all(args.labeled)
    history_path = Path(args.results) / "benchmark_results.csv"
    history = pd.read_csv(history_path) if history_path.exists() else pd.DataFrame(columns=["method", "group", "within1"])
    table = pooled(per_set)
    save(table, per_set, args.results, args.label)

    sessions = per_set.session.nunique() if len(per_set) else 0
    print(f"Sessions scored: {sessions}. Skipped (no marked sets): {', '.join(skipped) or 'none'}")
    first = per_set[per_set.method == METHODS[0]["name"]]
    for kind in ("exact", "memory", "none"):
        k = first[first.truth == kind]
        print(f"  {kind:6} truth: {len(k)} sets, {int(k.in_scope.sum())} in scope")
    print(f"\nWithin +-1 rep. SCORE = exact, in scope (target {TARGET * 100:.0f} %). Memory is shown for reference only.\n")
    wide = table.pivot(index="method", columns="group", values="within1")
    counts = table.groupby("group").sets.first()
    head = f"{'method':22}" + "".join(f"{g + f' (n={counts[g]})':>26}" for g, _, _ in GROUPS) + f"{'best before':>14}"
    print(head)
    for m in METHODS:
        prev = best_before(history, m["name"])
        print(f"{m['name']:22}" + "".join(f"{pct(wide.loc[m['name'], g]):>26}" for g, _, _ in GROUPS) + f"{pct(prev):>14}")
    if counts["exact, in scope"] == 0:
        print("\nNo exact-truth sets in scope yet, so there is no score. Record sessions with reps written down after each set (truth.csv) first.")
    print(f"\nAppended to {history_path}; per-set rows in {Path(args.results) / 'benchmark_sets.csv'}")


if __name__ == "__main__":
    main()
