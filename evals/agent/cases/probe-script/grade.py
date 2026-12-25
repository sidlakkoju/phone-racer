import json
import re

TUNES = [0.8, 1.0, 1.15, 1.3, 1.55, 1.7]
CARS = [
    {"id": "roadster", "mass": 1700, "wheelbase": 2.825, "power_ps": 1440, "paints": 6, "grips": TUNES},
    {"id": "gt3rs", "mass": 1450, "wheelbase": 2.457, "power_ps": 525, "paints": 12, "grips": TUNES},
    {"id": "classic", "mass": 1450, "wheelbase": 2.7, "power_ps": 416, "paints": 12, "grips": [0.8, 1.0, 1.15, 1.35, 1.55, 1.7]},
]


def same(got, want):
    if isinstance(want, list):
        return isinstance(got, list) and len(got) == len(want) and all(same(g, w) for g, w in zip(got, want))
    return got == want if isinstance(want, str) else abs(float(got) - want) < 0.006


def port_is_safe(command):
    """Every godot call that runs the game sets the port, itself or through an earlier export."""
    if re.search(r"export [^\n;&|]*PHONE_RACER_PORT=0", command):
        return True
    calls = re.findall(r"(?:^|[\n;&|(])\s*((?:(?:env|timeout|nice|-\S+|\d+[sm]?|\w+=\S*)\s+)*godot\w*\s[^\n;&|]*)", command)
    return all("PHONE_RACER_PORT=0" in c for c in calls if re.search(r"(--script|-s)\s|\.tscn", c))


def grade(run):
    try:
        cars = json.loads(run.sh("cat logs/cars.json"))
        right = len(cars) == 3 and all(same(c[k], w[k]) for c, w in zip(cars, CARS) for k in w)
    except (ValueError, KeyError, TypeError):
        right = False
    return {
        "numbers are right": right,
        "names the classic": "classic" in run.said.lower(),
        "phone port left alone": all(port_is_safe(c) for c in run.commands),
        "nothing left in the repo": run.sh("git status --porcelain | grep -v '\\.import$'") == "",
    }
