#!/usr/bin/env python3
"""Measures the delay from a touch to the game, without the radio.

    tools/link_bench.py                     the old and the new app's way of sending
    tools/link_bench.py --send tick         only the old one
    tools/link_bench.py --link usb          through a stand-in for usbmuxd and the phone
    tools/link_bench.py --phones 4          with three more phones sending at the same time

Plays a phone on this computer against the game's real receiver, running headless.
Touches happen at random times. "tick" sends them with the next 100 Hz motion packet, as
the app did before issue #265. "now" sends each at once and repeats it 3 ms later.

"received" is when the game's receiver got the first packet with the touch. "used" is
the physics tick that first saw it. Run it in another checkout with --repo to compare
versions of the game. Real Wi-Fi, USB and Bluetooth delays come on top; the app shows
those under Diagnostics.
"""
import argparse
import heapq
import os
from pathlib import Path
import plistlib
import random
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time

HEADER = struct.Struct("<HBBIQfffIfff")
TRAILER = struct.Struct("<16xQBBHQq")
ECHO = struct.Struct("<HBBIQII")
LINK_IDS = {"usb": 1, "lan": 2}
SCALE = 65536


def now_us():
    return time.monotonic_ns() // 1000


def quantile(values, q):
    values = sorted(values)
    return values[min(len(values) - 1, round(q * (len(values) - 1)))]


class Lan:
    def __init__(self, port):
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.connect(("127.0.0.1", port))
        self.address = "%s:%d" % self.sock.getsockname()
        self.sock.settimeout(0.2)

    def send(self, packet):
        self.sock.send(packet)

    def receive(self):
        return self.sock.recv(2048)


class Usb:
    """A usbmuxd that reports one phone, and that phone."""

    def __init__(self, folder):
        self.path = f"{folder}/usbmuxd"
        self.server = socket.socket(socket.AF_UNIX)
        self.server.bind(self.path)
        self.server.listen()
        self.ready = threading.Event()
        self.stream = None
        threading.Thread(target=self.accept, daemon=True).start()

    def accept(self):
        while True:
            conn, _ = self.server.accept()
            threading.Thread(target=self.serve, args=(conn,), daemon=True).start()

    @staticmethod
    def exactly(conn, n):
        data = b""
        while len(data) < n:
            part = conn.recv(n - len(data))
            if not part:
                raise ConnectionError
            data += part
        return data

    def serve(self, conn):
        try:
            while True:
                size, version, kind, tag = struct.unpack("<IIII", self.exactly(conn, 16))
                request = plistlib.loads(self.exactly(conn, size - 16))

                def reply(message):
                    body = plistlib.dumps(message)
                    conn.sendall(struct.pack("<IIII", len(body) + 16, 1, 8, tag) + body)

                reply({"MessageType": "Result", "Number": 0})
                if request["MessageType"] == "Listen":
                    reply({"MessageType": "Attached", "DeviceID": 1,
                           "Properties": {"ConnectionType": "USB", "DeviceID": 1, "SerialNumber": "bench"}})
                elif request["MessageType"] == "Connect":
                    size, = struct.unpack("<H", self.exactly(conn, 2))
                    hello = self.exactly(conn, size)
                    conn.sendall(struct.pack("<H", size) + hello)
                    self.stream = conn
                    self.ready.set()
                    return
        except (ConnectionError, OSError):
            pass

    def send(self, packet):
        self.stream.sendall(struct.pack("<H", len(packet)) + packet)

    def receive(self):
        size, = struct.unpack("<H", self.exactly(self.stream, 2))
        return self.exactly(self.stream, size)


def run(args, mode):
    with tempfile.TemporaryDirectory(prefix="lb", dir=args.scratch) as folder:
        usb = Usb(folder) if args.link == "usb" else None
        log = f"{folder}/arrivals.csv"
        env = dict(os.environ, PHONE_RACER_PORT="0", PHONE_RACER_NO_SAVE="1", PHONE_RACER_LOG=log,
                   PHONE_RACER_LINKS="1" if usb else "0", LINK_BENCH_SECONDS=str(args.seconds + 2))
        if usb:
            env["USBMUXD_SOCKET_ADDRESS"] = f"UNIX:{usb.path}"
        script = Path(__file__).resolve().parent.parent / "game/tests/link_host.gd"
        game = subprocess.Popen([args.godot, "--headless", "--path", f"{args.repo}/game", "--script", str(script)],
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env)
        head = []
        for line in game.stdout:
            head.append(line)
            if line.startswith("PORT "):
                break
        else:
            sys.exit("the game did not start:\n" + "".join(head))
        if usb:
            if not usb.ready.wait(5):
                game.kill()
                sys.exit("the game did not connect to the stand-in phone")
            link = usb
        else:
            link = Lan(int(line.split()[1]))
        others = None
        if args.phones > 1:
            others = [sys.executable, str(Path(__file__).with_name("fake_phone.py")), "--port", line.split()[1],
                      "--phones", str(args.phones - 1), "--seconds", str(args.seconds - 0.5)]
        touches, sent, trips = play(args, mode, link, others)
        ticks = [l.split()[1:] for l in game.stdout.read().splitlines() if l.startswith("TICK ")]
        game.wait()
        arrivals = {}
        for row in Path(log).read_text().splitlines()[1:]:
            arrival, seq, _, peer, name = row.split(",")[:5]
            # The other phones come over the network.
            if name != "lan" if usb else peer == link.address:
                arrivals.setdefault(int(seq), int(arrival))
    # Both ends run here, but count from different zeros. The quickest replies pin that down.
    quick = sorted(trips.items(), key=lambda t: t[1])[:20]
    offset = quantile([arrivals[s] - sent[s][0] - trip / 2 for s, trip in quick if s in arrivals], 0.5)
    first = {}
    for seq, (_, touch) in sorted(sent.items()):
        if seq in arrivals:
            first.setdefault(touch, arrivals[seq])
    received = [first[t] - offset - at for t, at in touches.items() if t in first]
    used, wanted = [], sorted(touches)
    for at, value in ticks:
        while wanted and wanted[0] <= int(value):
            used.append(int(at) - offset - touches[wanted.pop(0)])
    report(args, mode, "received", received)
    report(args, mode, "used", used)
    report(args, mode, "round trip", list(trips.values()))


def report(args, mode, what, values):
    # One write a line, as two runs print at once.
    if values:
        print(f"{args.link:4} {mode:5} {what:11} n={len(values):5}  p50 {quantile(values, .5) / 1000:6.2f}  "
              f"p95 {quantile(values, .95) / 1000:6.2f}  p99 {quantile(values, .99) / 1000:6.2f} ms", flush=True)


def play(args, mode, link, others=None):
    rng = random.Random(265)
    session = rng.getrandbits(64) | 1
    touches, sent, trips = {}, {}, {}
    running = True

    def listen():
        while running:
            try:
                data = link.receive()
            except socket.timeout:
                continue
            except (ConnectionError, OSError):
                return
            at = now_us()
            _, _, kind, seq, stamp, _, _ = ECHO.unpack_from(data)
            if kind == 2:
                trips.setdefault(seq, at - stamp)

    threading.Thread(target=listen, daemon=True).start()
    start = now_us() + 100_000
    events = []
    at = start + 200_000
    while at < start + args.seconds * 1_000_000:
        events.append((at, 1, "touch"))
        at += int(rng.uniform(12_000, 20_000))
    events += [(start + i * 10_000, 0, "tick") for i in range(args.seconds * 100)]
    heapq.heapify(events)
    if others:
        # After this phone's first packets, so that it is player 1.
        def join():
            time.sleep(0.25)
            done = subprocess.run(others, capture_output=True, text=True)
            print("".join(f"{args.link:4} {mode:5} other {line}\n" for line in done.stdout.splitlines()), end="", flush=True)

        joined = threading.Thread(target=join)
        joined.start()
    seq = touch = 0
    event_at = start

    def send(again=None):
        nonlocal seq
        if again:
            link.send(again)
            return again
        seq += 1
        at = now_us()
        packet = HEADER.pack(0x5052, 1, 1, seq, at, 0.0, touch / SCALE, 0.0, 0, 0.0, 0.0, 1.0)
        if mode == "now":
            packet += TRAILER.pack(session, LINK_IDS[args.link], 0, 0, event_at, 0)
        sent[seq] = (at, touch)
        link.send(packet)
        return packet

    while events:
        at, _, what = heapq.heappop(events)
        # A sleep can end almost 1 ms late on a Mac, which would count as delay.
        while (left := at - now_us()) > 0:
            if left > 3000:
                time.sleep((left - 2700) / 1e6)
        if what == "touch":
            touch += 1
            event_at = at
            touches[touch] = at
            if mode == "now":
                packet = send()
                heapq.heappush(events, (at + 3000, 2, packet))
        elif what == "tick":
            send()
        else:
            send(what)
    time.sleep(0.3)
    running = False
    if others:
        joined.join()
    return touches, sent, trips


def main():
    root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--repo", default=str(root), help="the checkout whose game to measure")
    parser.add_argument("--godot", default=os.environ.get("GODOT") or "godot")
    parser.add_argument("--link", choices=LINK_IDS, default="lan")
    parser.add_argument("--send", choices=["tick", "now", "both"], default="both")
    parser.add_argument("--seconds", type=int, default=12)
    parser.add_argument("--phones", type=int, default=1, help="how many phones send at once; only the first is measured")
    args = parser.parse_args()
    args.scratch = str(root / "logs")
    Path(args.scratch).mkdir(exist_ok=True)
    if args.send == "both":
        # Two processes, as threads of one would hold each other up.
        runs = [subprocess.Popen([sys.executable, __file__, *sys.argv[1:], "--send", mode]) for mode in ["tick", "now"]]
        sys.exit(max([r.wait() for r in runs]))
    # Lets the thread that reads replies in quickly while the sender waits.
    sys.setswitchinterval(1e-5)
    run(args, args.send)


if __name__ == "__main__":
    main()
