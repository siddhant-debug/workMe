"""The one list of exercise names (exercises.csv, decision of 17 Nov 2026).

plan.txt may only use names from this list. in_scope=yes marks the exercises of the current
2-week scope (both arms: lat pull down, rows, curls (barbell or Smith), shrugs, rear delts).
To use a new exercise, add a line to exercises.csv first.
"""
import csv
from pathlib import Path

LIST = Path(__file__).with_name("exercises.csv")


def load(path=LIST):
    """Return {name: in_scope}. Raises ValueError on a repeated name or an in_scope that is not yes/no."""
    names = {}
    with open(path, newline="") as f:
        for row in csv.DictReader(f):
            name, scope = row["name"].strip(), row["in_scope"].strip()
            if name in names:
                raise ValueError(f"{path}: '{name}' is listed twice")
            if scope not in ("yes", "no"):
                raise ValueError(f"{path}: in_scope for '{name}' is '{scope}', expected yes or no")
            names[name] = scope == "yes"
    return names


def unknown_names(plan, path=LIST):
    """Exercise names in a parsed plan that are not in the list, once each, in plan order."""
    known = load(path)
    out = []
    for s in plan:
        if s["exercise"] not in known and s["exercise"] not in out:
            out.append(s["exercise"])
    return out
