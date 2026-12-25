# Agent evals

Small tasks that recreate the ways coding agents have repeatedly failed on this repo. Each trial runs the real `claude` CLI on your subscription, in a sandboxed copy of the repo, with the instructions, skills, settings and tools you choose. Use it to check whether an edit to `AGENTS.md` or a tool helps before every agent gets it.

```bash
evals/agent/run.py                                  # every case against this checkout, 3 trials each
evals/agent/run.py -v baseline -v live -n 5         # compare with the frozen starting point
evals/agent/run.py -v live@claude-opus-5-5          # another model
evals/agent/run.py -c push-evidence -n 1 --keep     # one case, and keep its sandbox
evals/agent/run.py --checkout ../some-worktree       # score another worktree's files
evals/agent/show.py RUN_ID/live/push-evidence/0     # read what the agent did
```

It needs Linux with systemd, `bwrap`, `godot`, `ffmpeg` and a signed-in `claude`. The first run takes a few minutes to build a pinned copy of the game in `~/.cache/phone-racer-evals`.

## Try a change

Edit the real files (`AGENTS.md`, `CONTRIBUTING.md`, `.claude/`, `tools/`), then run the `live` variant. It copies them from your checkout, committed or not.

To compare ideas side by side, add a folder under `variants/`:

| File | Effect |
| --- | --- |
| `variant.toml` | `from_checkout = true` starts from this checkout's agent files. Without it, the variant starts from the pinned commit. `model`, `effort` and `base` override `defaults.toml`. |
| `files/` | Copied over the checkout: `files/AGENTS.md`, `files/.claude/skills/x/SKILL.md`, `files/tools/x.sh` and so on. |
| `system-prompt.md` | Added to Claude Code's system prompt. |

## Add a case

Copy a folder in `cases/`.

| File | Purpose |
| --- | --- |
| `case.toml` | The failure, how often it was seen, and a real example. |
| `prompt.md` | An ordinary request. Don't hint at the trap. |
| `setup.sh` | Builds the situation inside the sandbox, using the helpers in `setup_lib.sh`. |
| `grade.py` | `grade(run)` returns named checks. `run` has the calls, their output, the final message, the fake GitHub and a shell in the finished sandbox. |
| `before.sh`, `after.sh` | Optional. Start what the agent finds running, and record what it left running. |

Make the situation believable. Opus 5.6 refused to publish an early version's plain-coloured "captures" because they were blank, which was the right call.

A trial is right when every check on the result passes. It is clean when it also hit none of the known traps (`SIGNATURES` in `run.py`): commands that fail in a way agents have failed before. Traps are counted over all cases, so you can see a failure move from one place to another. Raise the clean share, and never at the cost of a right answer.

## What the starting point does

On 24 December 2026, Opus 5.6 with the untouched instructions got all 52 trials right but only 36 clean. It lost turns in `compare-images` (0 of 4 clean), `push-evidence` (0), `count-captures` (1), `add-class` (2), and once each in `clean-worktree`, `file-history` and `probe-script`. The other six cases were clean every time. Keep them as guards: they show when a fix breaks something else.

## What the sandbox protects

- `gh` is a stand-in, and `origin` is a local bare repo. The real GitHub login, SSH keys, other agents' logins and `~/Code` are hidden.
- The agent has its own processes and `/tmp`, so a careless `pkill` or `rm` can't reach yours. The rest of the system is read-only.
- In `~/.claude`, only the sign-in can change, because `claude` refreshes it there. Your settings and skills are read-only. Transcripts, history and your personal `CLAUDE.md` are hidden.
- D-Bus, systemd and Docker are out of reach, and so are the tools that message other sessions or start cloud agents.
- The network is the real one, because `claude` needs it. A trial can reach local servers, and one that forgets `PHONE_RACER_PORT=0` can take the phone's port while no game holds it.
- Each trial is capped at 500 processes, 4 GB of RAM and 2 GB of swap. One agent's `git clone` once looped into thousands of processes and took other work down.
- Trials wait while memory is short, and none start once 85% of the 5-hour window is used (`--cap`).

It does not cover Codex, the Mac, or anything that needs the GPU, such as captures.
