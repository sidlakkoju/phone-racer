#!/usr/bin/env python3
"""Names the web build's big files after their content, so they can be cached for good.

    hash_names.py lib <web game dir>            before the export: the Rust library
    hash_names.py finish <out dir> <signal>     after it: the engine, packs and config
    hash_names.py gzip <out dir>                regenerate boot companions on a hashed export

GitHub Pages serves every file for 10 minutes and then revalidates it with an ETag
that changes on every deploy, so each deploy re-downloaded all ~150 MB. With the
content in the name, the service worker (game/web/sw.js) can keep a file until a
build changes it, and a page always gets files from one build.

- The Rust library: Godot opens it by its file name, from the .gdextension in the
  pack, so the web copy of the project (build/web-game) gets a hashed copy of it
  and a .gdextension that names it; the export then lists it in the page's config.
- The engine (index.wasm, index.side.wasm, index.js and its audio worklets) is
  found from one base name, so its files share a hash of all of them:
  index.<hash>.wasm and so on, with the config's "executable" set to index.<hash>.
- The packs: index.<hash>.pck is the config's mainPack; index.mobile.<hash>.pck
  goes in config.js, which shell.html reads, and so do the packs split off them
  (split_pck.py): index.<name>.<hash>.pck, index.mobile.<name>.<hash>.pck and so on.
- config.js becomes config.<hash>.js, and the page's fonts and car picture get
  their hash too, so the loading screen draws without asking the network.
- Each boot file gets a gzip companion, <file>.gz.bin. A core pack's is cut into
  parts that decompress on their own, listed in <pack>.parts.json, so a returning
  player's service worker downloads only the parts a build changed.
index.html, sw.js, the manifest and the icons keep their names.
"""
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import struct
import sys
import zlib

import split_pck

LIB = "racer_godot.wasm"
# The main packs a build can have, by the key shell.html picks their split-off packs with.
SPLIT_VARIANTS = [("desktop", "index"), ("mobile", "index.mobile")]
ENGINE = ["wasm", "side.wasm", "js", "audio.worklet.js", "audio.position.worklet.js"]
# Files shell.html refers to by name.
PAGE_FILES = ["fonts/RoadsterDisplay.ttf", "fonts/InterTight.ttf", "fonts/JetBrainsMono.ttf", "roadster.png"]
# Only initial downloads. Keep in sync with BOOT in game/web/sw.js.
BOOT = re.compile(r"(?:index\.[0-9a-f]{16}\.(?:side\.)?wasm|racer_godot\.[0-9a-f]{16}\.wasm|index\.(?:mobile\.)?[0-9a-f]{16}\.pck)")


CORE_PACK = re.compile(r"index\.(?:mobile\.)?[0-9a-f]{16}\.pck")
# A packed file at least this large is a part of its own.
PART_BYTES = 32 * 1024
# What sw.js expects before the first part (and an empty block, the CRC and the size after the last).
GZIP_HEADER = b"\x1f\x8b\x08\0\0\0\0\0\0\xff"


def part_cuts(pack):
    """Offsets that split a pack into parts: large files alone, small neighbours together."""
    size = len(pack.data)
    entries = sorted(pack.entries, key=lambda e: e["ofs"])
    cuts = {0, size}
    for i, e in enumerate(entries):
        if e["size"] >= PART_BYTES:
            # Up to the next file, so the padding stays with the file before it.
            end = entries[i + 1]["ofs"] if i + 1 < len(entries) else e["ofs"] + e["size"]
            cuts |= {e["ofs"], end}
    return sorted(cuts)


def pack_gzip(path):
    """An ordinary gzip file, with a full flush after each part so any run of parts
    can be decompressed without the ones before it. <pack>.parts.json has the size
    of each part, its compressed size and the first 128 bits of its SHA-256."""
    pack = split_pck.Pack(path)
    data = memoryview(pack.data)
    cuts = part_cuts(pack)
    deflate = zlib.compressobj(6, zlib.DEFLATED, -zlib.MAX_WBITS)
    parts = []
    with open(path + ".gz.bin", "wb") as dst:
        dst.write(GZIP_HEADER)
        for start, end in zip(cuts, cuts[1:]):
            part = data[start:end]
            packed = deflate.compress(part) + deflate.flush(zlib.Z_FULL_FLUSH)
            dst.write(packed)
            parts.append([len(part), len(packed), hashlib.sha256(part).hexdigest()[:32]])
        dst.write(deflate.flush() + struct.pack("<II", zlib.crc32(data), len(data) & 0xffffffff))
    with open(path + ".parts.json", "w") as f:
        json.dump({"size": len(data), "parts": parts}, f, separators=(",", ":"))


def boot_gzip(out):
    """Pages serves these as opaque bytes. Keep originals for clients without a worker."""
    for name in sorted(os.listdir(out)):
        if not BOOT.fullmatch(name):
            continue
        path = os.path.join(out, name)
        if CORE_PACK.fullmatch(name):
            pack_gzip(path)
        else:
            with open(path, "rb") as src, open(path + ".gz.bin", "wb") as dst:
                # Don't embed timestamps or local paths in the compressed data.
                with gzip.GzipFile(filename="", fileobj=dst, mode="wb", compresslevel=6, mtime=0) as gz:
                    shutil.copyfileobj(src, gz, 1 << 20)
        print("  %s.gz.bin (%d -> %d bytes)" % (name, os.path.getsize(path), os.path.getsize(path + ".gz.bin")))


def digest(*paths):
    h = hashlib.sha256()
    for path in paths:
        with open(path, "rb") as f:
            for block in iter(lambda: f.read(1 << 20), b""):
                h.update(block)
    return h.hexdigest()[:16]


def hashed(name, h):
    """index.mobile.pck -> index.mobile.<h>.pck"""
    stem, ext = name.rsplit(".", 1)
    return "%s.%s.%s" % (stem, h, ext)


def lib(copy):
    src = os.path.join(copy, "bin", LIB)
    name = hashed(LIB, digest(src))
    shutil.copy2(src, os.path.join(copy, "bin", name))
    path = os.path.join(copy, "racer.gdextension")
    text = open(path).read()
    new = re.sub(r'^(web\.[\w.]+ = "res://bin/)[^"]*(")$', lambda m: m.group(1) + name + m.group(2), text, flags=re.M)
    if new == text and name not in text:
        sys.exit("hash_names: no web library in racer.gdextension")
    open(path, "w").write(new)
    print("web library: " + name)


def fix_preloader(script):
    # Godot 4.8 drops the promise in ReadableStream.start. Return it so a
    # rejected read errors the stream, letting arrayBuffer() reach Godot's
    # bounded retry. Leave other templates and upstream fixes alone.
    start = b"start: function (controller) {\n\t\t\t\t"
    body = (b"onloadprogress(reader, controller).then(function () {\n"
            b"\t\t\t\t\tcontroller.close();\n\t\t\t\t});\n\t\t\t},")
    js = script.read_bytes()
    if js.count(start + body) == 1:
        script.write_bytes(js.replace(start + body, start + b"return " + body))


def finish(out, signal):
    def rename(old, new):
        os.rename(os.path.join(out, old), os.path.join(out, new))
        return new

    fix_preloader(Path(out) / "index.js")
    engine = digest(*(os.path.join(out, "index." + part) for part in ENGINE))
    exe = "index." + engine
    for part in ENGINE:
        rename("index." + part, exe + "." + part)
    def pack(name):
        return rename(name, hashed(name, digest(os.path.join(out, name))))

    main_pack = pack("index.pck")
    mobile = pack("index.mobile.pck")
    # The packs split off the main ones (split_pck.py), in the order the page fetches
    # them, each in a version for every main pack (index.<name>.pck, index.mobile.<name>.pck...).
    packs = []
    later = []
    split = os.path.join(out, "index.pck.split.json")
    if os.path.exists(split):
        with open(split) as f:
            plan = json.load(f)
        for name in plan["order"]:
            entry = {"name": name, "phones_on_demand": name in plan.get("phones_on_demand", [])}
            for key, stem in SPLIT_VARIANTS:
                file = pack("%s.%s.pck" % (stem, name))
                later.append(file)
                entry[key] = {"file": file, "size": os.path.getsize(os.path.join(out, file))}
            packs.append(entry)
        for _, stem in SPLIT_VARIANTS:
            os.remove(os.path.join(out, stem + ".pck.split.json"))

    config = "window.phoneRacerConfig = %s;\n" % json.dumps({
        "signal": signal,
        "mobilePack": {"file": mobile, "size": os.path.getsize(os.path.join(out, mobile))},
        "packs": packs,
    })
    config_name = "config.%s.js" % hashlib.sha256(config.encode()).hexdigest()[:16]
    with open(os.path.join(out, config_name), "w") as f:
        f.write(config)

    page = os.path.join(out, "index.html")
    html = open(page).read()
    match = re.search(r"^const GODOT_CONFIG = (.*);$", html, flags=re.M)
    if not match:
        sys.exit("hash_names: no GODOT_CONFIG in index.html")
    godot = json.loads(match.group(1))
    godot["executable"] = exe
    godot["mainPack"] = main_pack
    godot["fileSizes"] = {
        exe + ".wasm": os.path.getsize(os.path.join(out, exe + ".wasm")),
        main_pack: os.path.getsize(os.path.join(out, main_pack)),
    }
    libs = godot.get("gdextensionLibs", [])
    if not any(re.fullmatch(r"racer_godot\.[0-9a-f]{16}\.wasm", name) for name in libs):
        sys.exit("hash_names: Godot did not export the Racer simulation library")
    for name in libs:
        if not re.search(r"\.[0-9a-f]{16}\.wasm$", name) or not os.path.exists(os.path.join(out, name)):
            sys.exit("hash_names: the export's library %s isn't hashed (hash_names.py lib)" % name)
    html = html[:match.start(1)] + json.dumps(godot, separators=(",", ":")) + html[match.end(1):]
    for old, new in (('src="index.js"', 'src="%s.js"' % exe), ('src="config.js"', 'src="%s"' % config_name)):
        if html.count(old) != 1:
            sys.exit("hash_names: expected one %s in index.html" % old)
        html = html.replace(old, new)
    page_files = []
    for name in PAGE_FILES:
        if '"%s"' % name not in html:
            sys.exit("hash_names: index.html doesn't use %s" % name)
        new = rename(name, hashed(name, digest(os.path.join(out, name))))
        html = html.replace('"%s"' % name, '"%s"' % new)
        page_files.append(new)
    with open(page, "w") as f:
        f.write(html)
    for name in [exe + ".*", main_pack, mobile] + later + [config_name] + libs + page_files:
        print("  " + name)
    boot_gzip(out)


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "lib":
        lib(sys.argv[2])
    elif len(sys.argv) == 4 and sys.argv[1] == "finish":
        finish(sys.argv[2], sys.argv[3])
    elif len(sys.argv) == 3 and sys.argv[1] == "gzip":
        boot_gzip(sys.argv[2])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
