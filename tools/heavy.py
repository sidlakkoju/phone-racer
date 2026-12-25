#!/usr/bin/env python3
"""Runs a heavy command once this computer has room for it.

    tools/heavy.py --gb 6 godot --path game --script res://tests/env_shots.gd

Several agents share one computer. Each checks that memory is free, all of them start,
and the kernel then kills whichever process is largest. This waits its turn instead:

- A command starts when the free memory, less what running heavy commands reserved and
  have not used yet, covers its own --gb plus a margin (PHONE_RACER_SPARE_GB, 2).
- At most PHONE_RACER_HEAVY_JOBS run at once (one per 6 cores).
- It runs at lower priority, so the desktop and other work stay responsive.

A command inside another heavy command starts at once: the outer one holds the room.
If room never comes it gives up after --wait seconds and exits 75, without running
anything. With no other heavy command running it starts anyway after a minute, because
there is nothing to wait for. PHONE_RACER_HEAVY=0 turns all of this off.
"""
import argparse
import contextlib
import fcntl
import os
from pathlib import Path
import re
import subprocess
import sys
import time

GB = 1024 ** 3
# Not moved by PHONE_RACER_CACHE: commands in separate pools can't see each other's memory.
STATE = Path(os.environ.get("PHONE_RACER_HEAVY_POOL") or Path.home() / ".cache/phone-racer/heavy")  # tests move it
ALONE_AFTER = 60


def cgroup_room():
    """The least room under any memory limit this process's cgroup or a parent has."""
    room = float("inf")
    try:
        group = Path("/sys/fs/cgroup" + Path("/proc/self/cgroup").read_text().strip().split("::")[-1])
    except OSError:
        return room
    while group.is_relative_to("/sys/fs/cgroup") and group != Path("/sys/fs/cgroup"):
        with contextlib.suppress(OSError, ValueError):
            limits = [(group / n).read_text().strip() for n in ("memory.high", "memory.max")]
            limits = [int(v) for v in limits if v != "max"]
            if limits:
                stat = dict(l.split() for l in (group / "memory.stat").read_text().splitlines())
                # The kernel can drop clean file pages. Shared memory (tmpfs) stays.
                cache = int(stat["active_file"]) + int(stat["inactive_file"])
                room = min(room, min(limits) - int((group / "memory.current").read_text()) + cache)
        group = group.parent
    return room


def free_memory():
    """Bytes a new process can use without pushing others out."""
    if sys.platform == "darwin":
        text = subprocess.check_output(["vm_stat"], text=True)
        page = int(re.search(r"page size of (\d+)", text)[1])
        pages = dict(re.findall(r"^Pages (.+?):\s+(\d+)", text, re.M))
        return page * sum(int(pages.get(k, 0)) for k in ("free", "inactive", "speculative", "purgeable"))
    text = Path("/proc/meminfo").read_text()
    return min(int(re.search(r"MemAvailable:\s+(\d+)", text)[1]) * 1024, cgroup_room())


def used_by_tree():
    """A function from a PID to the bytes its process tree uses now."""
    children, rss = {}, {}
    for line in subprocess.check_output(["ps", "-axo", "pid=,ppid=,rss="], text=True).splitlines():
        pid, parent, kb = map(int, line.split())
        children.setdefault(parent, []).append(pid)
        rss[pid] = kb * 1024

    def total(pid):
        return rss.get(pid, 0) + sum(total(c) for c in children.get(pid, []))
    return total


def running():
    """(pid, reserved bytes) of the live heavy commands. A dead one's file is removed."""
    jobs = []
    for path in STATE.glob("*.job"):
        try:
            with path.open() as f:
                try:
                    fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    jobs.append((int(path.stem), int(f.read())))
                else:
                    path.unlink()
        except (FileNotFoundError, ValueError):
            continue
    return jobs


def blocked_by(need, jobs, free, used, limit, spare):
    """Why a command that needs `need` bytes can't start yet, or None if it can."""
    if len(jobs) >= limit:
        return f"{len(jobs)} heavy commands are running"
    promised = sum(max(0, reserved - used(pid)) for pid, reserved in jobs)
    if free - promised < need + spare:
        return f"{(free - promised) / GB:.1f} GB free, {(need + spare) / GB:.1f} GB needed"
    return None


def reserve(need):
    """Record this process as a heavy command. The lock lives as long as the command."""
    fd = os.open(STATE / f"{os.getpid()}.job", os.O_RDWR | os.O_CREAT | os.O_TRUNC, 0o644)
    fcntl.flock(fd, fcntl.LOCK_EX)
    os.write(fd, str(need).encode())
    os.set_inheritable(fd, True)


def main():
    parser = argparse.ArgumentParser(description="Run a heavy command once there is room for it.")
    parser.add_argument("--gb", type=float, default=4, help="memory the command needs at its peak")
    parser.add_argument("--wait", type=float, default=1200, help="seconds to wait for room")
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command:
        parser.error("no command given")
    if os.environ.get("PHONE_RACER_HEAVY") not in ("0", "held"):
        need = int(args.gb * GB)
        spare = int(float(os.environ.get("PHONE_RACER_SPARE_GB", 2)) * GB)
        limit = int(os.environ.get("PHONE_RACER_HEAVY_JOBS") or max(1, (os.cpu_count() or 1) // 6))
        STATE.mkdir(parents=True, exist_ok=True)
        start, told = time.monotonic(), 0.0
        while True:
            with (STATE / "lock").open("w") as gate:
                fcntl.flock(gate, fcntl.LOCK_EX)
                jobs = running()
                why = blocked_by(need, jobs, free_memory(), used_by_tree(), limit, spare)
                waited = time.monotonic() - start
                if why and not jobs and waited >= ALONE_AFTER:
                    print(f"heavy: {why}, but no other heavy command is running. Starting.", file=sys.stderr)
                    why = None
                if not why:
                    reserve(need)
                    break
            if waited >= args.wait:
                print(f"heavy: no room after {waited:.0f} s ({why}). Not run: {command[0]}", file=sys.stderr)
                return 75
            if not told or time.monotonic() - told >= 60:
                print(f"heavy: waiting, {why}", file=sys.stderr, flush=True)
                told = time.monotonic()
            time.sleep(2)
        os.environ["PHONE_RACER_HEAVY"] = "held"
        with contextlib.suppress(OSError):
            os.nice(5)
    try:
        os.execvp(command[0], command)
    except OSError as error:
        print(f"heavy: {command[0]}: {error.strerror}", file=sys.stderr)
        return 127


if __name__ == "__main__":
    sys.exit(main())
