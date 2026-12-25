"""Build one native setup artifact. Signing is a separate release step."""
import os
import plistlib
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[3]
OUT = ROOT / 'build' / 'installers'
OUT.mkdir(parents=True, exist_ok=True)


def build(binary, arch='amd64'):
    flags = '-s -w' + (' -H=windowsgui' if sys.platform == 'win32' else '')
    subprocess.run(['go', 'build', '-trimpath', '-ldflags', flags, '-o', binary, '.'],
                   cwd=Path(__file__).parent, check=True, env=dict(os.environ, GOARCH=arch, CGO_ENABLED='0'))


with tempfile.TemporaryDirectory() as tmp:
    temp = Path(tmp)
    if sys.platform == 'win32':
        build(OUT / 'Roadster-Setup-Windows-x86_64.exe')
    elif sys.platform == 'linux':
        exe = temp / 'Roadster Setup'
        build(exe)
        with tarfile.open(OUT / 'Roadster-Setup-Linux-x86_64.tar.gz', 'w:gz') as archive:
            archive.add(exe, arcname=exe.name)
    elif sys.platform == 'darwin':
        for arch in ('amd64', 'arm64'):
            build(temp / arch, arch)
        app = temp / 'Roadster Setup.app'
        mac = app / 'Contents/MacOS'
        mac.mkdir(parents=True)
        subprocess.run(['lipo', '-create', temp / 'amd64', temp / 'arm64', '-output', mac / 'Setup'], check=True)
        (app / 'Contents/Info.plist').write_bytes(plistlib.dumps(dict(
            CFBundleName='Roadster Setup', CFBundleExecutable='Setup',
            CFBundleIdentifier='com.sidlakkoju.roadsterracing.setup',
            CFBundlePackageType='APPL', CFBundleVersion='1',
            CFBundleShortVersionString='1.0', LSMinimumSystemVersion='14.0',
        )))
        subprocess.run(['codesign', '--force', '--sign', '-', app], check=True)
        subprocess.run(['ditto', '-c', '-k', '--keepParent', app, OUT / 'Roadster-Setup-macOS.zip'], check=True)
    else:
        raise SystemExit('Unsupported system')
