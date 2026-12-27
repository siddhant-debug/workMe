"""Load one Recorder session folder and print a summary.

Usage: python load_session.py <session folder>

Prints the header, the sample count, the real sample rate, the coverage check
(how much of the session has data, the longest gap), how many timestamps are
not increasing, the sets table, the AirPods head motion (headphones.csv, decision 0011) if the session
has any, and the diagnostics log if the session has one.
"""
import io
import json
import sys
import zlib
from pathlib import Path

import pandas as pd

GAP_SECONDS = 1.0  # a jump bigger than this between samples counts as a gap


def samples_path(folder):
    """samples.csv if there is one, otherwise samples.csv.z (compressed on the watch). None if neither."""
    folder = Path(folder)
    for name in ("samples.csv", "samples.csv.z"):
        if (folder / name).exists():
            return folder / name
    return None


def read_samples(folder):
    """Read the samples of a session folder. samples.csv.z is raw deflate (what Apple's Compression writes)."""
    path = samples_path(folder)
    if path is None:
        raise FileNotFoundError(f"no samples.csv or samples.csv.z in {folder}")
    if path.suffix == ".z":
        text = zlib.decompress(path.read_bytes(), -15)
        return pd.read_csv(io.BytesIO(text))
    return pd.read_csv(path)


def load_session(folder):
    folder = Path(folder)
    header = json.loads((folder / "header.json").read_text())
    samples = read_samples(folder)
    sets = pd.read_csv(folder / "sets.csv")
    return header, samples, sets


def coverage(samples):
    """Return a dict: span, covered, fraction, longest_gap, gap_count, median_rate_hz.

    span is first to last sample. covered is span minus the gaps longer than GAP_SECONDS.
    """
    t = samples["timestamp"].to_numpy()
    if len(t) < 2:
        return {"span": 0.0, "covered": 0.0, "fraction": 0.0, "longest_gap": 0.0,
                "gap_count": 0, "median_rate_hz": None}
    gaps = pd.Series(t).diff().dropna()
    big = gaps[gaps > GAP_SECONDS]
    span = float(t[-1] - t[0])
    covered = span - float(big.sum())
    return {
        "span": span,
        "covered": covered,
        "fraction": covered / span if span > 0 else 0.0,
        "longest_gap": float(gaps.max()),
        "gap_count": int(len(big)),
        "median_rate_hz": float(1 / gaps.median()),
    }


def read_headphones(folder):
    """headphones.csv (AirPods head motion, decision 0011) as a DataFrame. Empty if the file is absent
    (older build) or has only its header (no AirPods available)."""
    path = Path(folder) / "headphones.csv"
    if not path.exists():
        return pd.DataFrame()
    return pd.read_csv(path)


def headphones_report(head, samples):
    """Summary of head motion next to the wrist samples. Returns a dict, or None if there are no rows.

    rows, span, rate (median gap), longest gap, gap count, share of the wrist session span that the head data
    covers, and the delay uptime - timestamp (median, spread) = how late rows arrive after Core Motion stamped them.
    """
    if head is None or len(head) < 2:
        return None
    c = coverage(head)
    t = head["timestamp"].to_numpy()
    wrist = samples["timestamp"].to_numpy() if len(samples) > 1 else None
    share = None
    if wrist is not None and wrist[-1] > wrist[0]:
        covered = c["covered"]
        overlap = max(0.0, min(t[-1], wrist[-1]) - max(t[0], wrist[0]))
        share = min(overlap, covered) / float(wrist[-1] - wrist[0])
    delay = (head["uptime"] - head["timestamp"]) if "uptime" in head else pd.Series(dtype=float)
    return {
        "rows": int(len(head)),
        "span": c["span"], "rate_hz": c["median_rate_hz"],
        "longest_gap": c["longest_gap"], "gap_count": c["gap_count"],
        "share_of_session": share,
        "delay_median": float(delay.median()) if len(delay) else None,
        "delay_spread": float(delay.max() - delay.min()) if len(delay) else None,
        "locations": sorted(head["location"].dropna().unique().tolist()) if "location" in head else [],
    }


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    folder = Path(sys.argv[1])
    header, samples, sets = load_session(folder)

    print("Header")
    print(json.dumps(header, indent=2))

    print(f"\nSamples: {len(samples)}")
    c = coverage(samples)
    if len(samples) > 1:
        print(f"Real rate (median gap): {c['median_rate_hz']:.1f} Hz")
        if "measuredRateHz" in header and header["measuredRateHz"]:
            print(f"Rate in header:         {header['measuredRateHz']:.1f} Hz ({header.get('motionApi')})")
        print(f"Span:                   {c['span']:.1f} s")
        print(f"Coverage:               {c['fraction'] * 100:.1f} %  "
              f"({c['covered']:.1f} s of data)")
        print(f"Longest gap:            {c['longest_gap']:.2f} s")
        print(f"Gaps over {GAP_SECONDS:g} s:        {c['gap_count']}")
        gaps = samples["timestamp"].diff().dropna()
        not_increasing = int((gaps <= 0).sum())
    else:
        not_increasing = 0
    print(f"Timestamps not increasing: {not_increasing}")

    print(f"\nSets: {len(sets)}")
    if len(sets):
        print(sets.to_string(index=False))

    if not (folder / "headphones.csv").exists():
        print("\n(no headphones.csv: recorded by an older build)")
    else:
        h = headphones_report(read_headphones(folder), samples)
        if h is None:
            print("\nHeadphones: header only (no AirPods head motion in this session)")
        else:
            print(f"\nHeadphones: {h['rows']} rows, {h['rate_hz']:.1f} Hz, span {h['span']:.1f} s, "
                  f"longest gap {h['longest_gap']:.2f} s, gaps over {GAP_SECONDS:g} s: {h['gap_count']}")
            if h["share_of_session"] is not None:
                print(f"  covers {h['share_of_session'] * 100:.1f} % of the wrist session")
            if h["delay_median"] is not None:
                print(f"  arrival delay (uptime - timestamp): median {h['delay_median'] * 1000:.1f} ms, "
                      f"spread {h['delay_spread'] * 1000:.1f} ms")
            print(f"  sensor location: {', '.join(h['locations']) or '-'}")

    diag = folder / "diagnostics.log"
    if diag.exists():
        print("\ndiagnostics.log")
        print(diag.read_text())
    else:
        print("\n(no diagnostics.log: recorded by an older build)")


if __name__ == "__main__":
    main()
