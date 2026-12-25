import argparse
import math
import random
import select
import socket
import struct
import time

MAGIC = 0x5052
VERSION = 1
TYPE_INPUT = 1
TYPE_ECHO = 2
INPUT = struct.Struct("<HBBIQfffIfff")
BUTTON_REAR_VIEW = 8
BUTTON_CAMERA_RESET = 16
BUTTON_NEXT_VIEW = 128
BUTTON_ORBIT = 32
BUTTON_GLANCE = 64
ECHO = struct.Struct("<HBBIQII")
TYPE_BUSY = 9
LINK_TRAILER = struct.Struct("<16xQBBHQq")
LINK_LAN = 2


def now_us():
    return time.monotonic_ns() // 1000


def percentile(values, q):
    values = sorted(values)
    return values[round(q * (len(values) - 1))]


def several(args):
    """Phones with sessions of their own, each steering and accelerating in its own rhythm."""
    socks = [socket.socket(socket.AF_INET, socket.SOCK_DGRAM) for _ in range(args.phones)]
    sessions = [random.getrandbits(64) | 1 for _ in socks]
    trips = [[] for _ in socks]
    busy = [0] * len(socks)
    sent = [0] * len(socks)
    period = 1.0 / args.rate
    start = time.monotonic()
    # Phones start one after another, so they get their seats in order, and stay out of step.
    due = [start + i * (0.05 + period / len(socks)) for i in range(len(socks))]
    end = start + args.seconds
    while (now := time.monotonic()) < end + 0.2:
        for i, sock in enumerate(socks):
            if not due[i] <= now < end:
                continue
            due[i] += period
            sent[i] += 1
            t = now - start
            steer = math.radians(20 + 10 * i) * math.sin(t * (0.8 + 0.4 * i) + i)
            throttle = 0.5 + 0.5 * math.sin(t * (1.0 + 0.5 * i) + i)
            brake = max(0.0, -math.sin(t * 0.7 + i))
            if args.still:
                steer = throttle = brake = 0.0
            at = now_us()
            packet = INPUT.pack(MAGIC, VERSION, TYPE_INPUT, sent[i], at, steer, throttle, brake, 0, 0.0, 0.0, 1.0)
            sock.sendto(packet + LINK_TRAILER.pack(sessions[i], LINK_LAN, 0, 0, at, 0), (args.host, args.port))
        # After the last packet, `due` is past, and only replies are left to wait for.
        wait = min(due) - time.monotonic() if now < end else 0.05
        for sock in select.select(socks, [], [], max(wait, 0.0))[0]:
            i = socks.index(sock)
            data = sock.recv(2048)
            kind = data[3]
            if kind == TYPE_ECHO:
                trips[i].append((now_us() - ECHO.unpack_from(data)[4]) / 1000.0)
            elif kind == TYPE_BUSY:
                busy[i] += 1
    for i, values in enumerate(trips):
        line = f"phone {i + 1}: sent {sent[i]}, {len(values)} echoes, {busy[i]} busy"
        if values:
            line += "  rtt p50 %.2f ms  p95 %.2f ms  max %.2f ms" % (percentile(values, 0.5), percentile(values, 0.95), max(values))
        print(line)


def main():
    parser = argparse.ArgumentParser(description="Pretend to be the iPhone controller.")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=47800)
    parser.add_argument("--rate", type=float, default=100.0)
    parser.add_argument("--seconds", type=float, default=3.0)
    parser.add_argument("--still", action="store_true", help="send no steering, throttle or brake")
    parser.add_argument("--orbit", type=float, default=0.0, metavar="DEG", help="hold the orbit button and swing the camera this many degrees over the run")
    parser.add_argument("--orbit-pitch", type=float, default=0.0, metavar="DEG", help="pitch change over the run while orbiting")
    parser.add_argument("--zoom", type=float, default=1.0, metavar="FACTOR", help="pinch to this zoom factor over the run while orbiting (above 1 zooms in)")
    parser.add_argument("--glance", action="store_true", help="mark the orbit as a glance, so the view springs back on release")
    parser.add_argument("--lock", action="store_true", help="act like the locked Look around button: hold orbit (no glance) until the end of the run or --unlock-at")
    parser.add_argument("--unlock-at", type=float, default=-1.0, metavar="S", help="with --lock, unlock at this time")
    parser.add_argument("--short", action="store_true", help="send the older 40-byte packet without the zoom field")
    parser.add_argument("--rear-view-at", type=float, default=-1.0, metavar="S", help="tap the rear-view button at this time")
    parser.add_argument("--reset-view-at", type=float, default=-1.0, metavar="S", help="tap the reset-view button at this time")
    parser.add_argument("--next-view-at", type=float, nargs="*", default=[], metavar="S", help="tap the next-view button at these times")
    parser.add_argument("--phones", type=int, default=0, metavar="N", help="act like N current iPhones at once; only --host, --port, --rate, --seconds and --still apply")
    args = parser.parse_args()
    if args.phones > 0:
        several(args)
        return

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setblocking(False)
    period = 1.0 / args.rate
    start = time.monotonic()
    next_send = start
    seq = 0
    rtts = []
    while time.monotonic() - start < args.seconds:
        t = time.monotonic() - start
        if time.monotonic() >= next_send:
            seq += 1
            steer = math.radians(45) * math.sin(t * 1.5)
            throttle = 0.5 + 0.5 * math.sin(t * 2.0)
            brake = max(0.0, -math.sin(t * 0.7))
            if args.still:
                steer = throttle = brake = 0.0
            buttons = 0
            yaw = pitch = 0.0
            zoom = 1.0
            hold = args.lock or args.orbit != 0.0 or args.orbit_pitch != 0.0 or args.zoom != 1.0
            if args.lock:
                end = args.unlock_at if args.unlock_at >= 0.0 else args.seconds + 1.0
            else:
                end = args.seconds - 0.3
            if hold and t < end:
                k = min(t / max(min(end, args.seconds) - 0.8, 0.1), 1.0)
                buttons |= BUTTON_ORBIT | (BUTTON_GLANCE if args.glance and not args.lock else 0)
                yaw = math.radians(args.orbit) * k
                pitch = math.radians(args.orbit_pitch) * k
                zoom = args.zoom ** k
            if 0.0 <= args.rear_view_at <= t < args.rear_view_at + 0.2:
                buttons |= BUTTON_REAR_VIEW
            if 0.0 <= args.reset_view_at <= t < args.reset_view_at + 0.2:
                buttons |= BUTTON_CAMERA_RESET
            if any(0.0 <= at <= t < at + 0.2 for at in args.next_view_at):
                buttons |= BUTTON_NEXT_VIEW
            packet = INPUT.pack(MAGIC, VERSION, TYPE_INPUT, seq, now_us(), steer, throttle, brake, buttons, yaw, pitch, zoom)
            sock.sendto(packet[:40] if args.short else packet, (args.host, args.port))
            next_send += period
        try:
            while True:
                data = sock.recv(64)
                magic, version, kind, echo_seq, echo_time, hold_us, _ = ECHO.unpack_from(data)
                if magic == MAGIC and kind == TYPE_ECHO:
                    rtts.append((now_us() - echo_time) / 1000.0)
        except BlockingIOError:
            pass
        time.sleep(0.0005)

    time.sleep(0.2)
    try:
        while True:
            data = sock.recv(64)
            rtts.append((now_us() - ECHO.unpack_from(data)[4]) / 1000.0)
    except BlockingIOError:
        pass

    print(f"sent {seq} packets, got {len(rtts)} echoes")
    if rtts:
        rtts.sort()
        p = lambda q: rtts[min(len(rtts) - 1, int(q * (len(rtts) - 1)))]
        print(f"rtt p50 {p(0.5):.2f} ms  p95 {p(0.95):.2f} ms  max {rtts[-1]:.2f} ms")


if __name__ == "__main__":
    main()
