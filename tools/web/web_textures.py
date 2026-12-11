#!/usr/bin/env python3
"""Syncs game/ into the web build's copy and imports its 3D textures for the GPU.

    web_textures.py <game dir> <copy dir>         sync, then rewrite the copy's imports and presets
    web_textures.py --list <game dir>             print what each texture would get

Many 3D textures import as Lossless (compress/mode=0): the editor's "Detect 3D"
switch only fires when a texture is first used in an open editor, which never
happens headless. Lossless textures decode on the CPU at load and upload
uncompressed (the circuit's took about 300 MB of GPU memory in Chrome), which is
too much for a phone's browser tab. The web build rewrites their import settings in its own copy
of the project to VRAM compression. game/ and the native builds are not changed.

VRAM formats differ by GPU: S3TC/BPTC/RGTC on desktops, ETC2/ASTC on phones. One
pack with both would be half dead weight, and a web game holds its whole pack in
memory, so the copy's "Web" preset exports the desktop formats only and a new
"Web mobile" preset the phone ones; shell.html picks the pack the GPU can sample.

The GT3 RS's definition loads its low-detail model with it, although the game
shows the detailed one wherever it exists. The copy's definition points at the
detailed model instead, and the web packs leave out the low one (DETAILED_ONLY).

The copy's 3D models also import without shadow meshes (SHADOW_MESHES): Godot
otherwise stores a second, position-only copy of each mesh for the shadow pass,
which the web would download and keep in memory. The shadow pass draws the full
meshes instead.

The sync copies every file but the import cache, and keeps the copy's .import
files when their settings haven't changed, so Godot only reimports what did.
"""
import fnmatch
import os
import re
import shutil
import sys

# The import rules, first match wins. Paths are relative to game/.
#   keep        leave the import as it is
#   hq          BPTC (desktop) / ASTC 4x4 (phones), 8 bits per pixel: text and decals
#   normal      RGTC (desktop) / ETC2 RG11 (phones); the shaders rebuild Z
#   (default)   S3TC (DXT1/DXT5) / ETC2, 4 or 8 bits per pixel
#   limit       largest side in texels
# Limits only apply where the top mip is finer than the screen can show from the
# usual viewing distance (texel density per material in the PR that added this).
RULES = [
    ("icon*.png", {"keep": True}),                      # app icons
    ("ui/*", {"keep": True}),                           # 2D, drawn 1:1
    # The building atlas: about 216 texels/m at 4096, finer than a 1440-row canvas
    # shows past 5 m, so 2048 for colour and lighting maps alike.
    ("env/hd/textures/buildings_*", {"limit": 2048}),
    # Bridge and tunnel brick, stone and concrete: 512-975 texels/m at 2048, so at
    # 1024 still 256-487, as fine as the screen from 3-4 m.
    ("env/hd/textures/struct_*", {"limit": 1024}),
    # Flags: 1045 texels/m at 4096x1024, high on poles.
    ("env/hd/textures/flag_*", {"limit": 2048}),
    # Sponsor boards, turn and braking boards: lettering and logos, so their colour
    # keeps full size (at 1024 the lettering goes blocky).
    ("env/hd/textures/signage_albedo.*", {"hq": True}),
    # The normal and ORM maps of the barriers, the structures' atlas and the
    # boards shade fine relief and roughness that looks the same at 1024, even
    # from the close views (grandstand seats, garage doors).
    ("env/hd/textures/barriers_normal.*", {"limit": 1024}),
    ("env/hd/textures/barriers_orm.*", {"limit": 1024}),
    ("env/hd/textures/structures_normal.*", {"limit": 1024}),
    ("env/hd/textures/structures_orm.*", {"limit": 1024}),
    ("env/hd/textures/signage_normal.*", {"limit": 1024}),
    ("env/hd/textures/signage_orm.*", {"limit": 1024}),
    # The Roadster's tyre sidewall: its lettering still reads at 1024 in a
    # car close-up.
    ("cars/roadster/roadster_tyre_sidewall.*", {"hq": True, "limit": 1024}),
    # The cars: seen close up, so full size, and their decals, badges, gauges and
    # tyre lettering get the 8-bit formats.
    ("cars/*", {"hq": True}),
]
# Smaller textures stay as they are: they cost little memory and decode quickly,
# and the cars' small gradient strips would band under block compression.
MIN_SIDE = 1024


def rule_for(rel):
    for pattern, rule in RULES:
        if fnmatch.fnmatch(rel, pattern):
            return rule
    return {}


def image_size(path):
    """(width, height) of a PNG, JPEG or WebP file, or None."""
    with open(path, "rb") as f:
        d = f.read(64)
        if d[:8] == b"\x89PNG\r\n\x1a\n":
            return int.from_bytes(d[16:20], "big"), int.from_bytes(d[20:24], "big")
        if d[:4] == b"RIFF" and d[8:12] == b"WEBP":
            if d[12:16] == b"VP8X":
                return 1 + int.from_bytes(d[24:27], "little"), 1 + int.from_bytes(d[27:30], "little")
            if d[12:16] == b"VP8 ":
                return int.from_bytes(d[26:28], "little") & 0x3FFF, int.from_bytes(d[28:30], "little") & 0x3FFF
            if d[12:16] == b"VP8L":
                b = int.from_bytes(d[21:25], "little")
                return (b & 0x3FFF) + 1, ((b >> 14) & 0x3FFF) + 1
            return None
        if d[:2] == b"\xff\xd8":
            f.seek(2)
            while True:
                marker = f.read(2)
                if len(marker) < 2 or marker[0] != 0xFF:
                    return None
                length = int.from_bytes(f.read(2), "big")
                if marker[1] in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                    seg = f.read(5)
                    return int.from_bytes(seg[3:5], "big"), int.from_bytes(seg[1:3], "big")
                f.seek(length - 2, 1)
    return None


# The params every imported 3D model gets in the copy.
SHADOW_MESHES = {"meshes/create_shadow_meshes": "false"}


def overrides(game, rel, text):
    """The params to set for one texture's or model's .import text, or None to keep it."""
    if 'importer="scene"' in text:
        return SHADOW_MESHES if re.search(r"^meshes/create_shadow_meshes=true$", text, re.M) else None
    if 'importer="texture"' not in text:
        return None
    rule = rule_for(rel)
    if rule.get("keep"):
        return None
    if re.search(r"^compress/mode=0$", text, re.M) is None:
        # Already VRAM compressed (or Basis/lossy): only apply a size limit.
        if rule.get("limit") and re.search(r"^compress/mode=2$", text, re.M) and re.search(r"^process/size_limit=0$", text, re.M):
            return {"process/size_limit": str(rule["limit"])}
        return None
    size = image_size(os.path.join(game, rel))
    if size is None or max(size) < MIN_SIDE:
        return None
    normal = re.search(r"_(normal|n)\.[a-z]+$", rel) is not None
    params = {
        "compress/mode": "2",
        "compress/high_quality": "true" if rule.get("hq") and not normal else "false",
        "compress/normal_map": "1" if normal else "0",
        "mipmaps/generate": "true",
        "detect_3d/compress_to": "0",
    }
    if rule.get("limit"):
        params["process/size_limit"] = str(rule["limit"])
    return params


def rewrite(text, params):
    """The .import text with new params, and without the old remap and outputs."""
    for key, value in params.items():
        line = "%s=%s" % (key, value)
        text, n = re.subn(r"^%s=.*$" % re.escape(key), line, text, flags=re.M)
        if n == 0:
            text = text.rstrip("\n") + "\n" + line + "\n"
    # Drop the lossless outputs so the copy's import cache can't reuse them.
    text = re.sub(r'^path(\.\w+)?=".*"\n', "", text, flags=re.M)
    text = re.sub(r"^dest_files=.*\n", "", text, flags=re.M)
    text = re.sub(r"^metadata=\{.*?^\}\n", "", text, flags=re.M | re.S)
    return text


def settings(text):
    """The importer, uid and params of an .import file."""
    keep = re.findall(r"^(?:importer|uid)=.*$", text, re.M)
    m = re.search(r"^\[params\]\n(.*)", text, re.M | re.S)
    return keep, m.group(1).strip() if m else None


def plan(game):
    """{relative .import path: (source text, new text or None)} for every .import."""
    out = {}
    for dirpath, dirnames, filenames in os.walk(game):
        dirnames[:] = [d for d in dirnames if d != ".godot"]
        for name in filenames:
            if not name.endswith(".import"):
                continue
            path = os.path.join(dirpath, name)
            rel = os.path.relpath(path, game)
            with open(path) as f:
                text = f.read()
            params = overrides(game, rel[: -len(".import")], text)
            out[rel] = (text, rewrite(text, params) if params else None, params)
    return out


def sync(game, copy):
    """Mirror game/ into copy/, except .godot/ and the .import files (handled below)."""
    os.makedirs(copy, exist_ok=True)
    seen = set()
    for dirpath, dirnames, filenames in os.walk(game):
        dirnames[:] = [d for d in dirnames if d != ".godot"]
        rel_dir = os.path.relpath(dirpath, game)
        os.makedirs(os.path.join(copy, rel_dir), exist_ok=True)
        seen.add(os.path.normpath(rel_dir))
        for name in filenames:
            rel = os.path.normpath(os.path.join(rel_dir, name))
            seen.add(rel)
            if name.endswith(".import"):
                continue
            src, dst = os.path.join(game, rel), os.path.join(copy, rel)
            s = os.stat(src)
            try:
                d = os.stat(dst)
                if d.st_size == s.st_size and int(d.st_mtime) == int(s.st_mtime):
                    continue
            except FileNotFoundError:
                pass
            shutil.copy2(src, dst)
    # Remove what game/ no longer has.
    for dirpath, dirnames, filenames in os.walk(copy, topdown=False):
        rel_dir = os.path.normpath(os.path.relpath(dirpath, copy))
        if rel_dir == ".godot" or rel_dir.startswith(".godot" + os.sep):
            continue
        for name in filenames:
            rel = os.path.normpath(os.path.join(rel_dir, name))
            if rel not in seen:
                os.remove(os.path.join(copy, rel))
        if rel_dir != "." and rel_dir not in seen:
            os.rmdir(dirpath)


# Car definitions whose low-detail model the web never shows: definition, low
# model, detailed model, and the low model's own files to leave out of the packs.
DETAILED_ONLY = [
    ("cars/gt3rs/gt3rs.tres", "res://cars/gt3rs/gt3rs.glb", "res://cars/gt3rs/hd/gt3rs_hd.glb",
     ["cars/gt3rs/gt3rs.glb", "cars/gt3rs/gt3rs_decals_atlas.png", "cars/gt3rs/gt3rs_carbon_weave.png"]),
]


def detailed_only(copy):
    """Point the copy's car definitions at their detailed models and exclude the low ones."""
    excluded = []
    for definition, low, detailed, files in DETAILED_ONLY:
        path = os.path.join(copy, definition)
        with open(path) as f:
            text = f.read()
        new = text.replace('path="%s"' % low, 'path="%s"' % detailed)
        if new == text or 'detailed_model_path = "%s"' % detailed not in text:
            sys.exit("web_textures.py: %s no longer loads %s, or shows another detailed model; update DETAILED_ONLY" % (definition, low))
        with open(path, "w") as f:
            f.write(new)
        excluded += files
    path = os.path.join(copy, "export_presets.cfg")
    with open(path) as f:
        text = f.read()
    head = re.search(r'^\[preset\.(\d+)\]\n\nname="Web"\n.*?^exclude_filter="(.*?)"$', text, re.M | re.S)
    if head is None:
        sys.exit("web_textures.py: no exclude filter in the Web export preset")
    start, end = head.span(2)
    text = text[:start] + ", ".join([head.group(2)] + excluded) + text[end:]
    with open(path, "w") as f:
        f.write(text)


def split_presets(copy):
    """Make the copy's Web preset desktop-only and add a phone-only "Web mobile" one."""
    path = os.path.join(copy, "export_presets.cfg")
    with open(path) as f:
        text = f.read()
    head = re.search(r'^\[preset\.(\d+)\]\n\nname="Web"\n', text, re.M)
    if head is None:
        sys.exit("web_textures.py: no Web export preset")
    i = head.group(1)
    section = r"^\[preset\.%s(\.options)?\]\n.*?(?=^\[preset\.|\Z)"
    preset = re.search(section % i, text, re.M | re.S).group(0)
    options = re.search(r"^\[preset\.%s\.options\]\n.*?(?=^\[preset\.|\Z)" % i, text, re.M | re.S).group(0)

    def formats(block, desktop, mobile):
        block = re.sub(r"^vram_texture_compression/for_desktop=.*$", "vram_texture_compression/for_desktop=" + desktop, block, flags=re.M)
        return re.sub(r"^vram_texture_compression/for_mobile=.*$", "vram_texture_compression/for_mobile=" + mobile, block, flags=re.M)

    n = 1 + max(int(x) for x in re.findall(r"^\[preset\.(\d+)\]", text, re.M))
    mobile = (preset.replace("[preset.%s]" % i, "[preset.%d]" % n, 1).replace('name="Web"', 'name="Web mobile"', 1).replace("runnable=true", "runnable=false", 1).rstrip("\n") + "\n\n"
              + formats(options, "false", "true").replace("[preset.%s.options]" % i, "[preset.%d.options]" % n, 1).rstrip("\n") + "\n")
    text = text.replace(options, formats(options, "true", "false").rstrip("\n") + "\n\n", 1).rstrip("\n") + "\n\n" + mobile
    with open(path, "w") as f:
        f.write(text)


def apply(game, copy):
    sync(game, copy)
    detailed_only(copy)
    split_presets(copy)
    changed = 0
    for rel, (text, new, _) in plan(game).items():
        want = new if new is not None else text
        dst = os.path.join(copy, rel)
        try:
            with open(dst) as f:
                have = f.read()
        except FileNotFoundError:
            have = None
        # Godot rewrites the remap and outputs when it imports, so compare the rest.
        if have is not None and settings(have) == settings(want) and (new is not None or have == text):
            continue
        with open(dst, "w") as f:
            f.write(want)
        changed += 1
    print("web textures: %d import files updated in %s" % (changed, copy))


def list_plan(game):
    for rel, (text, new, params) in sorted(plan(game).items()):
        if 'importer="texture"' not in text:
            continue
        src = rel[: -len(".import")]
        size = image_size(os.path.join(game, src))
        mode = re.search(r"^compress/mode=(\d)", text, re.M).group(1)
        if params is None:
            what = "keep (mode %s)" % mode
        elif "compress/mode" not in params:
            what = "keep (mode %s) limit %s" % (mode, params["process/size_limit"])
        else:
            kind = "normal" if params["compress/normal_map"] == "1" else ("hq" if params["compress/high_quality"] == "true" else "vram")
            what = kind + (" limit %s" % params["process/size_limit"] if "process/size_limit" in params else "")
        print("%-52s %11s  %s" % (src, "%dx%d" % size if size else "?", what))


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--list":
        list_plan(sys.argv[2])
    elif len(sys.argv) == 3 and not sys.argv[1].startswith("-"):
        apply(os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]))
    else:
        sys.exit(__doc__)
