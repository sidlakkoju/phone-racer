import argparse
import json
import select
import socket
import struct
import time

MAGIC = 0x5052
VERSION = 1
TYPE_INPUT = 1
TYPE_ECHO = 2
TYPE_COMMAND = 4
TYPE_STATE = 6
TYPE_MENU = 7
MAX_PACKET = 1200
SCREENS = ["car", "track", "mode"]


def header(kind):
    return struct.pack("<HBB", MAGIC, VERSION, kind)


def main():
    parser = argparse.ArgumentParser(description="Pretend to be a Mac with the front-end menu, for testing the phone app.")
    parser.add_argument("--port", type=int, default=47800)
    parser.add_argument("--control-port", type=int, default=47899, help="UDP port for JSON commands that act like Mac-side input")
    parser.add_argument("--catalog", help="catalog.json to validate ids against")
    parser.add_argument("--no-menu", action="store_true", help="act like an older Mac: no type 7, no menu field in type 6")
    parser.add_argument("--start", default="car", help="initial screen, or empty for in-game")
    args = parser.parse_args()

    catalog = json.load(open(args.catalog)) if args.catalog else {"cars": [], "tracks": []}
    cars = [c["id"] for c in catalog.get("cars", [])] or ["gt3rs"]
    tracks = [t["id"] for t in catalog.get("tracks", [])] or ["circuit"]
    state = {
        "screen": "" if args.no_menu else args.start,
        "car": cars[0], "paint": 0, "track": tracks[0], "lighting": 0,
        "mode": "race", "ai_level": 3, "opponents": 11, "laps": 3, "graphics": 2, "rev": 1,
    }
    paused = False
    pause_held = False

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("0.0.0.0", args.port))
    control = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    control.bind(("127.0.0.1", args.control_port))
    peer = None
    last_menu = 0.0
    last_state = 0.0
    inputs = 0
    print(f"mock Mac on UDP {args.port}, control on {args.control_port}", flush=True)

    def send(kind, body):
        if peer is None:
            return
        data = header(kind) + json.dumps(body, separators=(",", ":")).encode()
        assert len(data) <= MAX_PACKET, len(data)
        sock.sendto(data, peer)

    def send_menu():
        nonlocal last_menu
        if args.no_menu:
            return
        send(TYPE_MENU, state)
        last_menu = time.monotonic()

    def apply(msg, source):
        nonlocal paused
        op = msg.get("op")
        before = dict(state)
        if op == "menu_set":
            key, value = msg.get("key"), msg.get("value")
            if key in state and key not in ("screen", "rev"):
                if key == "car" and value not in cars:
                    print(f"  rejected unknown car {value}", flush=True)
                elif key == "track" and value not in tracks:
                    print(f"  rejected unknown track {value}", flush=True)
                else:
                    state[key] = value
                    if key == "car":
                        state["paint"] = 0
        elif op == "menu_screen" and msg.get("to") in SCREENS:
            state["screen"] = msg["to"]
        elif op == "menu_start":
            state["screen"] = ""
            paused = False
        elif op == "menu_open":
            state["screen"] = "car"
            paused = False
        elif op == "pause":
            paused = not paused
        else:
            return False
        if state != before:
            state["rev"] += 1
        print(f"{source}: {json.dumps(msg)} -> rev {state['rev']} screen '{state['screen']}'", flush=True)
        if not args.no_menu and op.startswith("menu_"):
            send_menu()
        return True

    while True:
        ready, _, _ = select.select([sock, control], [], [], 0.05)
        for s in ready:
            data, addr = s.recvfrom(4096)
            if s is control:
                try:
                    apply(json.loads(data), "mac")
                except (ValueError, AttributeError) as e:
                    print(f"bad control message: {e}", flush=True)
                continue
            if len(data) < 4:
                continue
            magic, _, kind = struct.unpack_from("<HBB", data)
            if magic != MAGIC:
                continue
            if kind == TYPE_INPUT and len(data) >= 32:
                if peer != addr:
                    print(f"phone at {addr}", flush=True)
                    peer = addr
                inputs += 1
                buttons = struct.unpack_from("<I", data, 28)[0]
                if buttons & 2 and not pause_held:
                    paused = not paused
                pause_held = bool(buttons & 2)
                echo = bytearray(24)
                struct.pack_into("<HBBIQ", echo, 0, MAGIC, VERSION, TYPE_ECHO, struct.unpack_from("<I", data, 4)[0], struct.unpack_from("<Q", data, 8)[0])
                sock.sendto(bytes(echo), addr)
            elif kind == TYPE_COMMAND:
                try:
                    msg = json.loads(data[4:])
                except ValueError:
                    continue
                if not apply(msg, "phone"):
                    print(f"phone (other op): {json.dumps(msg)}", flush=True)
        now = time.monotonic()
        if peer is not None and state["screen"] and now - last_menu > 1.0:
            send_menu()
        if peer is not None and now - last_state > 0.5:
            body = {"paused": paused, "rewinding": False, "history": 12.0, "race": False, "frozen_after_rewind": False,
                    "line": False, "ai_text": "", "watching": "", "overlay": False, "hot_lap": False}
            if not args.no_menu:
                body["menu"] = state["screen"]
            send(TYPE_STATE, body)
            last_state = now


if __name__ == "__main__":
    main()
