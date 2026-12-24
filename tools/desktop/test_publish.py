"""Exercise the rolling release guard offline with disposable assets."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

SCRIPTS = Path(__file__).resolve().parent
MAC = "Roadster-Racing-macOS.zip"
NAMES = ["Roadster-Racing-Linux-x86_64.zip", "Roadster-Racing-Windows-x86_64.zip", MAC, "SHA256SUMS"]


def test_publish():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        dist = root / "dist"
        dist.mkdir()
        env = dict(os.environ, PATH=tmp + ":" + os.environ["PATH"], GITHUB_SHA="a" * 40,
                   GITHUB_RUN_ID="232", GITHUB_RUN_ATTEMPT="1", NOTARY_PROFILE="test")

        def mock(name, body):
            path = root / name
            path.write_text("#!/bin/bash\nset -eu\n" + body)
            path.chmod(0o755)

        def run(script, *args, success=True):
            result = subprocess.run(["bash", SCRIPTS / script, *args], cwd=root, env=env,
                                    capture_output=True, text=True)
            assert (result.returncode == 0) == success, (result.stdout, result.stderr)

        mock("gh", """
echo "$@" >> "$PWD/log"
case "$*" in
  *releases/tags/desktop*) cat assets;;
  *commits/main*|*git/ref/tags*) echo "$GITHUB_SHA";;
esac
""")
        for name in NAMES[:-1]:
            with zipfile.ZipFile(dist / name, "w") as archive:
                archive.writestr("test", name)
        names = NAMES + ["next-232-1-" + name for name in NAMES]
        assets = [dict(name=name, id=i+1, label="Notarized " + "b"*40, digest="sha256:" + str(i)*64)
                  for i, name in enumerate(names)]
        for directory in [dist, root]:
            (directory / "assets").write_text(json.dumps(assets))

        run("publish.sh")
        log = (dist / "log").read_text()
        assert "next-232-1-" + MAC not in log and "Notarized " + "b"*40 in log
        assert "2"*64 + "  " + MAC in (dist / "SHA256SUMS").read_text()

        mock("uname", "echo Darwin")
        for cmd in ["codesign", "spctl", "xcrun", "ditto"]:
            mock(cmd, "exit 0")
        (dist / "log").unlink()
        run("publish.sh", "--mac-only", dist)
        log = (dist / "log").read_text()
        assert "label=Notarized" in log and "next-232-1-" + MAC in log
        assert "next-232-1-" + NAMES[0] not in log
        assert hashlib.sha256((dist / MAC).read_bytes()).hexdigest() in (dist / "SHA256SUMS").read_text()
        mock("spctl", "exit 1")
        (dist / "log").unlink()
        run("publish.sh", "--mac-only", dist, success=False)
        assert not (dist / "log").exists()
        run("notarize.sh", dist / MAC, "0"*64, success=False)


if __name__ == "__main__":
    test_publish()
