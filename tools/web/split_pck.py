#!/usr/bin/env python3
"""Splits an exported web pack into a core pack and the packs the page loads later.

    split_pck.py [--models <model dependencies>] <manifest> <pack> [<pack>...]

The web build holds its whole pack in memory and downloads it before the game
starts. Most of it isn't needed to reach the menu: the sounds play from the first
drive, the detailed GT3 RS loads on selection, the other skies and venue sizes when
they're chosen. tools/web/packs.json lists those as named packs, each a set of
source files (globs relative to res://, matched against whole paths). This moves
them out of <pack> into <pack stem>.<name>.pck beside it (index.pck ->
index.drive.pck...), and leaves everything else in <pack>: scripts, project
settings, the class and UID caches, and any file no pack names.

A source file takes along what the export made of it: its .import or .remap file
and the files those point at (res://.godot/imported/..., res://.godot/exported/...).
Scripts and shaders always stay in the core, since the game resolves classes and
compiles shaders from it. Entries are copied byte for byte with their MD5 and flags,
so a pack rewritten file by file after the export splits the same way.

The core pack gets one more file, res://web_packs.json: each pack's source files,
so the game knows what to wait for (scripts/web/web_content.gd), plus the load
order for deferred models when supplied by model_deps.gd. The pack membership
also goes in <pack>.split.json for tools/web/pack_check.gd, which checks that
nothing left in the core refers to a file that moved.
"""
import argparse
import fnmatch
import hashlib
import json
import os
import re
import struct
import sys

MAGIC = 0x43504447  # "GDPC"
PACK_DIR_ENCRYPTED = 1 << 0
PACK_REL_FILEBASE = 1 << 1
PACK_SPARSE_BUNDLE = 1 << 2
PADDING = 16  # PCK_PADDING in editor_export_platform.cpp
HEADER = 104  # magic, 4 versions, flags, file base, directory offset, 64 reserved bytes
CORE_LIST = "res://web_packs.json"
# Never moved: the game needs them to run at all.
KEEP = (".gd", ".gdc", ".gdshader", ".gdshaderinc", ".gdextension", ".cfg", ".binary", ".bin")
TARGET = re.compile(r'^(?:path|path\.\w+|dest_files)\s*=\s*(.+)$', re.M)


class Pack:
    def __init__(self, path):
        with open(path, "rb") as f:
            self.data = f.read()
        magic, self.version, self.major, self.minor, self.patch, self.flags, self.file_base, dir_offset = \
            struct.unpack_from("<IIIIIIQQ", self.data, 0)
        if magic != MAGIC:
            sys.exit("split_pck: %s isn't a Godot pack" % path)
        if self.version < 3:
            sys.exit("split_pck: %s is pack version %d; this reads 3 and 4" % (path, self.version))
        if self.flags & (PACK_DIR_ENCRYPTED | PACK_SPARSE_BUNDLE):
            sys.exit("split_pck: %s is encrypted or sparse" % path)
        count, = struct.unpack_from("<I", self.data, dir_offset)
        at = dir_offset + 4
        self.entries = []
        for _ in range(count):
            n, = struct.unpack_from("<I", self.data, at)
            at += 4
            name = self.data[at:at + n].rstrip(b"\0").decode()
            at += n
            ofs, size = struct.unpack_from("<QQ", self.data, at)
            at += 16
            md5 = self.data[at:at + 16]
            at += 16
            flags, = struct.unpack_from("<I", self.data, at)
            at += 4
            # Godot stores paths without "res://" (and reads both).
            self.entries.append({"path": name, "res": name if name.startswith("res://") else "res://" + name,
                                 "ofs": self.file_base + ofs, "size": size, "md5": md5, "flags": flags})
        self.by_path = {e["res"]: e for e in self.entries}

    def text(self, path):
        e = self.by_path[path]
        return self.data[e["ofs"]:e["ofs"] + e["size"]].decode("utf-8", "replace")

    def write(self, path, entries):
        """A pack of `entries` (from this one, or with "bytes" of their own)."""
        pad = lambda n: (PADDING - n % PADDING) % PADDING
        body = bytearray()
        placed = []
        base = HEADER + pad(HEADER)
        for e in entries:
            blob = e["bytes"] if "bytes" in e else self.data[e["ofs"]:e["ofs"] + e["size"]]
            placed.append((e, len(body), len(blob)))
            body += blob
            body += b"\0" * pad(len(body))
        directory = bytearray(struct.pack("<I", len(entries)))
        for e, ofs, size in placed:
            name = e["path"].encode()
            name += b"\0" * ((4 - len(name) % 4) % 4)
            directory += struct.pack("<I", len(name)) + name + struct.pack("<QQ", ofs, size) + e["md5"] + struct.pack("<I", e["flags"])
        dir_offset = base + len(body)
        head = struct.pack("<IIIIIIQQ", MAGIC, self.version, self.major, self.minor, self.patch, self.flags | PACK_REL_FILEBASE, base, dir_offset)
        head += b"\0" * (base - len(head))
        tmp = path + ".tmp"
        with open(tmp, "wb") as f:
            f.write(head)
            f.write(body)
            f.write(directory)
        os.replace(tmp, path)


def sources(pack):
    """Each source file (res://...) and the pack entries that belong to it."""
    out = {}
    owner = {}
    for e in pack.entries:
        p = e["res"]
        for ext in (".import", ".remap", ".uid"):
            if p.endswith(ext) and not p.startswith("res://.godot/"):
                src = p[:-len(ext)]
                out.setdefault(src, []).append(p)
                if ext != ".uid":
                    for m in TARGET.finditer(pack.text(p)):
                        for target in re.findall(r'"(res://[^"]+)"', m.group(1)):
                            if target in pack.by_path:
                                if owner.get(target, src) != src:
                                    sys.exit("split_pck: %s belongs to both %s and %s" % (target, owner[target], src))
                                owner[target] = src
                                out[src].append(target)
                break
        else:
            if not p.startswith("res://.godot/"):
                out.setdefault(p, []).append(p)
    return out


def split(manifest, path, models=None):
    pack = Pack(path)
    if CORE_LIST in pack.by_path:
        sys.exit("split_pck: %s is already split" % path)
    srcs = sources(pack)
    taken = {}
    plan = {}
    for spec in manifest["packs"]:
        name = spec["name"]
        if not re.fullmatch(r"[a-z0-9-]+", name):
            sys.exit("split_pck: pack names are lowercase letters, digits and dashes: %r" % name)
        mine = []
        for pattern in spec["files"]:
            hits = [s for s in srcs if fnmatch.fnmatchcase(s, "res://" + pattern)]
            if not hits:
                sys.exit("split_pck: %s: %r matches nothing in %s" % (name, pattern, os.path.basename(path)))
            for s in hits:
                if s.endswith(KEEP) or s == "res://project.godot":
                    sys.exit("split_pck: %s: %s has to stay in the core pack" % (name, s))
                if s in taken and taken[s] != name:
                    sys.exit("split_pck: %s is in both %s and %s" % (s, taken[s], name))
                if s not in taken:
                    taken[s] = name
                    mine.append(s)
        plan[name] = sorted(mine)
    moved = {}
    for s, name in taken.items():
        for p in srcs[s]:
            moved[p] = name
    core = [e for e in pack.entries if e["res"] not in moved]
    # Only deferred models need pacing. Keep source paths (including .import
    # and .remap sources) in load order, and skip incomplete exports.
    listing = {"packs": plan}
    if models:
        listing["model_deps"] = {model: deps for model, deps in models.items()
                                 if model in taken and deps and all(dep in srcs for dep in deps)}
    listing = json.dumps(listing, indent=1, sort_keys=True).encode()
    core.append({"path": CORE_LIST[len("res://"):], "bytes": listing, "size": len(listing), "md5": hashlib.md5(listing).digest(), "flags": 0})
    stem = path[:-len(".pck")]
    written = []
    for spec in manifest["packs"]:
        name = spec["name"]
        out = "%s.%s.pck" % (stem, name)
        entries = [e for e in pack.entries if moved.get(e["res"]) == name]
        pack.write(out, entries)
        written.append((name, out, sum(e["size"] for e in entries), len(plan[name])))
    pack.write(path, core)
    with open(path + ".split.json", "w") as f:
        json.dump({"core": os.path.basename(path), "order": [n for n, _, _, _ in written],
                   "phones_on_demand": [p["name"] for p in manifest["packs"] if p.get("phones_on_demand")],
                   "packs": plan}, f, indent=1)
    total = sum(e["size"] for e in pack.entries)
    print("split_pck: %s %.1f MB -> core %.1f MB, %s" % (
        os.path.basename(path), total / 1e6, sum(e["size"] for e in core) / 1e6,
        ", ".join("%s %.1f MB (%d files)" % (n, size / 1e6, files) for n, _, size, files in written)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--models")
    parser.add_argument("manifest")
    parser.add_argument("packs", nargs="+")
    args = parser.parse_args()
    models = {}
    if args.models:
        with open(args.models) as f:
            models = json.load(f)
    with open(args.manifest) as f:
        manifest = json.load(f)
    for path in args.packs:
        split(manifest, path, models)


if __name__ == "__main__":
    main()
