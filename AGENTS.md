# Agent instructions

Read [CONTRIBUTING.md](CONTRIBUTING.md) and the "Notes for agents" section of [README.md](README.md) before changing anything.

The short version:

- **Never push to `main`.** Work on your own branch from the latest `origin/main`, named `<agent>/<topic>`, preferably in its own git worktree.
- Every change goes through a pull request. Keep it to one topic.
- Before merging, rebase onto `main` and rerun the build and headless tests (with `PHONE_RACER_PORT=0`). Then squash-merge with `gh pr merge --squash --delete-branch`.
- After a confirmed merge, remove your own temporary worktree from another checkout with `git worktree remove <path>`. Follow the safety checks in CONTRIBUTING.md first. Never force removal.
- Leave risky changes open for review: handling, AI tuning and the phone protocol.
- Visual changes need images from the game in the PR description, pushed to an `evidence/<branch>` branch. Don't merge a visual change you haven't seen.
- Don't touch other agents' branches or PRs.
