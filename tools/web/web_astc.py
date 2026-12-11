#!/usr/bin/env python3
"""Puts ASTC 8x8 colour textures in the web build's phone pack.

    web_astc.py <web game dir> <out dir>

Run after the export (tools/build_web.sh). It moves <out>/index.mobile.pck to
<out>/index.etc2.pck and writes a new index.mobile.pck in which the opaque ETC2
textures (albedo, ORM) are ASTC 8x8 wherever that measures at least as close to
the source as ETC2 at every mip level and loses no small detail's colour
(web_astc.gd decides, texture by texture). The result is an ordinary Godot pack.

Why: ETC2 is 4 bits per pixel and shows blocky colour fringes; ASTC 8x8 is 2 bits
per pixel and, on the big atlases, 5-15 dB closer to the source. Godot's importer
only makes ASTC 4x4 (8 bits per pixel), so this step re-encodes the textures itself
and swaps them into the exported pack: index.mobile.pck's .import remaps then name
an .astc.ctex instead of the .etc2.ctex. Normal maps stay ETC2 RG11 (EAC), which is
as accurate as ASTC 4x4 at the same size and far more than ASTC 8x8. ETC2 textures
that ASTC 8x8 would blur or discolour (fine brick and stone, the start lights, the
flags, the building atlas's lower mips) stay ETC2.

index.mobile.pck needs WebGL's ASTC and ETC extensions; index.etc2.pck, the pack as
exported, only ETC. shell.html picks one (README: "Web version").
"""
import fnmatch
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile

GDSCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "web_astc.gd")
# Textures that stay ETC2 whatever they measure. The emissive atlas has the start
# lights' small red lenses, which an 8x8 block turns grey (web_astc.gd's colour
# check catches them too; this keeps them safe if its limits change).
KEEP_ETC2 = ["env/hd/textures/emissive_*"]
PACK_FORMAT = 4
PACK_REL_FILEBASE = 1 << 1
# Import settings web_astc.gd reproduces; a texture with others keeps its ETC2.
PLAIN = {
    "compress/channel_pack": "0",
    "compress/normal_map": ("0", "2"),
    "process/channel_remap/red": "0",
    "process/channel_remap/green": "1",
    "process/channel_remap/blue": "2",
    "process/channel_remap/alpha": "3",
    "process/premult_alpha": "false",
    "process/normal_map_invert_y": "false",
    "roughness/mode": ("0", "1"),
}


def read_pack(path):
    """(header bytes, [[path, data, md5, flags]], bytes after the directory, alignment)"""
    with open(path, "rb") as f:
        d = f.read()
    if d[:4] != b"GDPC":
        sys.exit("web_astc: %s isn't a Godot pack" % path)
    ver, _, _, _, flags, file_base, dir_off = struct.unpack_from("<IIIIIQQ", d, 4)
    if ver != PACK_FORMAT or flags != PACK_REL_FILEBASE:
        sys.exit("web_astc: pack format %d, flags %d: expected %d, %d" % (ver, flags, PACK_FORMAT, PACK_REL_FILEBASE))
    off = dir_off
    (n,) = struct.unpack_from("<I", d, off)
    off += 4
    entries = []
    offsets = []
    for _ in range(n):
        (length,) = struct.unpack_from("<I", d, off)
        name = d[off + 4:off + 4 + length].rstrip(b"\0").decode()
        off += 4 + length
        o, s = struct.unpack_from("<QQ", d, off)
        md5 = d[off + 16:off + 32]
        (fl,) = struct.unpack_from("<I", d, off + 32)
        off += 36
        entries.append([name, d[file_base + o:file_base + o + s], md5, fl])
        offsets.append(o)
    align = next(a for a in (32, 16, 8, 4, 1) if all(o % a == 0 for o in offsets))
    return d[:file_base], entries, d[off:], align


def write_pack(path, head, entries, tail, align):
    out = bytearray(head)
    file_base = len(head)
    places = []
    for name, data, md5, fl in entries:
        while (len(out) - file_base) % align:
            out += b"\0"
        places.append(len(out) - file_base)
        out += data
    while len(out) % align:
        out += b"\0"
    struct.pack_into("<Q", out, 4 + 20 + 8, len(out))
    out += struct.pack("<I", len(entries))
    for (name, data, md5, fl), place in zip(entries, places):
        raw = name.encode()
        raw += b"\0" * (-len(raw) % 4)
        out += struct.pack("<I", len(raw)) + raw + struct.pack("<QQ", place, len(data)) + md5 + struct.pack("<I", fl)
    out += tail
    with open(path, "wb") as f:
        f.write(out)


def params(text):
    m = re.search(r"^\[params\]\n(.*)", text, re.M | re.S)
    return dict(re.findall(r"^([\w/]+)=(.*)$", m.group(1), re.M)) if m else {}


def plain(p):
    for key, want in PLAIN.items():
        if p.get(key) not in ((want,) if isinstance(want, str) else want):
            return False
    return True


def main(game, out):
    mobile = os.path.join(out, "index.mobile.pck")
    etc2 = os.path.join(out, "index.etc2.pck")
    os.replace(mobile, etc2)
    head, entries, tail, align = read_pack(etc2)
    by_name = {e[0]: e for e in entries}

    jobs = []
    tmp = tempfile.mkdtemp(prefix="web_astc.")
    try:
        for name, data, _, _ in entries:
            if not name.endswith(".import") or name.startswith(".godot/"):
                continue
            text = data.decode("utf-8", "replace")
            m = re.search(r'^path\.etc2="res://(.*\.etc2\.ctex)"$', text, re.M)
            if 'importer="texture"' not in text or m is None or m.group(1) not in by_name:
                continue
            try:
                with open(os.path.join(game, name)) as f:
                    source = f.read()
            except FileNotFoundError:
                continue
            p = params(source)
            src = re.search(r'^source_file="res://(.*)"$', source, re.M)
            if src is None or not plain(p) or any(fnmatch.fnmatch(src.group(1), k) for k in KEEP_ETC2):
                continue
            ctex = m.group(1)
            i = len(jobs)
            with open(os.path.join(tmp, "%d.etc2.ctex" % i), "wb") as f:
                f.write(by_name[ctex][1])
            jobs.append({
                "name": src.group(1),
                "import": name,
                "ctex": ctex,
                "source": os.path.join(game, src.group(1)),
                "size_limit": int(p.get("process/size_limit", "0")),
                "fix_alpha_border": p.get("process/fix_alpha_border") == "true",
                "etc2": os.path.join(tmp, "%d.etc2.ctex" % i),
                "astc": os.path.join(tmp, "%d.astc.ctex" % i),
            })
        with open(os.path.join(tmp, "jobs.json"), "w") as f:
            json.dump(jobs, f)
        # A project of its own, so the game's autoloads and library stay out of it.
        proj = os.path.join(tmp, "project")
        os.makedirs(proj)
        with open(os.path.join(proj, "project.godot"), "w") as f:
            f.write("config_version=5\n")
        run = subprocess.run(["godot", "--headless", "--path", proj, "--script", GDSCRIPT, "--",
                              os.path.join(tmp, "jobs.json"), os.path.join(tmp, "results.json")],
                             capture_output=True, text=True)
        try:
            with open(os.path.join(tmp, "results.json")) as f:
                results = json.load(f)
        except (FileNotFoundError, ValueError):
            sys.stderr.write(run.stdout + run.stderr)
            sys.exit("web_astc: web_astc.gd failed")

        saved = swapped = drift = 0
        print("web astc: %d ETC2 colour textures in the phone pack" % len(jobs))
        for job, r in zip(jobs, results):
            if r is None:
                sys.exit("web_astc: no result for " + job["name"])
            db = lambda x: "exact" if x > 99 else "%.2f dB" % x
            psnr = ("ETC2 %s, ASTC 8x8 %s" % (db(r["psnr_etc2"][0]), db(r["psnr_astc"][0]))) if r.get("psnr_astc") else ""
            if "import" in r.get("why", ""):
                drift += 1
            print("  %-46s %-34s %s" % (job["name"], psnr, "ASTC 8x8" if r["astc"] else "ETC2 (%s)" % r["why"]))
            if os.environ.get("WEB_ASTC_VERBOSE") and r.get("psnr_astc"):
                print("      per level: " + " ".join("%.1f/%.1f" % x for x in zip(r["psnr_etc2"], r["psnr_astc"])))
            if not r["astc"]:
                continue
            with open(job["astc"], "rb") as f:
                data = f.read()
            entry = by_name[job["ctex"]]
            new_name = job["ctex"][: -len(".etc2.ctex")] + ".astc.ctex"
            if new_name in by_name:
                sys.exit("web_astc: %s is already in the pack" % new_name)
            saved += len(entry[1]) - len(data)
            entry[0], entry[1], entry[2] = new_name, data, hashlib.md5(data).digest()
            imp = by_name[job["import"]]
            text = imp[1].decode()
            text = text.replace('path.etc2="res://%s"' % job["ctex"], 'path.astc="res://%s"' % new_name, 1)
            imp[1] = text.encode()
            imp[2] = hashlib.md5(imp[1]).digest()
            swapped += 1
        write_pack(mobile, head, entries, tail, align)
        if drift:
            print("web astc: WARNING: %d textures no longer match their import and stayed ETC2" % drift)
        if jobs and not swapped:
            sys.exit("web astc: no texture became ASTC 8x8: are the sources missing, or did the import change?")
        print("web astc: %d textures swapped, %.1f MB less GPU memory; index.mobile.pck %.1f MB, index.etc2.pck %.1f MB"
              % (swapped, saved / 1e6, os.path.getsize(mobile) / 1e6, os.path.getsize(etc2) / 1e6))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]))
