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
