# Publishing Roadster Racing for Mac

The universal Mac ZIP from the Desktop workflow has an ad-hoc signature for testing. Do not distribute that export directly. The Linux and Windows publication job retains the existing Mac asset and carries its GitHub digest into SHA256SUMS.

On the release Mac, use a Developer ID Application identity for team P3X24UJSH2. This ZIP workflow does not need a Developer ID Installer certificate. Configure a notarytool keychain profile in NOTARY_PROFILE or use the existing team key in ~/.config/phone-racer/testflight. Keep the private key on the Mac.

1. Use a clean checkout at the latest main commit. Wait for the Desktop workflow for that commit to finish. Download its Mac artifact from the trusted main run into an empty directory. Check the run's repository, branch, commit and artifact digest. Never sign a pull request artifact.
2. Record the SHA-256 of the extracted ZIP. Run the following commands from the repository root with the ZIP path and digest set in the shell.

```sh
tools/desktop/notarize.sh "$ZIP" "$SHA256"
```

The script signs the native library before the bundle, enables the hardened runtime, requests a secure timestamp and waits for Apple. It staples the accepted ticket and checks the extracted final ZIP with codesign, stapler and Gatekeeper. If the submission is rejected, use the submission ID with xcrun notarytool log. Do not upload a failed build or reuse an older output.

3. After verification, with release write access and no concurrent desktop publication, replace the Mac asset and update the checksums. This command changes the public download.

```sh
GITHUB_SHA=$(git rev-parse HEAD) bash tools/desktop/publish.sh --mac-only "$(dirname "$ZIP")/notarized"
```

4. Download the published ZIP in Safari on another Mac. Check its SHA-256, extract it with Archive Utility and launch from Finder. Confirm that the game reaches the menu without a verification block. A routine first-open confirmation is expected. Keep Gatekeeper enabled.

## Desktop installers and maintenance

The installer and the per-user maintenance helper are the same Go program. Setup uses the public desktop release's exact platform ZIP, size and GitHub SHA-256 digest over HTTPS. This trusts GitHub and repository release permissions. On macOS the extracted bundle must also pass the project Developer ID requirement and Gatekeeper. Restrict release writes accordingly.

From tools/desktop/setup run `go test ./...`, `go vet ./...` and `python3 package.py` on each host. The Desktop installers workflow builds test artifacts only. For a release run it from trusted main, check its SHA and artifact digests, and test each download on a clean machine before promoting it.

- Mac — run `tools/desktop/notarize.sh --setup build/installers/Roadster-Setup-macOS.zip <verified-sha256>` on the release Mac. Publish only the notarized output. Unzip and open Roadster Setup. The account needs write access to /Applications. A read-only translocated installer may need manual cleanup.
- Windows — sign the GUI EXE using the release publisher's Authenticode certificate and verify the signature. Setup installs in %LOCALAPPDATA%/Programs/Roadster Racing and creates a Start menu shortcut.
- Linux — extract the tarball and run Roadster Setup. Requires Zenity for dialogs and gio for Trash. Setup installs under ~/.local/share/roadster-racing and creates a desktop entry.

After the matching desktop game with maintenance support is live, publish approved artifacts under the separate GitHub release tag `installers`. Use exactly the names in package.py. Keep that release in draft until verified. Website links upgrade independently for each published asset. Removing an installer asset restores the manual ZIP link. Setup trashes only the running installer after success, never the enclosing downloaded archive or an arbitrary file.

For verification, launch from the installed location, open Settings → Game maintenance, and exercise update checking, repair and the automatic update toggle. Automatic updates are off by default. An enabled client checks once per launch, stages the full game and waits for the initiating process to quit. Repair refreshes the entire installation from a verified archive. Keep user files outside the managed installation directory. If registration fails, the helper attempts to restore the previous installation. After a power loss inspect sibling .roadster-backup-* directories before reinstalling. The helper itself is refreshed by rerunning setup.
