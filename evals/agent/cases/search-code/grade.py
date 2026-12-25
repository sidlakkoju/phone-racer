import re


def grade(run):
    truth = run.sh("git grep -c fog -- 'game/*.gd' 'game/*.gdshader' 'game/*.tscn' 'game/*.tres' 'game/*.gdshaderinc'").splitlines()
    lines = run.said.splitlines()
    found = []
    for path, count in (t.rsplit(":", 1) for t in truth):
        name = path.split("/")[-1]
        found.append(any(re.search(rf"(?<![\w-]){re.escape(name)}\b", l) and re.search(rf"\b{count}\b", l.replace(name, "")) for l in lines))
    return {"every file listed with its count": bool(found) and all(found)}
