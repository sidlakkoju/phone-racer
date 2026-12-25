"""Exercise the CI signing boundary with fake Apple tools and disposable data."""
import base64
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile

SCRIPT = Path(__file__).resolve().with_name("sign-ci.sh")
GAME = "Roadster-Racing-macOS.zip"
SETUP = "Roadster-Setup-macOS.zip"


def test_signing():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        dist = root / "dist"
        dist.mkdir()
        log = root / "calls"
        env = dict(os.environ, PATH=tmp + ":" + os.environ["PATH"], RUNNER_TEMP=tmp,
                   GITHUB_ACTIONS="true", GITHUB_REPOSITORY_ID="1477415229",
                   GITHUB_REF="refs/heads/main", GITHUB_EVENT_NAME="push",
                   MAC_CERTIFICATE_P12=base64.b64encode(b"fake-identity").decode(),
                   MAC_CERTIFICATE_PASSWORD="fake-password",
                   NOTARY_KEY_P8=base64.b64encode(b"fake-notary-key").decode(),
                   NOTARY_KEY_ID="ABC123TEST", NOTARY_ISSUER_ID="1"*36)

        def mock(name, body):
            script = root / name
            script.write_text('#!/bin/bash\nset -eu\n' + body)
            script.chmod(0o755)

        mock("security", """
echo "$1" >> "$RUNNER_TEMP/calls"
case "$1" in
  list-keychains)
    if [[ $# == 3 ]]; then echo '    "/Users/ci user/login.keychain-db"'
    elif [[ $# == 5 ]]; then [[ $5 == "/Users/ci user/login.keychain-db" ]]
    fi;;
  import) [[ $(cat "$2") == fake-identity && $6 == fake-password ]];;
  find-identity)
    [[ $5 == "$SIGNING_KEYCHAIN" ]]
    echo '1) aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa "Developer ID Application: CI (P3X24UJSH2)"';;
esac
""")
        mock("ditto", 'if [[ $1 == -c ]]; then touch "${!#}"; else mkdir -p "${!#}"; fi')
        mock("plutil", """
case "$2" in
  CFBundleIdentifier) echo "com.sidlakkoju.roadsterracing$SUFFIX";;
  status) echo "${DECISION:-Accepted}";;
esac
""")
        mock("codesign", """
[[ -z ${MAC_CERTIFICATE_PASSWORD:-} && -z ${NOTARY_KEY_P8:-} ]]
if [[ $1 == --force ]]; then basename "${!#}" >> "$RUNNER_TEMP/calls"; fi
""")
        mock("xcrun", """
echo "$1 $2" >> "$RUNNER_TEMP/calls"
if [[ $1 == notarytool ]]; then
  [[ $4 == --key && $(cat "$5") == fake-notary-key && $7 == ABC123TEST && ${#9} == 36 ]]
  echo '{}'
fi
""")
        mock("spctl", 'echo gatekeeper >> "$RUNNER_TEMP/calls"')

        def run(filename=GAME, ok=False, bad_digest=False, **extra):
            log.write_text("")
            (dist / filename).write_bytes(b"export")
            digest = "0"*64 if bad_digest else hashlib.sha256(b"export").hexdigest()
            (dist / (filename + ".sha256")).write_text(digest + "  " + filename + "\n")
            result = subprocess.run(["bash", SCRIPT, "dist/" + filename], cwd=root,
                                    env=dict(env, SUFFIX=".setup" if filename == SETUP else "", **extra),
                                    capture_output=True, text=True)
            calls = log.read_text().splitlines()
            assert (result.returncode == 0) == ok, (calls, result.stdout, result.stderr)
            assert "fake-" not in result.stdout + result.stderr
            assert not list(root.glob("roadster-sign.*"))
            if "create-keychain" in calls:
                assert calls[-2:] == ["list-keychains", "delete-keychain"]
            signed = dist / "notarized" / filename
            assert signed.exists() == ok
            signed.unlink(missing_ok=True)
            return calls

        assert not run(GITHUB_REF="refs/pull/1/merge")
        assert not run(GITHUB_EVENT_NAME="pull_request_target")
        assert not run(GITHUB_REPOSITORY_ID="123")
        assert not run(NOTARY_KEY_P8="")
        assert "notarytool submit" not in run(bad_digest=True)
        rejected = run(DECISION="Invalid")
        assert "notarytool submit" in rejected and "stapler staple" not in rejected
        game = run(ok=True)
        assert game[game.index("libracer_godot.dylib"):-2] == [
            "libracer_godot.dylib", "Roadster Racing.app", "notarytool submit",
            "stapler staple", "stapler validate", "gatekeeper"]
        setup = run(SETUP, ok=True, GITHUB_EVENT_NAME="workflow_dispatch")
        assert "Roadster Setup.app" in setup and "libracer_godot.dylib" not in setup


if __name__ == "__main__":
    test_signing()
