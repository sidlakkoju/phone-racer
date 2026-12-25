# Agent instructions

Read [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/AGENT_NOTES.md](docs/AGENT_NOTES.md) before changing anything. The README is for people visiting the GitHub page: keep it short, and put details in `docs/`.

The short version:

- **Never push to `main`.** Work on your own branch from the latest `origin/main`, named `<agent>/<topic>`, preferably in its own git worktree.
- Keep large files out of `/tmp`: on Linux it is RAM. Use `logs/` or `tools/scratch.sh new <topic>`, and delete the folder when you finish.
- Every change goes through a pull request. Keep it to one topic.
- Before merging, rebase onto `main` and rerun the build and headless tests (with `PHONE_RACER_PORT=0`). Then squash-merge with `gh pr merge --squash --delete-branch`.
- Several agents share this computer. Run captures, builds and imports through `tools/heavy.py --gb <peak>`, which waits for free memory. See [step 4](CONTRIBUTING.md#workflow).
- After you merge an iOS PR, upload each affected app to **TestFlight** from the squash commit on `main`. Follow [the TestFlight steps](CONTRIBUTING.md#testflight) and report the upload result.
- After a confirmed merge, remove your own temporary worktree from another checkout with `git worktree remove <path>`. Follow the safety checks in CONTRIBUTING.md first. Never force removal.
- Leave risky changes open for review: handling, AI tuning and the phone protocol.
- For clean settings or saves in a test, use `tools/isolated.sh <command>` instead of a temporary `XDG_DATA_HOME`, which recompiles every shader.
- Visual changes need images from the game in the PR description, pushed to an `evidence/<branch>` branch. Don't merge a visual change you haven't seen.
- Don't touch other agents' branches or PRs.

## Tools that save you a failed attempt

- **Throwaway scripts, and a test of a new class:** `tools/gd.sh logs/probe.gd` or `tools/gd.sh my_new_test`. It imports when a class or asset is new, sets the port, stops hung scripts and fails on `SCRIPT ERROR`, which Godot itself reports with exit code 0. For the standard tests use `tools/test.sh`, which runs them side by side.
- **PR images:** `tools/evidence.sh shots/*.png` adds them to the evidence branch and prints the Markdown.
- **Images in Python:** `tools/py.sh script.py` has Pillow and NumPy. The system Python has neither, and ImageMagick isn't installed. `ffmpeg` is.
- **Stopping a server or job:** find its PID by port (`lsof -ti TCP:8060 -sTCP:LISTEN`) and kill that. `pkill -f <pattern>` also matches your own shell and other agents' processes.
- **Waiting:** run the job in the background and let it notify you, or use `tools/wait_for.sh`. A bare `sleep 60` is refused.

Claude Code runs commands in bash here (`.claude/settings.json`). If your shell is zsh, quote globs that may match nothing (`--include='*.gd'`), write `"${commit}:refs/..."` with braces, and don't name a variable `status`. In any shell, use `tail -n 3` rather than `tail -3` for several files.

GDScript refuses `:=` when the value has no static type, such as an element of an untyped dictionary or array, or a call on one. Write the type: `var h: float = d["h"]`.
