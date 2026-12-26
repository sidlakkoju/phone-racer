"""Keep smaller original JPEGs when the actual PC player decodes the same texture.

Godot imports these as lossless WebP, storing each mip separately. A standard
ImageTexture resource can load the source JPEG and rebuild the mips instead.
Only the final pack changes. Scenes still reference the same source paths and UIDs.
"""
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile

from web.split_pck import Pack, TARGET

HERE = Path(__file__).resolve().parent
SCRIPT = "res://.godot/imported/desktop_jpeg.gd"
MIN_SAVING = 128 << 10  # Leave small textures alone to avoid extra resource loads.
TEXTURE = """[gd_resource type="ImageTexture" format=3]
[ext_resource type="Script" path="{script}" id="1"]
[resource]
script = ExtResource("1")
generate_mips = {mips}
source = "{source}"
"""
PROJECT = b"""config_version=5
[application]
config/name="Texture Check"
run/main_scene="res://check.tscn"
"""
SCENE = b"""[gd_scene format=3]
[ext_resource type="Script" path="res://check.gd" id="1"]
[node name="Check" type="Node"]
script = ExtResource("1")
"""


def file(path, data):
    return dict(path=path.removeprefix("res://"), bytes=data, flags=0, md5=hashlib.md5(data).digest())


def webp_mips(data):
    """Godot 4.8 CompressedTexture2D. Skip size overrides, partial chains and VRAM formats."""
    if len(data) < 52:
        return None
    magic, version, width, height, flags, limit, a, b, c, codec, w, h, mips, fmt = struct.unpack_from("<4s9IHHII", data)
    # DATA_FORMAT_WEBP (2), RGB8 (4), no mip limit. Only allow the mip flag
    # and the editor's 3D, normal and roughness detection hints.
    if (magic, version, limit, a, b, c, codec, fmt) != (b"GST2", 1, 0xffffffff, 0, 0, 0, 2, 4):
        return None
    if not w or not h or (w, h) != (width, height) or flags & ~0x0d800000:
        return None
    if mips != (max(w, h).bit_length() - 1 if flags & (1 << 23) else 0):
        return None
    at = 52
    for _ in range(mips + 1):
        if data[at + 4:at + 8] != b"RIFF" or data[at + 12:at + 20] != b"WEBPVP8L":
            return None
        at += 4 + struct.unpack_from("<I", data, at)[0]
    return mips if at == len(data) else None


def candidates(pack, game):
    imports = {e["res"]: pack.text(e["res"]) for e in pack.entries if e["path"].endswith((".import", ".remap"))}
    refs = Counter(path for text in imports.values() for path in TARGET.findall(text))
    for name, text in imports.items():
        if not re.fullmatch(r"res://(?:env/hd/textures|tools/rain/assets)/[\w-]+\.jpg\.import", name):
            continue
        source = name.removesuffix(".import")
        original = game / source[6:]
        stem = f"res://.godot/imported/{original.name}-{hashlib.md5(source.encode()).hexdigest()}"
        ctex, resource, image = stem + ".ctex", stem + ".tres", stem + ".jpg"
        # Never replace a shared target or a platform-specific remap.
        if TARGET.findall(text) != [f'"{ctex}"'] or refs[f'"{ctex}"'] != 1 or f'\npath="{ctex}"\n' not in text:
            continue
        if 'importer="texture"\ntype="CompressedTexture2D"' not in text or '"vram_texture": false' not in text:
            continue
        entry = pack.by_path.get(ctex)
        if not entry or entry["flags"] or pack.by_path[name]["flags"] or resource in pack.by_path or image in pack.by_path:
            continue
        try:
            jpeg = original.read_bytes()
        except OSError:
            continue
        if not jpeg.startswith(b"\xff\xd8\xff") or entry["size"] - len(jpeg) < MIN_SAVING:
            continue
        mips = webp_mips(pack.data[entry["ofs"]:entry["ofs"] + entry["size"]])
        if mips is None:
            continue
        remap = text.replace(ctex, resource).replace('type="CompressedTexture2D"', 'type="ImageTexture"')
        texture = TEXTURE.format(script=SCRIPT, mips=str(bool(mips)).lower(), source=image)
        yield source, (ctex, file(name, remap.encode()), file(resource, texture.encode()), file(image, jpeg))


def verify(pack, player, changes, script):
    # Production players disable --path and --main-pack. Give a copy its own
    # test pack with both the original CTEX and the proposed replacement.
    with tempfile.TemporaryDirectory(dir=player.parent) as folder:
        exe = Path(folder) / player.name
        shutil.copy2(player, exe)
        checks = {source: row[0] for source, row in changes.items()}
        files = [script, file("project.godot", PROJECT), file("check.tscn", SCENE),
                 file(".godot/global_script_class_cache.cfg", b"list=[]\n"),
                 file("checks.json", json.dumps(checks).encode()),
                 file("check.gd", (HERE / "check_textures.gd").read_bytes())]
        for ctex, *replacement in changes.values():
            files.extend([pack.by_path[ctex], *replacement])
        pack.write(str(exe.with_suffix(".pck")), files)
        subprocess.run([exe, "--headless", "--quit-after", "2", "--log-file", exe.with_suffix(".log")],
                       check=True, cwd=folder, timeout=120)
        return json.loads((Path(folder) / "verified.json").read_text(encoding="utf-8"))


def repack(path, game, player):
    pack = Pack(path)
    if len(pack.entries) != len(pack.by_path) or SCRIPT in pack.by_path:
        sys.exit(f"Desktop textures: {path} has duplicate paths or was already rewritten")
    changes = dict(candidates(pack, game))
    script = file(SCRIPT, (HERE / "jpeg_texture.gd").read_bytes())
    verified = verify(pack, player, changes, script) if changes else []
    # One changed texture can keep its import. Losing all of them means this step no
    # longer understands Godot's imports, and would quietly ship a 42 MB larger download.
    if not verified:
        sys.exit(f"Desktop textures: none of {len(changes)} candidate JPEGs matched their import")
    if len(verified) < len(changes):
        kept = ", ".join(sorted(changes.keys() - set(verified)))
        print(f"::warning::Desktop textures: kept the larger import of {kept}")
    updates = {}
    for source in verified:
        ctex, remap, resource, image = changes[source]
        updates[source + ".import"] = [remap]
        updates[ctex] = [resource, image]
    files = [item for entry in pack.entries for item in updates.get(entry["res"], [entry])]
    pack.write(str(path), files + [script])
    saved = len(pack.data) - path.stat().st_size
    print(f"Desktop textures: verified {len(verified)}/{len(changes)} JPEGs, saved {saved:,} bytes")
