import argparse
import socket
import struct
import time

MAGIC = 0x5052
INPUT = struct.Struct("<HBBIQfffI")
HAPTICS = struct.Struct("<HBBIffffffffffffIfIfIIfIII")
FIELDS = ["seq", "load", "understeer", "front_slip", "rear_slip", "wheelspin", "lock", "curb", "curb_hz", "grass", "road", "rpm", "engine", "bump_count", "bump", "landing_count", "landing", "shift_count", "flags", "master", "curb_hits", "offtrack", "rejoin"]


def main():
    parser = argparse.ArgumentParser(description="Drive the game with a scripted input and print the haptic cues it streams back.")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=47800)
    parser.add_argument("--seconds", type=float, default=8.0)
    args = parser.parse_args()
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setblocking(False)
    start = time.monotonic()
    next_send = start
    next_print = start + 0.5
    seq = 0
    frames = 0
    last = None
    while time.monotonic() - start < args.seconds:
        now = time.monotonic()
        t = now - start
        if now >= next_send:
            seq += 1
            throttle = 1.0 if 0.5 < t < 5.0 else 0.0
            steer = 0.6 if 3.0 < t < 5.0 else 0.0
            brake = 1.0 if t > 5.5 else 0.0
            sock.sendto(INPUT.pack(MAGIC, 1, 1, seq, time.monotonic_ns() // 1000, steer, throttle, brake, 0), (args.host, args.port))
            next_send += 0.01
        try:
            while True:
                data = sock.recv(256)
                if len(data) >= 96 and data[3] == 5:
                    last = dict(zip(FIELDS, HAPTICS.unpack_from(data)[3:]))
                    frames += 1
        except BlockingIOError:
            pass
        if now >= next_print and last:
            next_print += 0.5
            print(f"t={t:4.1f} " + " ".join(f"{k}={last[k]:.2f}" if isinstance(last[k], float) else f"{k}={last[k]}" for k in ["load", "understeer", "front_slip", "rear_slip", "wheelspin", "lock", "rpm", "engine", "curb", "grass", "curb_hits", "offtrack", "rejoin", "shift_count"]))
        time.sleep(0.001)
    print(f"haptic frames received: {frames} ({frames / args.seconds:.0f}/s)")


if __name__ == "__main__":
    main()
