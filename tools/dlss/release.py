"""Build a release-only Vulkan player for the desktop packager, never an editor."""
from pathlib import Path
import os
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
WINDOWS = sys.platform == "win32"
OUTPUT = ROOT / "build/dlss-template"
BINARY = OUTPUT / ("player.exe" if WINDOWS else "player.x86_64")
RUNTIME = OUTPUT / ("nvngx_dlss.dll" if WINDOWS else "libnvidia-ngx-dlss.so")
LICENSE = OUTPUT / "NVIDIA-RTX-SDK-LICENSE.txt"
GODOT = "6b1d9928daae3867beddb1110a99468b4b09cf34"
SDK = "9981c6350dc58c0ce21f024fd65e31e851c31689"
VERSION = "310.9.16"


def checkout(directory, repo, tag, revision, sparse=None):
    if not directory.exists():
        extra = ["--filter=blob:none", "--sparse"] if sparse else []
        subprocess.run(["git", "clone", "--depth=1", "--branch", tag, *extra,
                        f"https://github.com/{repo}.git", directory], check=True)
    if subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=directory, text=True).strip() != revision:
        sys.exit(f"Unexpected revision in {directory}. Use a fresh build directory.")
    if sparse:
        subprocess.run(["git", "sparse-checkout", "set", *sparse], cwd=directory, check=True)


def build():
    cache = ROOT / "build/dlss-source"
    cache.mkdir(exist_ok=True, parents=True)
    engine, sdk = cache / "engine", cache / "sdk"
    checkout(engine, "godotengine/godot", "4.8-stable", GODOT)
    lib = "lib/Windows_x86_64" if WINDOWS else "lib/Linux_x86_64"
    checkout(sdk, "NVIDIA/DLSS", "v" + VERSION, SDK, ["include", lib])
    # The first patch supplies common hooks and the second adapts them
    # to shipping builds. Local rebuilds may already contain both.
    def applied(patch):
        return subprocess.run(["git", "apply", "--reverse", "--check", HERE / patch],
                              cwd=engine, stderr=subprocess.DEVNULL).returncode == 0

    if not applied("release.patch"):
        for patch in ("godot-4.8.patch", "release.patch"):
            subprocess.run(["git", "apply", HERE / patch], cwd=engine, check=True)
    if not WINDOWS and not applied("wayland.patch"):
        subprocess.run(["git", "apply", HERE / "wayland.patch"], cwd=engine, check=True)
    for name in ("ngx_bridge", "racer_dlss"):
        for ext in ("cpp", "h"):
            shutil.copy2(HERE / f"{name}.{ext}", engine / "drivers/vulkan")

    platform = "windows" if WINDOWS else "linuxbsd"
    settings = (["use_mingw=no", "use_static_cpp=yes", "debug_crt=no", "d3d12=no"]
                if WINDOWS else ["use_llvm=yes", "linker=lld", "wayland=yes", "accesskit=no"])
    # Reuses every object whose sources, flags and compiler are unchanged. Give it a
    # folder of its own: past the limit (in GiB), Godot deletes the oldest files in it.
    objects = os.environ.get("PHONE_RACER_DLSS_OBJECTS")
    if objects:
        settings += [f"cache_path={Path(objects).resolve().as_posix()}", "cache_limit=1"]
    subprocess.run([sys.executable, "-m", "SCons", f"platform={platform}", "target=template_release",
                    "arch=x86_64", "optimize=speed", "debug_symbols=no", "lto=none", "vulkan=yes",
                    "use_volk=yes", "opengl3=yes", "disable_path_overrides=yes", *settings,
                    "-j", os.environ.get("PHONE_RACER_DLSS_JOBS", str(min(os.cpu_count() or 2, 6)))],
                   cwd=engine, env={**os.environ, "PHONE_RACER_NGX_SDK": str(sdk)}, check=True)
    player = "godot." + platform + ".template_release.x86_64" + (".exe" if WINDOWS else ".llvm")
    OUTPUT.mkdir(exist_ok=True)
    shutil.copy2(engine / "bin" / player, BINARY)
    shutil.copy2(sdk / lib / "rel" / (RUNTIME.name if WINDOWS else RUNTIME.name + "." + VERSION), RUNTIME)
    shutil.copy2(sdk / "LICENSE.txt", LICENSE)


def main():
    if sys.platform not in ("linux", "win32"):
        sys.exit("Only the Linux and Windows x86-64 players use DLSS.")
    if os.environ.get("GODOT_VERSION", "4.8") != "4.8":
        sys.exit("Update and validate the DLSS patches for the new Godot version.")
    if "--cached" not in sys.argv:
        build()
    if set(OUTPUT.iterdir()) != {BINARY, RUNTIME, LICENSE} or any(not p.stat().st_size for p in OUTPUT.iterdir()):
        sys.exit(f"Unexpected or incomplete release files in {OUTPUT}.")
    if "GITHUB_ENV" in os.environ:
        with open(os.environ["GITHUB_ENV"], "a", encoding="utf-8") as output:
            print(f"GODOT_CUSTOM_TEMPLATE={BINARY}", file=output)
    print(f"GODOT_CUSTOM_TEMPLATE={BINARY}")


if __name__ == "__main__":
    main()
