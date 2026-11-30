import argparse
import bisect
import csv


def pct(values, q):
    return values[int(q * (len(values) - 1))] if values else 0.0


def main():
    parser = argparse.ArgumentParser(description="Summarize a PHONE_RACER_LOG packet log.")
    parser.add_argument("log", nargs="?", default="logs/packets.csv")
    parser.add_argument("--peer", default="", help="only count packets whose sender starts with this")
    parser.add_argument("--last", type=float, default=0, help="only use the last N seconds")
    parser.add_argument("--spike-ms", type=float, default=15.0)
    args = parser.parse_args()

    rows = []
    for r in csv.DictReader(open(args.log)):
        peer = r.get("peer") or ""
        wanted = peer.startswith(args.peer) if args.peer else peer and not peer.startswith("127.")
        if wanted:
            rows.append(r)
    if args.last and rows:
        cutoff = int(rows[-1]["arrival_us"]) - int(args.last * 1e6)
        rows = [r for r in rows if int(r["arrival_us"]) >= cutoff]
    if len(rows) < 2:
        print("not enough packets")
        return

    arrival = [int(r["arrival_us"]) for r in rows]
    seq = [int(r["seq"]) for r in rows]
    offset = [arrival[i] - int(rows[i]["phone_us"]) for i in range(len(rows))]
    duration = (arrival[-1] - arrival[0]) / 1e6
    missing = seq[-1] - seq[0] + 1 - len(set(seq))
    print(f"{len(rows)} packets over {duration:.1f} s ({len(rows) / duration:.1f}/s), missing {missing}")

    delay = []
    for i in range(len(arrival)):
        lo = bisect.bisect_left(arrival, arrival[i] - 5_000_000)
        delay.append((offset[i] - min(offset[lo:i + 1])) / 1000)
    ordered = sorted(delay)
    print(f"delay above 5 s minimum: p50 {pct(ordered, .5):.1f}  p95 {pct(ordered, .95):.1f}  p99 {pct(ordered, .99):.1f}  max {ordered[-1]:.1f} ms")

    events = []
    for i, d in enumerate(delay):
        if d > args.spike_ms and (not events or arrival[i] - events[-1] > 200_000):
            events.append(arrival[i])
    print(f"spikes over {args.spike_ms:.0f} ms: {len(events)} ({len(events) / duration * 60:.1f} per minute)")


if __name__ == "__main__":
    main()
