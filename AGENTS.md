# Agent instructions

Read [CONTRIBUTING.md](CONTRIBUTING.md) and the "Notes for agents" section of [README.md](README.md) before changing anything.

The short version:

- **Never push to `main`.** Work on your own branch from the latest `origin/main`, named `<agent>/<topic>`, preferably in its own git worktree.
- Keep large files out of `/tmp`: on Linux it is RAM. Use `logs/` or `tools/scratch.sh new <topic>`, and delete the folder when you finish.
- Every change goes through a pull request. Keep it to one topic.
- Before merging, rebase onto `main` and rerun the build and headless tests (with `PHONE_RACER_PORT=0`). Then squash-merge with `gh pr merge --squash --delete-branch`.
- Several agents share this computer. Run captures, builds and imports through `tools/heavy.py --gb <peak>`, which waits for free memory. See [step 4](CONTRIBUTING.md#workflow).
- After you merge an iOS PR, upload each affected app to **internal TestFlight** from the squash commit on `main`. Follow [the TestFlight steps](CONTRIBUTING.md#internal-testflight) and report the upload result.
- After a confirmed merge, remove your own temporary worktree from another checkout with `git worktree remove <path>`. Follow the safety checks in CONTRIBUTING.md first. Never force removal.
- Leave risky changes open for review: handling, AI tuning and the phone protocol.
- For clean settings or saves in a test, use `tools/isolated.sh <command>` instead of a temporary `XDG_DATA_HOME`, which recompiles every shader.
- Visual changes need images from the game in the PR description, pushed to an `evidence/<branch>` branch. Don't merge a visual change you haven't seen.
- Don't touch other agents' branches or PRs.
