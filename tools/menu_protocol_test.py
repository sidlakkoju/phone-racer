#!/usr/bin/env python3
import json
import socket
import struct
import sys
import time

MAGIC = 0x5052
LIMIT = 1200


def header(kind):
    return struct.pack("<HBB", MAGIC, 1, kind)


class Phone:
    def __init__(self, port):
        self.addr = ("127.0.0.1", port)
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.settimeout(0.05)
        self.seq = 0
        self.failures = 0
        self.biggest = 0
        self.last_menu = None

    def check(self, ok, what):
        print(("PASS  " if ok else "FAIL  ") + what)
        if not ok:
            self.failures += 1

    def command(self, msg):
        self.sock.sendto(header(4) + json.dumps(msg).encode(), self.addr)

    def input(self, buttons=0):
        self.seq += 1
        body = struct.pack("<IQ", self.seq, int(time.time() * 1e6)) + struct.pack("<fffI", 0.0, 0.0, 0.0, buttons)
        self.sock.sendto(header(1) + body, self.addr)

    def drain(self, seconds):
        out = []
        end = time.time() + seconds
        while time.time() < end:
            try:
                data, _ = self.sock.recvfrom(65536)
            except socket.timeout:
                continue
            self.biggest = max(self.biggest, len(data))
            magic, version, kind = struct.unpack("<HBB", data[:4])
            if magic != MAGIC:
                continue
            if kind in (3, 6, 7):
                body = json.loads(data[4:].decode())
                out.append((kind, len(data), body))
                if kind == 7:
                    self.last_menu = body
        return out

    def ask(self, msg, wait=0.25):
        sent = time.time()
        self.command(msg)
        got = self.drain(wait)
        menus = [m for m in got if m[0] == 7]
        latency = time.time() - sent
        return (menus[-1][2] if menus else None), menus, latency


def main():
    port = int(open(sys.argv[1]).read().strip())
    p = Phone(port)
    p.drain(0.2)
    state, menus, _ = p.ask({"op": "menu_screen", "to": "car"})
    p.check(state is not None and state["screen"] == "car", "menu_screen car answered with type 7 screen=car")
    keys = {"screen", "car", "paint", "track", "lighting", "mode", "ai_level", "opponents", "laps", "graphics", "rev"}
    p.check(state is not None and keys <= set(state), "type 7 carries every field")
    rev0 = state["rev"] if state else 0
    start = time.time()
    state, _, _ = p.ask({"op": "menu_set", "key": "car", "value": "classic"}, 0.0)
    while (state is None or state.get("car") != "classic") and time.time() - start < 1.0:
        got = p.drain(0.01)
        for kind, _, body in got:
            if kind == 7:
                state = body
    took = (time.time() - start) * 1000
    p.check(state is not None and state["car"] == "classic" and state["rev"] > rev0, "menu_set car=classic applied, rev increased")
    p.check(took < 100, "reply within 100 ms (%.0f ms)" % took)
    state, _, _ = p.ask({"op": "menu_set", "key": "car", "value": "roadster"})
    p.check(state is not None and state["car"] == "classic", "roadster is not selectable")
    state, _, _ = p.ask({"op": "menu_set", "key": "paint", "value": 3})
    p.check(state is not None and state["paint"] == 3, "paint 3")
    state, _, _ = p.ask({"op": "menu_set", "key": "track", "value": "ground"})
    p.check(state is not None and state["track"] == "ground" and state["mode"] == "free", "track ground forces free drive")
    state, _, _ = p.ask({"op": "menu_set", "key": "mode", "value": "race"})
    p.check(state is not None and state["mode"] == "free", "race refused on the test ground")
    state, _, _ = p.ask({"op": "menu_set", "key": "track", "value": "circuit"})
    for key, value in [("mode", "hotlap"), ("lighting", 1), ("ai_level", 4), ("opponents", 5), ("laps", 4), ("graphics", 1), ("lighting", 0), ("graphics", 2)]:
        state, _, _ = p.ask({"op": "menu_set", "key": key, "value": value}, 0.6 if key == "graphics" else 0.25)
        p.check(state is not None and state[key] == value, "menu_set %s=%s" % (key, value))
    for screen in ["track", "mode", "car"]:
        state, _, _ = p.ask({"op": "menu_screen", "to": screen})
        p.check(state is not None and state["screen"] == screen, "menu_screen %s" % screen)
    got = p.drain(2.5)
    beats = [m for m in got if m[0] == 7]
    p.check(len(beats) >= 2, "heartbeat type 7 about once a second (%d in 2.5 s)" % len(beats))
    for _ in range(20):
        p.input()
        time.sleep(0.01)
    got = p.drain(0.6)
    states = [m[2] for m in got if m[0] == 6]
    p.check(any(s.get("menu") == "car" for s in states), "type 6 state carries menu=car")
    state, _, _ = p.ask({"op": "menu_set", "key": "mode", "value": "race"})
    p.ask({"op": "menu_set", "key": "opponents", "value": 2})
    state, menus, _ = p.ask({"op": "menu_start"}, 0.5)
    p.check(state is not None and state["screen"] == "", "menu_start leaves the menu (screen \"\")")
    for _ in range(20):
        p.input()
        time.sleep(0.01)
    got = p.drain(0.6)
    states = [m[2] for m in got if m[0] == 6]
    p.check(any(s.get("menu") == "" and s.get("race") for s in states), "type 6: menu empty and a race running")
    state, _, _ = p.ask({"op": "menu_set", "key": "car", "value": "gt3rs"})
    p.check(state is not None and state["car"] == "classic", "menu_set ignored outside the menu")
    state, _, _ = p.ask({"op": "menu_open"}, 0.5)
    p.check(state is not None and state["screen"] == "car", "menu_open returns to the car step")
    p.ask({"op": "menu_set", "key": "car", "value": "gt3rs"})
    p.ask({"op": "menu_set", "key": "paint", "value": 0})
    p.ask({"op": "menu_set", "key": "opponents", "value": 7})
    p.ask({"op": "menu_set", "key": "laps", "value": 3})
    state, _, _ = p.ask({"op": "schema"}, 0.5)
    p.check(p.biggest <= LIMIT, "largest packet %d bytes (limit %d)" % (p.biggest, LIMIT))
    print("menu_protocol_test: %d failures" % p.failures)
    sys.exit(1 if p.failures else 0)


if __name__ == "__main__":
    main()
