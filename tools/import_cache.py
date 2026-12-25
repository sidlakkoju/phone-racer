#!/usr/bin/env python3
"""Makes Godot's imported assets safe to reuse from a CI cache.

    import_cache.py prune <project dir>     before `godot --import`
    import_cache.py record <project dir>    after it

A CI run restores .godot/imported onto a fresh checkout. Godot then compares each
source file with the MD5 it was imported from, so it reimports a changed source, but
it doesn't notice changed import settings when the output keeps its name (a size
limit, say) and goes on using the old output. So `record` notes the source and the
settings every output was made from, and `prune` deletes the outputs whose source or
settings are different now, which makes Godot import them again.

project.godot and the editor version also affect imports. The workflows put both in
the part of the cache key that has to match.
"""
import hashlib
import json
from pathlib import Path
import re
import sys

MANIFEST = "ci_inputs.json"


def outputs(project, source):
    """What Godot made of one source: <name>-<MD5 of its res:// path>.*"""
    stem = "%s-%s." % (source.name, hashlib.md5(("res://" + source.relative_to(project).as_posix()).encode()).hexdigest())
    folder = project / ".godot/imported"
    return [f for f in folder.iterdir() if f.name.startswith(stem)] if folder.is_dir() else []


def sources(project):
    """{path in the project: (source, digest of the source and its import settings)}"""
    out = {}
    for config in sorted(project.rglob("*.import")):
        source = config.with_suffix("")
        if ".godot" in config.relative_to(project).parts or not source.is_file():
            continue
        text = config.read_text(encoding="utf-8")
        # Godot rewrites the rest of the file (output paths, metadata) as it imports.
        importer = re.search(r"^importer=.*$", text, re.M)
        params = re.search(r"^\[params\]\n(.*)", text, re.M | re.S)
        digest = hashlib.sha256(source.read_bytes())
        digest.update(repr((importer and importer.group(0), params and params.group(1).strip())).encode())
        # Without its output paths a resource can't load, so it has to import again.
        linked = re.search(r"^path(\.\w+)?=", text, re.M) is not None
        out[source.relative_to(project).as_posix()] = (source, digest.hexdigest() if linked else None)
    return out


def prune(project):
    folder = project / ".godot/imported"
    if not folder.is_dir():
        print("import cache: none restored")
        return
    try:
        known = json.loads((folder / MANIFEST).read_text())
    except (FileNotFoundError, ValueError):
        known = {}
    now = sources(project)
    keep = {MANIFEST}
    for name, (source, digest) in now.items():
        if digest is not None and known.get(name) == digest:
            keep.update(f.name for f in outputs(project, source))
    stale = [f for f in folder.iterdir() if f.name not in keep]
    for f in stale:
        f.unlink()
    print("import cache: %d of %d sources unchanged, %d stale files removed" % (
        sum(d is not None and known.get(n) == d for n, (_, d) in now.items()), len(now), len(stale)))


def record(project):
    made = {name: digest for name, (source, digest) in sources(project).items() if digest and outputs(project, source)}
    (project / ".godot/imported" / MANIFEST).write_text(json.dumps(made, indent=0, sort_keys=True))
    print("import cache: recorded %d sources" % len(made))


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("prune", "record"):
        sys.exit(__doc__)
    {"prune": prune, "record": record}[sys.argv[1]](Path(sys.argv[2]).resolve())
