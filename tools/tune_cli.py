import argparse
import json
import socket
import struct

MAGIC = 0x5052
VERSION = 1
TYPE_TUNING = 3
TYPE_COMMAND = 4


def request(sock, addr, message):
    sock.sendto(struct.pack("<HBB", MAGIC, VERSION, TYPE_COMMAND) + json.dumps(message).encode(), addr)
    data, _ = sock.recvfrom(65536)
    magic, version, kind = struct.unpack_from("<HBB", data)
    if magic != MAGIC or kind != TYPE_TUNING:
        raise RuntimeError("unexpected reply")
    return json.loads(data[4:].decode())


def main():
    parser = argparse.ArgumentParser(description="Read or change the game's tuning over UDP.")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=47800)
    parser.add_argument("--set", nargs=2, metavar=("NAME", "VALUE"))
    parser.add_argument("--default", metavar="NAME")
    args = parser.parse_args()

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(2.0)
    addr = (args.host, args.port)
    schema = request(sock, addr, {"op": "schema"})
    names = [row["n"] for row in schema["rows"]]
    reply = schema
    if args.set:
        reply = request(sock, addr, {"op": "set", "i": names.index(args.set[0]), "v": float(args.set[1])})
    elif args.default:
        reply = request(sock, addr, {"op": "default", "i": names.index(args.default)})
    for row, value in zip(schema["rows"], reply["v"]):
        marker = "*" if abs(value - row["d"]) > 1e-9 else " "
        print(f"{marker} {row['g']:<11} {row['n']:<22} {value:g}")
    print(f"{len(json.dumps(schema))} bytes of schema; status: {reply.get('status') or '-'}")


if __name__ == "__main__":
    main()
