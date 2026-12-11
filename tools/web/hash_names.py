#!/usr/bin/env python3
"""Names the web build's big files after their content, so they can be cached for good.

    hash_names.py lib <web game dir>            before the export: the Rust library
    hash_names.py finish <out dir> <signal>     after it: the engine, packs and config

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
  and index.etc2.<hash>.pck go in config.js, which shell.html reads.
- config.js becomes config.<hash>.js, and the page's fonts and car picture get
  their hash too, so the loading screen draws without asking the network.
index.html, sw.js, the manifest and the icons keep their names.
"""
import hashlib
import json
import os
import re
import shutil
import sys

LIB = "racer_godot.wasm"
ENGINE = ["wasm", "side.wasm", "js", "audio.worklet.js", "audio.position.worklet.js"]
# Files shell.html refers to by name.
PAGE_FILES = ["fonts/InterTight.ttf", "fonts/JetBrainsMono.ttf", "roadster.png"]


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


def finish(out, signal):
    def rename(old, new):
        os.rename(os.path.join(out, old), os.path.join(out, new))
        return new

    engine = digest(*(os.path.join(out, "index." + part) for part in ENGINE))
    exe = "index." + engine
    for part in ENGINE:
        rename("index." + part, exe + "." + part)
    main_pack = rename("index.pck", hashed("index.pck", digest(os.path.join(out, "index.pck"))))
    mobile = rename("index.mobile.pck", hashed("index.mobile.pck", digest(os.path.join(out, "index.mobile.pck"))))
    etc2 = rename("index.etc2.pck", hashed("index.etc2.pck", digest(os.path.join(out, "index.etc2.pck"))))

    config = "window.phoneRacerConfig = %s;\n" % json.dumps({
        "signal": signal,
        "mobilePack": {"file": mobile, "size": os.path.getsize(os.path.join(out, mobile))},
        "etc2Pack": {"file": etc2, "size": os.path.getsize(os.path.join(out, etc2))},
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
    for name in [exe + ".*", main_pack, mobile, etc2, config_name] + libs + page_files:
        print("  " + name)


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "lib":
        lib(sys.argv[2])
    elif len(sys.argv) == 4 and sys.argv[1] == "finish":
        finish(sys.argv[2], sys.argv[3])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
