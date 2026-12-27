"""Label one Recorder session from the rep-rhythm plateaus: find the sets, group them into exercise blocks.

Usage:
    python segment_session.py data/raw/<session>            # propose: writes segments.csv and label_plot.png
    python segment_session.py data/raw/<session> --write    # after you looked at the plot: writes sets.csv and exercise_blocks.csv

Exploration script (ml/experiments). Needs plan.txt (see label_session.py), for example:
    pull ups 8,6
    lat pull down 10,8,8
It never guesses a count: it picks exactly as many sets as the plan has, in plan order, or stops with an error.

Signal. A plateau is a stretch where the rep rhythm is strong: the share of movement power at about
0.2 to 0.7 Hz (REP_BAND), or fast swinging of the arm orientation in that band (the gravity vector,
visible in curls). Seconds that look like walking (arm hanging and step rhythm above rep rhythm) and
seconds with almost no movement do not count.

Fitting. Candidate plateaus are cut at several strengths. One candidate is chosen for each planned set, in
order, to fit these rules as well as possible:
  - a set lasts about reps x 2 to 4 s (SECONDS_PER_REP), and never more than MAX_SET_S;
  - rest between sets of one exercise is about 60 to 120 s (REST_S) and holds no clear plateau;
  - a clear plateau left in a rest counts against the choice.
Exercise blocks are then the span of each exercise's sets.

Confidence. High only if the plateau is clear and its duration fits the rep count. Low sets come with reasons.
If more than a third of the sets are low, the script says so and you should not trust the result.

Other features shown on the plot: arm down (gravity X points down) and the step rhythm (1.5 to 2.5 Hz).
The gravity axis assumes the watch worn as in the Recorder sessions (X along the forearm).

Files go to data/labeled/<session>/. data/raw is only read. segments.csv is the file to edit:
change start_s / end_s of a set if the plot shows it is wrong. Nothing else is written without --write.
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

import label_session as ls
from load_session import samples_path

FS = 50.0                      # Hz, the rate the features are computed at
WINDOW_S = 10.0                # spectrum window
STEP_BAND = (1.5, 2.5)         # Hz, walking pace
REP_BAND = (0.2, 0.7)          # Hz, lifting pace
TOTAL_BAND = (0.2, 5.0)        # Hz, what the shares are taken of
SECONDS_PER_REP = (2.0, 4.0)   # a set of N reps lasts N x 2 to N x 4 s
MAX_SET_S = 90.0
REST_S = (60.0, 120.0)         # rest between sets of one exercise
THRESHOLDS = (0.3, 0.4, 0.5, 0.6)  # plateau cut levels; a plateau is "clear" at CLEAR_AT
CLEAR_AT = 0.5
GRAV_FULL = 0.25               # gravity swing (RMS in the rep band) that counts as a full rep signal
DEFAULTS = {"move": 0.08, "down_gx": 0.7, "down_frac": 0.6, "min_plateau": 6.0, "close_s": 3.0}


# ---------- features ----------

def _grid(samples, t0):
    """The signals on a regular 50 Hz grid (gaps are bridged by a straight line)."""
    t = samples["timestamp"].to_numpy() - t0
    grid = np.arange(0, t[-1], 1 / FS)
    cols = ["userAccelerationX", "userAccelerationY", "userAccelerationZ", "gravityX", "gravityY", "gravityZ"]
    out = {c: np.interp(grid, t, samples[c].to_numpy()) for c in cols}
    ua = np.stack([out[c] for c in cols[:3]], axis=1)
    gr = np.stack([out[c] for c in cols[3:]], axis=1)
    return grid, ua, gr


def _band(power, freqs, band, total):
    sel = (freqs >= band[0]) & (freqs <= band[1])
    return power[:, sel].sum(axis=1) / np.maximum(total, 1e-12)


def features(samples, t0, down_gx=DEFAULTS["down_gx"]):
    """One row per second: move (g), down (0..1), step (0..1), rep (0..1), plus gravity (mean x, y, z)."""
    grid, ua, gr = _grid(samples, t0)
    n_sec = int(len(grid) // FS)
    if n_sec < 2:
        raise ValueError("session is shorter than 2 seconds")
    per = int(FS)
    cut = n_sec * per
    move = np.linalg.norm(ua[:cut], axis=1).reshape(n_sec, per).mean(axis=1)
    move = pd.Series(move).rolling(5, center=True, min_periods=1).mean().to_numpy()
    down = (gr[:cut, 0] > down_gx).astype(float).reshape(n_sec, per).mean(axis=1)
    down = pd.Series(down).rolling(5, center=True, min_periods=1).mean().to_numpy()
    gmean = gr[:cut].reshape(n_sec, per, 3).mean(axis=1)

    win = int(WINDOW_S * FS)
    freqs = np.fft.rfftfreq(win, 1 / FS)
    hann = np.hanning(win)[:, None]
    step = np.full(n_sec, np.nan)
    rep = np.full(n_sec, np.nan)
    grav = np.zeros(n_sec)
    centers = np.arange(win // 2, cut - win // 2, per)
    if len(centers):
        frames = np.stack([ua[c - win // 2:c + win // 2] for c in centers])  # (n, win, 3)
        frames = (frames - frames.mean(axis=1, keepdims=True)) * hann
        power = (np.abs(np.fft.rfft(frames, axis=1)) ** 2).sum(axis=2)       # (n, freqs)
        total = _band(power, freqs, TOTAL_BAND, 1.0)  # absolute power in the total band
        s = _band(power, freqs, STEP_BAND, total)
        r = _band(power, freqs, REP_BAND, total)
        quiet = total < 1e-3  # almost no movement: the shares mean nothing
        s[quiet] = np.nan
        r[quiet] = np.nan
        sec = centers // per
        step[sec] = s
        rep[sec] = r
        # swing of the arm orientation in the rep band: RMS of the gravity vector (Parseval, Hann window)
        gframes = np.stack([gr[c - win // 2:c + win // 2] for c in centers])
        gframes = (gframes - gframes.mean(axis=1, keepdims=True)) * hann
        gpower = (np.abs(np.fft.rfft(gframes, axis=1)) ** 2).sum(axis=2)
        sel = (freqs >= REP_BAND[0]) & (freqs <= REP_BAND[1])
        grav[sec] = np.sqrt(2 * gpower[:, sel].sum(axis=1) / (win ** 2 * 0.375))
    return pd.DataFrame({"t": np.arange(n_sec, dtype=float), "move": move, "down": down,
                         "step": step, "rep": rep, "grav": grav, "gx": gmean[:, 0], "gy": gmean[:, 1], "gz": gmean[:, 2]})


# ---------- the plateau signal ----------

def runs_of(mask):
    """[(first, last_exclusive)] of the True runs."""
    runs, i, n = [], 0, len(mask)
    while i < n:
        if mask[i]:
            j = i
            while j < n and mask[j]:
                j += 1
            runs.append((i, j))
            i = j
        else:
            i += 1
    return runs


def rep_activity(f, move=DEFAULTS["move"], down_frac=DEFAULTS["down_frac"]):
    """Per second, 0..1: how strongly the arm is doing a rep rhythm.

    The larger of (a) the rep-band share of movement power and (b) the swing of the arm orientation in the
    rep band. Zero for walking (arm down and step rhythm above rep rhythm) and where there is almost no movement.
    """
    rep = np.nan_to_num(f["rep"].to_numpy())
    step = np.nan_to_num(f["step"].to_numpy())
    swing = np.clip(f["grav"].to_numpy() / GRAV_FULL, 0, 1)
    a = np.maximum(pd.Series(rep).rolling(5, center=True, min_periods=1).mean().to_numpy(),
                   pd.Series(swing).rolling(5, center=True, min_periods=1).mean().to_numpy())
    walking = (f["down"].to_numpy() >= down_frac) & (step > rep)
    a = np.where((f["move"].to_numpy() > move) & ~walking, a, 0.0)
    return a


def candidates(a, thresholds=THRESHOLDS, min_len=DEFAULTS["min_plateau"], close_s=DEFAULTS["close_s"]):
    """Plateaus at several cut levels: [(start, end, strength)]. Same span at two levels is kept once."""
    found = {}
    for thr in thresholds:
        mask = a > thr
        runs = runs_of(mask)
        for (_, e0), (s1, _) in zip(runs, runs[1:]):
            if s1 - e0 <= close_s:
                mask[e0:s1] = True
        for s_, e_ in runs_of(mask):
            if e_ - s_ >= min_len:
                found[(s_, e_)] = float(a[s_:e_].mean())
    return sorted((s_, e_, st) for (s_, e_), st in found.items())


# ---------- fitting the plan ----------

def expected_range(reps):
    lo, hi = reps * SECONDS_PER_REP[0], min(reps * SECONDS_PER_REP[1], MAX_SET_S)
    return lo, hi


def _duration_cost(dur, reps):
    lo, hi = expected_range(reps)
    if dur < lo:
        return (lo - dur) / hi
    if dur > hi:
        return (dur - hi) / hi * (2.0 if dur > MAX_SET_S else 1.0)
    return 0.0


def fit_plan(a, cands, plan, clear_at=CLEAR_AT):
    """Choose one candidate per planned set, in order, with the lowest total cost.

    Cost per set: duration outside the expected range, weak plateau, and (between two sets) a rest outside
    60 to 120 s for sets of one exercise, plus every second of clear plateau left inside a rest.
    Returns the chosen candidates, one per set. Raises ValueError if there are not enough.
    """
    n, m = len(plan), len(cands)
    if m < n:
        raise ValueError(f"only {m} plateaus found, plan has {n} sets")
    clear = np.concatenate([[0], np.cumsum((a > clear_at).astype(float))])
    INF = float("inf")
    cost = np.full((n, m), INF)
    back = np.full((n, m), -1)
    for j, (s_, e_, st) in enumerate(cands):
        cost[0][j] = _duration_cost(e_ - s_, plan[0]["reps"]) + 2.0 * (1 - st)
    for k in range(1, n):
        same = plan[k]["exercise"] == plan[k - 1]["exercise"]
        for j, (s_, e_, st) in enumerate(cands):
            own = _duration_cost(e_ - s_, plan[k]["reps"]) + 2.0 * (1 - st)
            best, arg = INF, -1
            for i in range(j):
                if cost[k - 1][i] == INF:
                    continue
                ps, pe, _ = cands[i]
                if pe > s_:
                    continue  # overlap
                rest = s_ - pe
                c = cost[k - 1][i]
                if same:
                    if rest < REST_S[0]:
                        c += (REST_S[0] - rest) / REST_S[0] * 0.5
                    elif rest > REST_S[1]:
                        c += (rest - REST_S[1]) / REST_S[1] * 0.5
                elif rest < 30:
                    c += (30 - rest) / 30 * 0.5
                c += (clear[int(s_)] - clear[int(pe)]) / 10.0  # clear plateau seconds left in the rest
                if c < best:
                    best, arg = c, i
            if arg >= 0:
                cost[k][j] = best + own
                back[k][j] = arg
    j = int(np.argmin(cost[n - 1]))
    if cost[n - 1][j] == INF:
        raise ValueError("the plateaus cannot hold the plan in order without overlapping")
    chosen = [j]
    for k in range(n - 1, 0, -1):
        j = int(back[k][j])
        chosen.append(j)
    chosen.reverse()
    return [cands[j] for j in chosen], float(np.min(cost[n - 1]))


def confidence(a, chosen, plan, clear_at=CLEAR_AT):
    """Per set: dict with confidence ('high' or 'low'), reasons, duration, expected range, rest before.

    High only if the plateau is clear (mean strength at least clear_at) and the duration fits the rep count.
    """
    clear = np.concatenate([[0], np.cumsum((a > clear_at).astype(float))])
    out = []
    for k, ((s_, e_, st), p) in enumerate(zip(chosen, plan)):
        dur = e_ - s_
        lo, hi = expected_range(p["reps"])
        reasons = []
        if st < clear_at:
            reasons.append(f"plateau weak ({st:.2f}, clear is {clear_at})")
        if dur < lo:
            reasons.append(f"too short for {p['reps']} reps ({dur:.0f} s, expected {lo:.0f} to {hi:.0f})")
        elif dur > hi:
            reasons.append(f"too long for {p['reps']} reps ({dur:.0f} s, expected {lo:.0f} to {hi:.0f})")
        rest_before = s_ - chosen[k - 1][1] if k else None
        if k:
            left = clear[int(s_)] - clear[int(chosen[k - 1][1])]
            if left >= 8:
                reasons.append(f"{left:.0f} s of clear plateau left in the rest before it")
        out.append({"confidence": "low" if reasons else "high", "reasons": "; ".join(reasons),
                    "duration": float(dur), "lo": float(lo), "hi": float(hi),
                    "rest_before": None if rest_before is None else float(rest_before), "strength": float(st)})
    return out


def segment(f, plan, args=None):
    """Plan -> dict with the chosen sets, confidence, exercise blocks and the signal."""
    move = getattr(args, "move", DEFAULTS["move"])
    a = rep_activity(f, move)
    cands = candidates(a)
    chosen, total_cost = fit_plan(a, cands, plan)
    conf = confidence(a, chosen, plan)
    names, blocks = [], []
    for (s_, e_, _), p in zip(chosen, plan):
        if not names or names[-1] != p["exercise"]:
            names.append(p["exercise"])
            blocks.append([float(s_), float(e_)])
        else:
            blocks[-1][1] = float(e_)
    return {"names": names, "blocks": [tuple(b) for b in blocks], "sets": [(float(s_), float(e_)) for s_, e_, _ in chosen],
            "conf": conf, "a": a, "cost": total_cost, "n_candidates": len(cands)}


def write_segments(path, result, plan):
    rows = []
    block = 0
    for k, ((a, b), c, p) in enumerate(zip(result["sets"], result["conf"], plan), start=1):
        if k == 1 or p["exercise"] != plan[k - 2]["exercise"]:
            block += 1
        rows.append({"set": k, "exercise": p["exercise"], "block": block, "start_s": a, "end_s": b,
                     "confidence": c["confidence"], "reasons": c["reasons"], "duration_s": c["duration"],
                     "expected_s": f"{c['lo']:.0f}-{c['hi']:.0f}",
                     "rest_before_s": "" if c["rest_before"] is None else c["rest_before"]})
    pd.DataFrame(rows).to_csv(path, index=False, float_format="%.1f")


def read_segments(path):
    df = pd.read_csv(path).sort_values("start_s").reset_index(drop=True)
    for _, r in df.iterrows():
        if r["end_s"] <= r["start_s"]:
            raise ValueError(f"set {int(r['set'])}: end_s must be after start_s")
    for i in range(1, len(df)):
        if df["start_s"].iloc[i] < df["end_s"].iloc[i - 1]:
            raise ValueError(f"set {int(df['set'].iloc[i])} starts before set {int(df['set'].iloc[i - 1])} ends")
    return df


def write_exercise_blocks(folder, t0, df, plan):
    """One row per exercise: first set start to last set end, on the sample clock (like sets.csv)."""
    rows = []
    for name in dict.fromkeys(p["exercise"] for p in plan):
        idx = [i for i, p in enumerate(plan) if p["exercise"] == name]
        part = df.iloc[idx]
        rows.append({"block": len(rows) + 1, "exercise": name, "start": t0 + float(part["start_s"].min()),
                     "end": t0 + float(part["end_s"].max()), "sets": len(idx)})
    path = Path(folder) / "exercise_blocks.csv"
    pd.DataFrame(rows, columns=["block", "exercise", "start", "end", "sets"]).to_csv(
        path, index=False, float_format="%.9f")
    return path


def plot(folder, f, result, plan, args):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig = plt.figure(figsize=(20, 14))
    grid = fig.add_gridspec(5, 1, height_ratios=[3, 1.3, 1.3, 2, 2.4], hspace=0.35)
    axes = [fig.add_subplot(grid[0])]
    for i in range(1, 4):
        axes.append(fig.add_subplot(grid[i], sharex=axes[0]))
    bar = fig.add_subplot(grid[4])
    t = f["t"].to_numpy()
    colors = {"high": "#2e8b57", "low": "#e07b00"}
    sets, conf = result["sets"], result["conf"]
    ax = axes[0]
    ax.plot(t, f["move"], color="#2b6cb0", lw=0.8)
    ax.set_ylabel("arm movement (g)")
    top = max(float(np.nanmax(f["move"])), 1.0)
    ax.set_ylim(0, top * 1.35)
    for k, ((a, b), c) in enumerate(zip(sets, conf), start=1):       # sets: their real short spans
        for x in axes:
            x.axvspan(a, b, color=colors[c["confidence"]], alpha=0.35)
        ax.text((a + b) / 2, top * 1.02, str(k), ha="center", fontsize=8)
    for (a0, b0), (a1, b1) in zip(sets, sets[1:]):                    # rests between sets, with their length
        for x in axes:
            x.axvspan(b0, a1, color="#888888", alpha=0.10)
        ax.text((b0 + a1) / 2, top * 0.80, f"{a1 - b0:.0f} s", ha="center", fontsize=7, color="#555555")
    for (a, b), name in zip(result["blocks"], result["names"]):
        ax.plot([a, b], [top * 1.22] * 2, color="black", lw=3)
        ax.text((a + b) / 2, top * 1.25, name, ha="center", va="bottom", fontsize=8)
    axes[1].plot(t, f["down"], color="#6b46c1", lw=0.8)
    axes[1].axhline(args.down_frac, color="#c05621", ls="--", lw=0.8)
    axes[1].set_ylabel("arm down\n(1 = hanging)")
    axes[2].plot(t, f["step"], color="#b83280", lw=0.8)
    axes[2].set_ylabel(f"step rhythm\n{STEP_BAND[0]}-{STEP_BAND[1]} Hz share")
    axes[3].plot(t, f["rep"], color="#2f855a", lw=0.8, label="rep rhythm share")
    axes[3].plot(t, np.clip(f["grav"] / GRAV_FULL, 0, 1), color="#2b6cb0", lw=0.6, alpha=0.7, label="arm-orientation swing")
    axes[3].plot(t, result["a"], color="black", lw=1.0, label="rep activity used")
    axes[3].axhline(CLEAR_AT, color="#c05621", ls="--", lw=0.8)
    axes[3].set_ylabel(f"rep rhythm {REP_BAND[0]}-{REP_BAND[1]} Hz")
    axes[3].legend(loc="upper right", fontsize=7, ncol=3)
    axes[3].set_xlabel("seconds from first sample")
    # duration against what the rep count predicts
    idx = np.arange(1, len(sets) + 1)
    dur = [c["duration"] for c in conf]
    bar.bar(idx, dur, color=[colors[c["confidence"]] for c in conf])
    for i, c in zip(idx, conf):
        bar.plot([i, i], [c["lo"], c["hi"]], color="black", lw=4, solid_capstyle="butt")
    bar.set_xticks(idx)
    bar.set_xticklabels([f"{i}\n{plan[i - 1]['reps']} reps" for i in idx], fontsize=8)
    bar.set_ylabel("seconds")
    bar.set_title("Set duration (bar) against the expected range for its reps (black line, reps x 2 to 4 s, max 90 s)", fontsize=10)
    low = sum(1 for c in conf if c["confidence"] == "low")
    axes[0].set_title(f"{Path(folder).name}: {len(sets)} sets, {low} low confidence (orange), "
                      f"{len(sets) - low} high (green). Grey = rest.", pad=28)
    out = Path(folder) / "label_plot.png"
    fig.savefig(out, dpi=80, bbox_inches="tight")
    plt.close(fig)
    return out


def main():
    parser = argparse.ArgumentParser(description="Two-level labelling: exercise blocks, then sets. See the top of this file.")
    parser.add_argument("folder", help="data/raw/<session> (or a labeled folder)")
    parser.add_argument("--write", action="store_true", help="write sets.csv and exercise_blocks.csv from segments.csv")
    parser.add_argument("--force", action="store_true", help="with --write: replace a sets.csv that already has rows")
    parser.add_argument("--move", type=float, default=DEFAULTS["move"], help="movement threshold in g")
    parser.add_argument("--down-gx", type=float, default=DEFAULTS["down_gx"], help="gravity X above this = arm hanging")
    parser.add_argument("--down-frac", type=float, default=DEFAULTS["down_frac"], help="arm-down share above this = not lifting")
    args = parser.parse_args()

    raw = Path(args.folder)
    if samples_path(raw) is None:
        sys.exit(f"No samples.csv or samples.csv.z in {raw}.")
    folder = ls.labeled_folder(raw)
    ls.prepare(raw, folder)
    print(f"Working in {folder}" + ("" if folder == raw.resolve() else f" (copied from {raw}, which is not changed)"))
    plan_path = folder / "plan.txt"
    if not plan_path.exists():
        sys.exit(f"Missing {plan_path}. One line per exercise, e.g. 'pull ups 8,6'.")
    try:
        plan = ls.parse_plan(plan_path)
    except ValueError as e:
        sys.exit(str(e))
    unknown = [k for k, p in enumerate(plan, start=1) if p["reps"] is None]
    if unknown:
        sys.exit(f"plan.txt has unknown reps ('?') for set(s) {unknown}. The duration rule needs a rep count; "
                 f"use mark_sets.py for sessions with set marks from the watch.")

    samples, t0 = ls.load_samples(folder)
    seg_path = folder / "segments.csv"

    if args.write:
        if not seg_path.exists():
            sys.exit("No segments.csv. Run without --write first and look at the plot.")
        try:
            df = read_segments(seg_path)
        except ValueError as e:
            sys.exit(str(e))
        if len(df) != len(plan):
            sys.exit(f"MISMATCH: segments.csv has {len(df)} sets, plan.txt has {len(plan)}. Not writing.")
        out = ls.write_sets(folder, t0, list(zip(df["start_s"], df["end_s"])), plan, args.force)
        blocks = write_exercise_blocks(folder, t0, df, plan)
        print(f"Wrote {out} and {blocks}")
        return

    f = features(samples, t0, args.down_gx)
    gaps = ls.data_gaps(samples, t0)
    print(f"Data covers the session with {len(gaps)} gaps over 1 s.")
    try:
        result = segment(f, plan, args)
    except ValueError as e:
        sys.exit(f"Cannot fit the plan to the data: {e}")
    write_segments(seg_path, result, plan)
    img = plot(folder, f, result, plan, args)

    n = len(plan)
    low = [(k, c["reasons"]) for k, c in enumerate(result["conf"], start=1) if c["confidence"] == "low"]
    print(f"Plan: {n} sets in {len(result['names'])} exercises. Chose {len(result['sets'])} plateaus "
          f"(out of {result['n_candidates']} candidates), fit cost {result['cost']:.2f}.")
    print("Exercise blocks (span of each exercise's sets):")
    for name, blk in zip(result["names"], result["blocks"]):
        print(f"  {name:28s} {blk[0]:7.0f} - {blk[1]:7.0f} s")
    print("Sets:  #  exercise                     span (s)       dur  expected  rest before  confidence")
    for k, ((a_, b_), c, p) in enumerate(zip(result["sets"], result["conf"], plan), start=1):
        rest = "" if c["rest_before"] is None else f"{c['rest_before']:.0f} s"
        print(f"     {k:2d}  {p['exercise']:26s} {a_:6.0f}-{b_:<6.0f} {c['duration']:6.0f} s  {c['lo']:.0f}-{c['hi']:.0f} s   {rest:>8s}   {c['confidence']}")
    print(f"Sets with low confidence: {len(low)} of {n}")
    for k, why in low:
        print(f"  set {k} ({plan[k - 1]['exercise']}): {why}")
    if len(low) > n / 3:
        print(f"\nMORE THAN A THIRD ARE LOW ({len(low)} of {n}). Do not trust this result. Do not write sets.csv from it.")
    print(f"\nPlot:     {img}\nSegments: {seg_path}\nNothing else was written. Look at the plot, edit segments.csv if needed, then run with --write.")


if __name__ == "__main__":
    main()
