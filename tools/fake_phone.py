import argparse
import math
import socket
import struct
import time

MAGIC = 0x5052
VERSION = 1
TYPE_INPUT = 1
TYPE_ECHO = 2
INPUT = struct.Struct("<HBBIQfffI")
ECHO = struct.Struct("<HBBIQII")


def now_us():
    return time.monotonic_ns() // 1000


def main():
    parser = argparse.ArgumentParser(description="Pretend to be the iPhone controller.")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=47800)
    parser.add_argument("--rate", type=float, default=100.0)
    parser.add_argument("--seconds", type=float, default=3.0)
    args = parser.parse_args()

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
            sock.sendto(INPUT.pack(MAGIC, VERSION, TYPE_INPUT, seq, now_us(), steer, throttle, brake, 0), (args.host, args.port))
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
