#!/usr/bin/env python3
"""Build and test the native desktop ZIP for this host. See docs/BUILDING.md.

    build_desktop.py                      compile the simulation, export and test
    build_desktop.py --library <target>   only compile it for one of TARGETS
"""
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys

import import_cache
from web.split_pck import Pack

ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / "game"
BUILD = ROOT / "build"
OUT = BUILD / "desktop"
NAME = "Roadster Racing"
PRESET, SUFFIX, LIB, ARCHIVE = {
    "linux": ("Linux", ".x86_64", "libracer_godot.so", "Linux-x86_64"),
    "win32": ("Windows", ".exe", "racer_godot.dll", "Windows-x86_64"),
    "darwin": ("macOS", ".app", "libracer_godot.dylib", "macOS"),
}[sys.platform]
MAC = PRESET == "macOS"
TARGETS = ["aarch64-apple-darwin", "x86_64-apple-darwin"] if MAC else ["host"]
LIBS = BUILD / "library"
EDITOR = os.environ.get("GODOT", "godot")
# CI restores the imported assets from a cache (tools/import_cache.py).
IMPORT_CACHE = os.environ.get("RACER_IMPORT_CACHE") == "1"
PLAYER = OUT / (NAME + SUFFIX)


def run(*args, cwd=ROOT, **kwargs):
    print("+", *args, flush=True)
    subprocess.run(args, cwd=cwd, check=True, **kwargs)


def library(target):
    """Compile the simulation for one target and leave it in LIBS/<target>."""
    sim = ROOT / "sim"
    cargo = ["cargo", "build", "--locked", "--release", "-p", "racer_godot"]
    built = sim / "target/release" / LIB
    env = dict(os.environ)
    if target != "host":
        # Xcode 27's strip can misalign __LINKEDIT in Rust's host proc macros.
        env.update(MACOSX_DEPLOYMENT_TARGET="14.0", CARGO_PROFILE_RELEASE_STRIP="none")
        run("rustup", "target", "add", target)
        cargo += ["--target", target]
        built = sim / "target" / target / "release" / LIB
    run(*cargo, cwd=sim, env=env)
    dest = LIBS / target / LIB
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(built, dest)


def native():
    # CI compiles each target in its own job, or reuses a library built from the
    # same sources, and puts them all in LIBS first.
    prebuilt = os.environ.get("RACER_PREBUILT_LIBS") == "1"
    for target in TARGETS:
        if not prebuilt:
            library(target)
        elif not (LIBS / target / LIB).is_file():
            sys.exit(f"RACER_PREBUILT_LIBS is set but {LIBS / target / LIB} is missing")
    libs = [LIBS / target / LIB for target in TARGETS]
    dest = GAME / "bin" / LIB
    dest.parent.mkdir(exist_ok=True)
    if MAC:
        run("lipo", "-create", *libs, "-output", dest)
        run("codesign", "--force", "--sign", "-", dest)
    else:
        shutil.copy2(libs[0], dest)


def export():
    # Only the dedicated build directory may contain the optional engine and
    # redistributable runtime files. Never install it over a user's templates.
    template = os.environ.get("GODOT_CUSTOM_TEMPLATE")
    project = GAME
    if template:
        binary = Path(template).resolve(strict=True)
        project = BUILD / "desktop-game"
        # Start from a clean copy, but keep the imported assets CI restored.
        imported, kept = project / ".godot/imported", BUILD / "desktop-imported"
        shutil.rmtree(kept, ignore_errors=True)
        if IMPORT_CACHE and imported.exists():
            imported.rename(kept)
        if project.exists():
            shutil.rmtree(project)
        shutil.copytree(GAME, project, ignore=shutil.ignore_patterns(".godot"))
        if kept.exists():
            imported.parent.mkdir()
            kept.rename(imported)
        config = project / "export_presets.cfg"
        index = {"Linux": 3, "Windows": 4, "macOS": 5}[PRESET]
        key = f"[preset.{index}.options]"
        options = f'{key}\ncustom_template/release="{binary.as_posix()}"'
        config.write_text(config.read_text().replace(key, options))
        for file in binary.parent.iterdir():
            if file.is_file() and file != binary:
                shutil.copy2(file, OUT / file.name)

    if IMPORT_CACHE:
        import_cache.prune(project)
    run(EDITOR, "--headless", "--path", project, "--import")
    if IMPORT_CACHE:
        import_cache.record(project)
    run(EDITOR, "--headless", "--path", project, "--export-release", PRESET, PLAYER)


def recompress():
    """Rewrite the pack's compressed resources in larger blocks, so the ZIP shrinks."""
    pack = next((PLAYER / "Contents/Resources" if MAC else OUT).glob("*.pck"))
    # Reading a model's dependencies in the garage decompresses its first block, on the
    # main thread. 256 KiB blocks save most of what 1 MiB ones do and add about 0.3 ms
    # to that for the roadster instead of 1.8.
    run(sys.executable, ROOT / "tools/web/reblock_pack.py", "--block-size", str(256 << 10), pack)
    if MAC:
        # The app's signature covers the pack. Nested code keeps its own.
        run("codesign", "--force", "--sign", "-", "--preserve-metadata=entitlements", PLAYER)


def smoke_test():
    base = PLAYER / "Contents/Resources" if MAC else OUT
    lib = PLAYER / "Contents/Frameworks" / LIB if MAC else OUT / LIB
    exe = PLAYER / "Contents/MacOS" / NAME if MAC else PLAYER
    if not lib.is_file():
        sys.exit(f"Missing native simulation library {lib}")
    if MAC:
        # Xcode 27 lipo accepts a single architecture per verification.
        for binary in (lib, exe):
            for arch in ("arm64", "x86_64"):
                run("lipo", binary, "-verify_arch", arch)
        run("codesign", "--verify", "--deep", "--strict", PLAYER)
        info = plistlib.loads((PLAYER / "Contents/Info.plist").read_bytes())
        for key in ("NSLocalNetworkUsageDescription", "NSBluetoothAlwaysUsageDescription"):
            if not info.get(key):
                sys.exit(f"Missing {key} in Info.plist")
        if "_roadster-link._tcp" not in info.get("NSBonjourServices", []):
            sys.exit("Missing _roadster-link._tcp in NSBonjourServices")
    # Headless startup cannot exercise the GPU. Verify that the raw sources
    # loaded dynamically by the Vulkan compositor survived the Godot export.
    pack = Pack(next(base.glob("*.pck")))
    for file in (GAME / "tools/desktop/rt").glob("*.glslinc"):
        path = "res://" + file.relative_to(GAME).as_posix()
        if path not in pack.by_path or not pack.text(path):
            sys.exit(f"Missing ray tracing shader {path}")
    log = BUILD / "desktop-startup.log"
    log.unlink(missing_ok=True)
    run(exe, "--headless", "--audio-driver", "Dummy", "--quit-after", "10",
        "--log-file", log, cwd=OUT, timeout=180)
    startup = log.read_text(encoding="utf-8")
    if "Godot Engine" not in startup or "ERROR:" in startup:
        sys.exit(f"Desktop startup failed:\n{startup}")


def package():
    shutil.copy2(ROOT / "CREDITS.md", OUT)
    for license in (GAME / "ui/fonts").glob("*.txt"):
        shutil.copy2(license, OUT)
    target = BUILD / f"Roadster-Racing-{ARCHIVE}.zip"
    target.unlink(missing_ok=True)
    if MAC:
        run("ditto", "-c", "-k", "--norsrc", OUT, target)
    else:
        shutil.make_archive(str(target.with_suffix("")), "zip", OUT)
    print(f"Ready: {target} ({target.stat().st_size:,} bytes)")


if __name__ == "__main__":
    os.environ.update(PHONE_RACER_PORT="0", PHONE_RACER_NO_SAVE="1")
    if sys.argv[1:2] == ["--library"]:
        library(sys.argv[2])
        sys.exit()
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)
    native()
    export()
    recompress()
    smoke_test()
    package()
