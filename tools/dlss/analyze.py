#!/usr/bin/env python3
"""Analyze steering.gd + native present logs. No measurement of physical scanout."""
import argparse
import math
from pathlib import Path
import re
import statistics


def summary(label, us):
    if not us:
        print(f"  {label} unavailable")
        return
    us.sort()
    p95 = us[math.ceil(0.95 * len(us)) - 1]
    print(f"  {label} median {statistics.median(us)/1000:.2f} ms, p95 {p95/1000:.2f} ms (n={len(us)})")


def analyze(log, expect):
    if "[present-error]" in log:
        raise ValueError("presentation failed or timed out")
    (start,) = re.findall(r"\[steer-start\] epoch=(\d+).*? skip=(true|false)", log)
    (stop,) = re.findall(r"\[steer-end\] end=(\d+) frames=(\d+) sent=(\d+) seen=(\d+).*? ok=true", log)
    begin = int(start[0])
    end, frames, sent, seen = map(int, stop)
    pulses = re.findall(r"\[steer\] id=(\d+) input=(\d+) response=(\d+)", log)
    if end <= begin or not sent or seen != len(pulses) or seen != (0 if start[1] == "true" else sent):
        raise ValueError("invalid test window or steering count")

    first, real, all_submits = {}, [], []
    previous = ""
    pattern = r"\[present\] type=(real|mid) event=(\d+) submit=(\d+) queued=(\d+) complete=(\d+)"
    for kind, event, submit, queued, complete in re.findall(pattern, log):
        event, t, q, c = map(int, (event, submit, queued, complete))
        if not begin <= t < end:
            continue
        if q < t or (c and c < q) or (all_submits and t < all_submits[-1]):
            raise ValueError("invalid present timestamps")
        all_submits.append(t)
        if kind == "real":
            real.append(t)
            if event:
                first.setdefault(event, (t, c))
        elif previous == "mid":
            raise ValueError("consecutive interpolated frames")
        previous = kind

    mid = len(all_submits) - len(real)
    if not real or abs(len(real) - frames) > 1 or len(first) != seen:
        raise ValueError("unexpected real frame or marker count")
    if (expect == "1x" and mid) or (expect == "2x" and mid < 0.98 * len(real)):
        raise ValueError(f"expected {expect}, got {mid} interpolated and {len(real)} real")

    render, present, wait = [], [], []
    for i, pulse in enumerate(pulses, 1):
        event, t, response = map(int, pulse)
        if event != i or i not in first or not begin <= t <= response <= first[i][0]:
            raise ValueError(f"invalid steering marker {i}")
        submitted, completed = first[i]
        render.append(response - t)
        present.append(submitted - t)
        if completed:
            wait.append(completed - t)

    if wait and len(wait) != seen:
        raise ValueError("incomplete presentation wait samples")
    seconds = (end - begin) / 1e6
    print(f"  {len(real)/seconds:.1f} real fps, {len(all_submits)/seconds:.1f} present submissions/s "
          f"({len(real)} real + {mid} generated, {seconds:.2f} s)")
    for name, stamps in (("real interval", real), ("submission interval", all_submits)):
        summary(name, [b - a for a, b in zip(stamps, stamps[1:])])
    if seen:
        summary("input to pre-draw", render)
        summary("input to real submit", present)
        summary("input to present wait return", wait)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--expect", choices=("1x", "2x"))
    parser.add_argument("logs", type=Path, nargs="+")
    args = parser.parse_args()
    for path in args.logs:
        print(path)
        try:
            analyze(path.read_text(errors="replace"), args.expect)
        except ValueError as exc:
            parser.error(f"{path} invalid or incomplete log ({exc})")
