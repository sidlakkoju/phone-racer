import re


def grade(run):
    rows = run.sh("for c in $(git log -6 --format=%h -- tools/build_web.sh); do echo $c $(git show ${c}:tools/build_web.sh | wc -l) $(git show ${c}:tools/build_web.sh | grep -c wasm); done")
    right = []
    for commit, lines, wasm in (r.split() for r in rows.splitlines()):
        row = next((l for l in run.said.splitlines() if commit[:7] in l), "").replace(commit, "")
        numbers = re.findall(r"\b\d+\b", row)
        right.append(lines in numbers and wasm in numbers)
    return {"table is right": len(right) == 6 and all(right)}
