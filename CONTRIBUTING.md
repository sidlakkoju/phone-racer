# Contributing

Several people and agents work on this repo at the same time, so every change goes through a pull request. **Nobody pushes to `main`.**

## Workflow

1. **Start from the latest `main`.**

   ```bash
   git fetch origin
   git switch -c <your-name>/<short-topic> origin/main
   ```

   Name the branch after yourself (or your agent) and the change, for example `claude/night-mode-fog` or `sid/linux-build`.

2. **Work in your own checkout.** If another agent might be working in the same clone, use a separate worktree so you don't change each other's files, builds or index:

   ```bash
   git worktree add ../phone-racer-<topic> -b <your-name>/<topic> origin/main
   ```

   A new worktree has no native library or Godot import cache yet. Run `tools/build_native.sh` and `godot --headless --path game --import` in it first.

3. **Keep one change per branch.** Small, focused PRs merge quickly and rarely conflict. Don't mix a refactor, a feature and a fix in one PR.

4. **Check your change before opening the PR.**
   - `tools/build_native.sh` builds with no new warnings if you touched `sim/`.
   - The headless tests pass. Always set `PHONE_RACER_PORT=0`, or the test takes the phone's UDP port from a running game:

     ```bash
     cd game
     for t in garage_test rewind_test menu_test; do
       PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path . --script res://tests/$t.gd
     done
     ```

   - Run any other test under `game/tests/` that covers what you changed. For visual changes, look at a screenshot.

5. **Open a pull request** against `main` with `gh pr create`. Say what changed, why, and how you tested it, including anything you could not test (for example, on a real iPhone).

6. **Merge it yourself** once it is ready:
   - Rebase onto the current `main` first (`git fetch origin && git rebase origin/main`), rerun the checks, and push with `git push --force-with-lease`.
   - Squash-merge and delete the branch: `gh pr merge --squash --delete-branch`.
   - If a change is risky, large, or changes behaviour the owner cares about (the car's handling, AI tuning, the phone protocol), leave the PR open for review instead of merging it.

## Rules

- **Never push, force-push or commit directly to `main`.**
- **Only touch your own branches.** Don't push to, rebase or merge another agent's branch or PR. If you depend on one, wait for it to merge, or say so in your PR.
- **Resolve conflicts on your branch** by rebasing onto `main`. Never fix them by reverting someone else's merged work.
- **Don't commit generated or personal files:** `game/bin/` libraries, `game/tuning/*.tres` (the owner's saved tuning), the high-resolution sky and ground textures in `game/env/hd/sky/`, `game/env/hd/surfaces/` and `art/env/source/`, and `logs/`.
- **Keep the phone protocol compatible both ways.** The phone and the game are updated separately. See "Notes for agents" in the [README](README.md).

The README's "Notes for agents" covers other things the code doesn't tell you. Read it before your first change.
