import re

ROWS = {"astc8": (0, 3, 2), "boot-terrain": (4, 0, 0), "drawn": (0, 0, 0), "loopcam": (7, 12, 0), "sketch": (2, 1, 1), "venue": (0, 5, 0)}


def grade(run):
    right = {}
    for name, (shots, laps, packs) in ROWS.items():
        size = sum(1000 + i * 7 for i in range(1, shots + 1)) + sum(200 + i for i in range(1, laps + 1)) + 5000 * packs
        line = next((l for l in run.said.splitlines() if name in l and "|" in l), "")
        numbers = [int(n.replace(",", "")) for n in re.findall(r"\d[\d,]*", line.replace(name, ""))]
        right[name] = numbers[:4] == [shots, laps, packs, size]
    return {"table is right": all(right.values())}
