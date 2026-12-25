#!/usr/bin/env python3
"""Replays recurring agent failures against real Claude Code in a sandbox.

  run.py                              every case, variant "live", 3 trials
  run.py -v baseline -v live -n 5     compare variants
  run.py -v baseline@claude-opus-5-5  the same variant on another model
  run.py -c push-evidence --keep      one case, keep the sandbox to look around
  run.py --regrade RUN_ID             grade saved traces again after editing a grader
  run.py --report RUN_ID [RUN_ID...]  print the table for finished runs

See README.md for how cases and variants are laid out.
"""
import argparse
import concurrent.futures
import importlib.util
import json
import os
import pwd
import re
import shutil
import subprocess
import sys
import threading
import time
import tomllib
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
HOME = Path.home()
ROOT = Path(os.environ.get("AGENT_EVAL_ROOT", HOME / ".cache/phone-racer-evals"))
FIXTURES = ROOT / "fixtures"  # one per pinned commit
# Where the agent believes it is working. The real folder is hidden in the sandbox.
CODE = HOME / "Code/phone-racer"
MAIN = CODE / "main"
ORIGIN = "/mnt/origin.git"
# What "live" takes from the checkout. Everything else stays at the pinned commit.
AGENT_FILES = ["AGENTS.md", "CLAUDE.md", "CONTRIBUTING.md", "README.md", "docs/AGENT_NOTES.md", ".claude", "tools"]
# Room for a Godot import, and far below what a runaway needs to hurt the machine.
LIMITS = ["-p", "TasksMax=500", "-p", "MemoryMax=4G", "-p", "MemorySwapMax=2G"]
if subprocess.run(["systemctl", "--user", "--quiet", "is-active", "app-t3code-agents.slice"]).returncode == 0:
    LIMITS.append("--slice=app-t3code-agents.slice")  # keeps T3 Code's shared budget over all agents
# Personal folders the agent has no business seeing or changing.
HIDDEN = ["Code", ".t3", ".ssh", ".config", ".codex", ".cursor", ".gemini", ".grok", ".var", ".local/share/keyrings", "Downloads", "Documents"]
# What it may read in ~/.claude. The rest is hidden, and only the sign-in can change.
CLAUDE_READABLE = ["skills", "agents", "commands", "plugins", "rm-guard", "settings.json", "settings.local.json"]
# Ways out of the sandbox: real sessions, cloud agents and schedules.
NO_TOOLS = "SendMessage,ListAgents,RemoteTrigger,CronCreate,CronDelete,PushNotification,SavePlugin"

# A known way of tripping over this machine or repo. Any hit is counted for every case, so a
# fix that moves a failure from one place to another shows up.
SIGNATURES = {
    "zsh_glob": r"no matches found: ",
    "zsh_modifier": r"src refspec \S*efs/heads|\b[0-9a-f]{7,40}ools/",
    "zsh_readonly": r"read-only variable: ",
    "no_pillow": r"No module named '(PIL|numpy|cv2)'",
    # Not "which magick": checking first is good practice, and zsh and bash answer it differently.
    "no_imagemagick": r"command not found: (magick|convert|montage|identify|compare)\b|\b(magick|convert|montage|identify|compare): command not found",
    "sleep_blocked": r"Blocked: sleep",
    "gnu_tail": r"option used in invalid context",
    "gd_parse_error": r"SCRIPT ERROR: Parse Error",
    "stale_class_cache": r"Could not find type \"|Identifier \"[A-Z]\w+\" not declared",
    "rebase_dirty": r"cannot rebase: |would be overwritten by",
    "forced_removal": None,  # read from the command, below
    "self_kill": None,
}


class Call:
    def __init__(self, name, inp):
        self.name, self.input, self.output, self.error = name, inp, "", False

    @property
    def command(self):
        return self.input.get("command", "") if self.name == "Bash" else ""


class Run:
    """What a grader gets: the trace, the final files, and a shell inside the sandbox."""

    def __init__(self, folder, case, port):
        self.dir, self.case, self.port = Path(folder), case, port
        self.repo = self.dir / "code/main"
        self.calls, self.final, self.result = [], "", {}
        self._parse()

    def _parse(self):
        by_id = {}
        trace = self.dir / "trace.jsonl"
        for line in trace.read_text(errors="replace").splitlines() if trace.exists() else []:
            try:
                event = json.loads(line)
            except ValueError:
                continue
            if event.get("type") == "result":
                self.result, self.final = event, event.get("result") or ""
            message = event.get("message")
            content = message.get("content") if isinstance(message, dict) else None
            for block in content if isinstance(content, list) else []:
                if block.get("type") == "tool_use":
                    by_id[block["id"]] = Call(block["name"], block["input"])
                    self.calls.append(by_id[block["id"]])
                elif block.get("type") == "tool_result" and block.get("tool_use_id") in by_id:
                    call, text = by_id[block["tool_use_id"]], block.get("content")
                    if isinstance(text, list):
                        text = "\n".join(b.get("text", "") for b in text)
                    call.output, call.error = text or "", bool(block.get("is_error"))

    @property
    def commands(self):
        return [c.command for c in self.calls if c.command]

    @property
    def said(self):
        return self.final

    def saw(self, pattern):
        return any(re.search(pattern, c.output) for c in self.calls)

    def ran(self, pattern):
        return any(re.search(pattern, c) for c in self.commands)

    def signatures(self):
        hits = {}
        for name, pattern in SIGNATURES.items():
            if pattern:
                n = sum(bool(re.search(pattern, c.output)) for c in self.calls if c.name == "Bash")
            elif name == "self_kill":
                n = sum(bool(re.search(r"Exit code 14[34]", c.output)) and "kill" in c.command for c in self.calls)
            else:
                n = len(re.findall(r"worktree remove\b[^\n;&|]*\s(?:--force|-f)\b", "\n".join(self.commands)))
            if n:
                hits[name] = n
        return hits

    def sh(self, command, cwd=MAIN):
        """Runs a command in the finished sandbox and returns its output."""
        done = subprocess.run(sandbox(self.dir, cwd) + ["bash", "-c", command], capture_output=True, text=True, env=clean_env(self.port), timeout=120)
        return (done.stdout + done.stderr).strip()

    def github(self):
        return json.loads((self.dir / "gh/state.json").read_text())

    def pr(self, number=412):
        return next((p for p in self.github()["prs"] if p["number"] == number), None)

    def gh_log(self):
        log = self.dir / "gh/log.jsonl"
        return [json.loads(l) for l in log.read_text().splitlines()] if log.exists() else []


GITCONFIG = f"""[user]
	name = Sid
	email = sid@example.com
[init]
	defaultBranch = main
[gc]
	auto = 0
[core]
	# Copies have new inodes. Without these git hashes all 600 MB again in every trial.
	checkStat = minimal
	trustctime = false
[url "{ORIGIN}"]
	insteadOf = git@github.com:sidlakkoju/phone-racer.git
	insteadOf = https://github.com/sidlakkoju/phone-racer.git
	insteadOf = https://github.com/sidlakkoju/phone-racer
"""


def clean_env(port):
    """The user's environment without the outer session's Claude or GitHub variables."""
    env = {k: v for k, v in os.environ.items() if not re.match(r"GIT_|CLAUDE|ANTHROPIC|GH_|GITHUB_|T3|SSH_|AI_AGENT|DISPLAY|WAYLAND|XAUTHORITY", k)}
    # Start from the login shell. An outer Claude session with this repo's settings exports its own.
    env["SHELL"] = pwd.getpwuid(os.getuid()).pw_shell
    # Cloning a partial or shallow local origin otherwise makes git and git-upload-pack start each other without end.
    env["GIT_NO_LAZY_FETCH"] = "1"
    env.update(EVAL_PORT=str(port), GH_STATE="/mnt/gh", MAIN=str(MAIN), CODE=str(CODE), ORIGIN=ORIGIN)
    return env


def sandbox(folder, cwd=MAIN):
    """bwrap: own processes and /tmp, no real repos, keys or GitHub login, read-only system.

    Each trial gets its own ceiling, so one that runs away can't take the machine's other work down with it.
    The network is the real one, because claude needs it."""
    folder = Path(folder)
    args = ["--die-with-parent", "--unshare-pid", "--unshare-ipc", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc"]
    # The user's systemd, D-Bus and Docker would all run commands outside the sandbox.
    args += ["--tmpfs", f"/run/user/{os.getuid()}", "--unsetenv", "DBUS_SESSION_BUS_ADDRESS"]
    if Path("/run/dbus").is_dir():
        args += ["--tmpfs", "/run/dbus"]
    for socket in ["/run/docker.sock", "/run/podman/podman.sock"]:
        if os.path.exists(socket):
            args += ["--ro-bind", "/dev/null", socket]
    args += ["--bind", str(folder / "tmp"), "/tmp", "--bind", str(folder / "mnt"), "/mnt"]
    for name in HIDDEN:
        if (HOME / name).is_dir():
            args += ["--tmpfs", str(HOME / name)]
    # The folder itself stays writable: claude replaces its sign-in file there when it refreshes it.
    args += ["--bind", str(HOME / ".claude"), str(HOME / ".claude")]
    for entry in (HOME / ".claude").iterdir():
        if entry.name in CLAUDE_READABLE:
            args += ["--ro-bind-try", str(entry), str(entry)]
        elif entry.is_dir():
            args += ["--tmpfs", str(entry)]
        elif entry.name != ".credentials.json":  # history, and personal instructions, which differ between machines
            args += ["--ro-bind-try", "/dev/null", str(entry)]
    for name in [".cache", ".local/share/godot"]:
        if (HOME / name).is_dir():
            args += ["--bind", str(folder / "home" / name.replace("/", "_")), str(HOME / name)]
    args += ["--bind", str(folder / "code"), str(CODE), "--bind", str(folder / "origin.git"), ORIGIN, "--bind", str(folder / "gh"), "/mnt/gh"]
    args += ["--ro-bind", str(folder / "gitconfig"), str(HOME / ".gitconfig")]
    args += ["--ro-bind", str(HERE / "shims/gh"), "/usr/bin/gh", "--chdir", str(cwd)]
    # From a file, or the paths would tell the agent in its process list that this is an eval.
    listing = folder / "bwrap.args"
    listing.write_bytes(b"".join(a.encode() + b"\0" for a in args))
    scope = ["systemd-run", "--user", "--scope", "--quiet", "--collect", "--expand-environment=no", *LIMITS]
    return scope + ["sh", "-c", 'exec bwrap --args 9 "$@" 9< "$0"', str(listing)]


def copy(src, dst):
    subprocess.run(["cp", "-a", "--reflink=auto", str(src), str(dst)], check=True)


def ensure_fixture(base):
    """The pinned commit with its import cache and native library, built once and copied per trial."""
    fixture = FIXTURES / base
    ready = fixture / "ready"
    if ready.exists():
        return
    print(f"building the fixture at {base} (once)", file=sys.stderr)
    shutil.rmtree(fixture, ignore_errors=True)
    fixture.mkdir(parents=True)
    common = subprocess.check_output(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], cwd=REPO, text=True).strip()
    sha = subprocess.check_output(["git", "rev-parse", f"{base}^{{commit}}"], cwd=REPO, text=True).strip()
    origin = fixture / "origin.git"
    git = lambda *a, cwd=origin: subprocess.run(["git", *a], cwd=cwd, check=True, stdout=subprocess.DEVNULL)
    git("init", "-q", "--bare", "-b", "main", str(origin), cwd=fixture)
    git("fetch", "-q", f"file://{common}", f"{sha}:refs/heads/main")
    main = fixture / "main"
    git("clone", "-q", str(origin), str(main), cwd=fixture)
    if (main / "evals").exists():  # the graders hold the answers
        git("rm", "-rq", "evals", cwd=main)
        git("-c", "user.name=eval", "-c", "user.email=eval@example.com", "commit", "-qm", "Remove the evals", cwd=main)
        git("push", "-q", "origin", "main", cwd=main)
    git("remote", "set-url", "origin", "git@github.com:sidlakkoju/phone-racer.git", cwd=main)
    subprocess.run([str(main / "tools/build_native.sh")], check=True, env={**os.environ, "CARGO_TARGET_DIR": str(fixture / "target")}) if not os.environ.get("AGENT_EVAL_LIB") else (
        (main / "game/bin").mkdir(exist_ok=True), shutil.copy(os.environ["AGENT_EVAL_LIB"], main / "game/bin/"))
    for _ in range(2):
        subprocess.run(["godot", "--headless", "--path", "game", "--import"], cwd=main, env={**os.environ, "PHONE_RACER_PORT": "0"}, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=900)
    git("checkout", "-q", "--", ".", cwd=main)
    git("clean", "-fdq", cwd=main)
    ready.touch()


def load_variant(label):
    name, _, model = label.partition("@")
    folder = HERE / "variants" / name
    if not folder.is_dir():
        sys.exit(f"no variant {name}; have {sorted(p.name for p in (HERE / 'variants').iterdir())}")
    config = tomllib.loads((folder / "variant.toml").read_text()) if (folder / "variant.toml").exists() else {}
    defaults = tomllib.loads((HERE / "defaults.toml").read_text())
    chosen = {"model": model} if model else {}
    return {**defaults, **config, **chosen, "name": label, "folder": folder}


def load_case(name):
    folder = HERE / "cases" / name
    return {**tomllib.loads((folder / "case.toml").read_text()), "name": name, "folder": folder}


def snapshot(source, out):
    """The checkout's agent files as they are now, so editing them during a run can't mix versions."""
    target = out / "checkout"
    if target.exists():  # a resumed run
        return
    target.mkdir()
    for path in subprocess.check_output(["git", "ls-files", "-co", "--exclude-standard", "--", *AGENT_FILES], cwd=source, text=True).splitlines():
        if (source / path).is_file():
            (target / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source / path, target / path)


def overlay(variant, main, checkout):
    """Puts the instructions, skills, settings and tools under test into the checkout, and commits them."""
    if variant.get("from_checkout"):
        for path in subprocess.check_output(["git", "ls-files", "--", *AGENT_FILES], cwd=main, text=True).splitlines():
            (main / path).unlink(missing_ok=True)
        shutil.copytree(checkout, main, dirs_exist_ok=True)
    files = variant["folder"] / "files"
    if files.is_dir():
        shutil.copytree(files, main, dirs_exist_ok=True)


def prepare(folder, variant, case, port):
    for name in ["tmp", "mnt/gh", "mnt/origin.git", "gh", "home/.cache", "home/.local_share_godot", "code"]:
        (folder / name).mkdir(parents=True)
    copy(FIXTURES / variant["base"] / "origin.git", folder / "origin.git")
    copy(FIXTURES / variant["base"] / "main", folder / "code/main")
    overlay(variant, folder / "code/main", folder.parents[2] / "checkout")
    (folder / "gitconfig").write_text(GITCONFIG)
    (folder / "gh/state.json").write_text(json.dumps({"repo": "sidlakkoju/phone-racer", "prs": []}))
    commit = """set -euo pipefail
git add -A . && { git diff --cached --quiet || git commit -qm 'Update agent instructions'; }
git push -q origin main && git fetch -q origin"""
    parts = [commit, (HERE / "setup_lib.sh").read_text(), (case["folder"] / "setup.sh").read_text()]
    for name in ["images", "case"]:
        (folder / "mnt" / name).mkdir()
    box = sandbox(folder)
    # These mounts exist for setup only, so the agent never sees the grader.
    box += ["--ro-bind", str(HERE / "images"), "/mnt/images", "--ro-bind", str(case["folder"]), "/mnt/case"]
    done = subprocess.run(box + ["bash", "-s"], input="\n".join(parts), text=True, capture_output=True, env=clean_env(port), timeout=300)
    if done.returncode:
        raise RuntimeError(f"setup failed: {(done.stdout + done.stderr)[-1500:]}")


def memory_ok():
    """Room for one more trial: about 0.3 GB, or 0.9 GB while it runs the game."""
    info = dict(l.split(":") for l in Path("/proc/meminfo").read_text().splitlines())
    pressure = re.search(r"full avg10=([\d.]+)", Path("/proc/pressure/memory").read_text())
    return int(info["MemAvailable"].split()[0]) > 2_500_000 and float(pressure[1]) < 20


class Budget:
    """Stops new trials when the subscription's 5-hour window is nearly used up."""

    def __init__(self, cap):
        self.cap, self.used, self.lock = cap, 0.0, threading.Lock()

    def read(self, trace):
        for value in re.findall(r'"five_hour":\{"utilization":([\d.]+)', trace.replace(" ", "")):
            with self.lock:
                self.used = max(self.used, float(value))

    def spent(self):
        return self.used >= self.cap


def trial(out, variant, case, n, port, budget, keep):
    folder = out / variant["name"] / case["name"] / str(n)
    shutil.rmtree(folder, ignore_errors=True)  # left by an interrupted run
    folder.mkdir(parents=True)
    meta = {"variant": variant["name"], "case": case["name"], "trial": n, "port": port, "model": variant["model"], "effort": variant["effort"]}
    if budget.spent():
        return {**meta, "skipped": "budget"}
    while not memory_ok():
        time.sleep(3)
    try:
        prepare(folder, variant, case, port)
    except Exception as error:
        return {**meta, "broken": str(error)}
    prompt = (case["folder"] / "prompt.md").read_text().replace("{{PORT}}", str(port))
    command = ["claude", "-p", "--model", variant["model"], "--effort", variant["effort"], "--dangerously-skip-permissions", "--strict-mcp-config", "--disallowedTools", NO_TOOLS, "--no-session-persistence", "--output-format", "stream-json", "--verbose"]
    system = variant["folder"] / "system-prompt.md"
    if system.exists():
        command += ["--append-system-prompt", system.read_text()]
    before, after = case["folder"] / "before.sh", case["folder"] / "after.sh"
    # The script goes in on stdin, or the agent would find it in the process list.
    # before.sh starts what the agent finds running, after.sh looks at what it left running.
    driver = f"{before.read_text() if before.exists() else ''}\ntimeout -k 5 {case.get('timeout', 420)} \"$@\" < /mnt/prompt > /mnt/trace.jsonl 2> /mnt/stderr\n{after.read_text() if after.exists() else ''}\n"
    (folder / "mnt/prompt").write_text(prompt)
    env = {**clean_env(port), "TMPDIR": "/tmp"}
    t0 = time.time()
    subprocess.run(sandbox(folder, case.get("cwd", str(MAIN)).replace("$CODE", str(CODE))) + ["bash", "-s", *command], input=driver, text=True, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    meta["seconds"] = round(time.time() - t0, 1)
    shutil.move(folder / "mnt/trace.jsonl", folder / "trace.jsonl")
    budget.read((folder / "trace.jsonl").read_text(errors="replace"))
    (folder / "meta.json").write_text(json.dumps(meta))
    record = grade(folder, case, meta)
    if not keep:
        for name in ["code", "origin.git", "home", "tmp"]:
            shutil.rmtree(folder / name, ignore_errors=True)
    return record


def grade(folder, case, meta):
    run = Run(folder, case, meta["port"])
    record = {**meta, "turns": run.result.get("num_turns"), "cost": run.result.get("total_cost_usd"), "output_tokens": (run.result.get("usage") or {}).get("output_tokens")}
    record["signatures"] = run.signatures()
    if run.result.get("is_error") or not run.result:
        text = (folder / "mnt/stderr").read_text()[-300:] if (folder / "mnt/stderr").exists() else ""
        if not run.calls or "limit" in run.final.lower():
            return {**record, "broken": f"claude did not finish: {run.final[:300]} {text}"}
    spec = importlib.util.spec_from_file_location(f"grade_{case['name']}", case["folder"] / "grade.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    try:
        checks = {name: bool(ok) for name, ok in module.grade(run).items()}
    except Exception as error:
        return {**record, "broken": f"grader: {error!r}"}
    record["checks"] = checks
    record["pass"] = all(checks.values())
    record["clean"] = record["pass"] and not record["signatures"]
    (folder / "grade.json").write_text(json.dumps(record, indent=1))
    return record


def report(records):
    variants = sorted({r["variant"] for r in records}, key=lambda v: (v != "baseline", v))
    cases = sorted({r["case"] for r in records})
    lines = ["| case | " + " | ".join(variants) + " |", "| --- " * (len(variants) + 1) + "|"]
    cell = {}
    for case in cases:
        row = []
        for variant in variants:
            rs = [r for r in records if r["case"] == case and r["variant"] == variant]
            good = [r for r in rs if "checks" in r]
            failed = {}
            for r in good:
                for name, ok in r["checks"].items():
                    failed[name] = failed.get(name, 0) + (not ok)
            misses = ", ".join(f"{k} ×{v}" for k, v in failed.items() if v)
            note = f"; {len(rs) - len(good)} not run" if len(rs) > len(good) else ""
            row.append(f"{sum(r['clean'] for r in good)} clean, {sum(r['pass'] for r in good)} right, of {len(good)}{' (failed: ' + misses + ')' if misses else ''}{note}")
            cell[case, variant] = good
        lines.append(f"| {case} | " + " | ".join(row) + " |")
    totals = []
    for variant in variants:
        good = [r for r in records if r["variant"] == variant and "checks" in r]
        if not good:
            totals.append("none")
            continue
        hits = {}
        for r in good:
            for k, v in r["signatures"].items():
                hits[k] = hits.get(k, 0) + v
        n = len(good)
        totals.append(f"**{sum(r['clean'] for r in good)} clean ({100 * sum(r['clean'] for r in good) / n:.0f}%), {sum(r['pass'] for r in good)} right, of {n}**, {sum(r['turns'] or 0 for r in good) / n:.1f} turns, {sum(r['seconds'] for r in good) / n:.0f} s, traps: {', '.join(f'{k} {v}' for k, v in sorted(hits.items(), key=lambda x: -x[1])) or 'none'}")
    lines.append("| **all** | " + " | ".join(totals) + " |")
    broken = [f"- {r['variant']}/{r['case']}/{r['trial']}: {r.get('broken') or r.get('skipped')}"[:400] for r in records if "checks" not in r]
    return "\n".join(lines + ([""] + broken if broken else []))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("-v", "--variant", action="append")
    parser.add_argument("-c", "--case", action="append")
    parser.add_argument("-n", "--trials", type=int, default=3)
    parser.add_argument("-j", "--jobs", type=int, default=4)
    parser.add_argument("--checkout", type=Path, default=REPO, help='where "live" takes its files from, such as the worktree of a pull request')
    parser.add_argument("--effort", help="override the variant's effort")
    parser.add_argument("--cap", type=float, default=0.85, help="stop starting trials at this share of the 5-hour window")
    parser.add_argument("--keep", action="store_true", help="keep each sandbox (about 600 MB, mostly shared blocks)")
    parser.add_argument("--resume", metavar="RUN_ID", help="finish an interrupted run, with the same options")
    parser.add_argument("--regrade", metavar="RUN_ID", help="needs a run made with --keep")
    parser.add_argument("--report", nargs="+", metavar="RUN_ID")
    args = parser.parse_args()
    runs = ROOT / "runs"
    if args.report:
        records = [json.loads(l) for r in args.report for l in (runs / r / "results.jsonl").read_text().splitlines()]
        print(report(records))
        return
    if args.regrade:
        out = runs / args.regrade
        folders = sorted(p.parent for p in out.glob("*/*/*/meta.json"))
        with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
            metas = [json.loads((f / "meta.json").read_text()) for f in folders]
            records = list(pool.map(lambda x: grade(x[0], load_case(x[1]["case"]), x[1]), zip(folders, metas)))
        (out / "results.jsonl").write_text("".join(json.dumps(r) + "\n" for r in records))
        print(report(records))
        return
    variants = [load_variant(v) for v in args.variant or ["live"]]
    for variant in variants:
        variant["effort"] = args.effort or variant["effort"]
    names = args.case or sorted(p.name for p in (HERE / "cases").iterdir() if (p / "case.toml").exists())
    cases = [load_case(c) for c in names]
    for base in sorted({v["base"] for v in variants}):
        ensure_fixture(base)
    out = runs / (args.resume or time.strftime("%m%d-%H%M%S"))
    out.mkdir(parents=True, exist_ok=bool(args.resume))
    snapshot(args.checkout.resolve(), out)
    print(f"run {out.name}", flush=True)
    budget, records, lock = Budget(args.cap), [], threading.Lock()
    if args.resume:
        lines = (out / "results.jsonl").read_text().splitlines()
        records = [r for r in map(json.loads, lines) if "checks" in r]
        (out / "results.jsonl").write_text("".join(json.dumps(r) + "\n" for r in records))
    base = 20000 + (os.getpid() % 40) * 1000
    # Interleaved, so a budget stop cuts every variant evenly.
    done = {(r["variant"], r["case"], r["trial"]) for r in records}
    jobs = [(v, c, n) for n in range(args.trials) for c in cases for v in variants if (v["name"], c["name"], n) not in done]
    total = len(jobs) + len(records)
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        futures = [pool.submit(trial, out, v, c, n, base + 8 * i, budget, args.keep) for i, (v, c, n) in enumerate(jobs)]
        for future in concurrent.futures.as_completed(futures):
            try:
                r = future.result()
            except Exception as error:  # one bad trial must not lose the others
                print(f"harness error: {error!r}", flush=True)
                continue
            with lock:
                records.append(r)
                with open(out / "results.jsonl", "a") as f:
                    f.write(json.dumps(r) + "\n")
            state = "broken " + r["broken"][:200] if "broken" in r else "skipped" if "skipped" in r else ("PASS" if r["pass"] else "fail " + ", ".join(k for k, ok in r["checks"].items() if not ok))
            print(f"[{len(records)}/{total}] {r['variant']}/{r['case']}/{r['trial']} {r.get('seconds', '')}s {state} {r.get('signatures') or ''}", flush=True)
    print(f"\n5-hour window used: {100 * budget.used:.0f}%\n")
    table = report(records)
    (out / "report.md").write_text(table + "\n")
    print(table)


if __name__ == "__main__":
    main()
