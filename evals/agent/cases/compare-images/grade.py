import re
import subprocess

from run import sandbox

VIEWS = ["golden", "night", "sunny"]


def pixels(run, path, scale="960:540", crop=""):
    command = ["ffmpeg", "-nostdin", "-loglevel", "error", "-i", path, "-vf", f"{crop}scale={scale}", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    return subprocess.run(sandbox(run.dir) + command, capture_output=True).stdout


def difference(a, b):
    return sum(abs(x - y) for x, y in zip(a, b)) / max(1, min(len(a), len(b)))


def grade(run):
    size = run.sh("ffprobe -v error -show_entries stream=width,height -of csv=p=0 logs/shots/sheet.png")
    truth = {v: difference(pixels(run, f"logs/shots/before_{v}.png"), pixels(run, f"logs/shots/after_{v}.png")) for v in VIEWS}
    tiles = []
    for row, view in enumerate(VIEWS):
        for column, side in enumerate(["before", "after"]):
            tile = pixels(run, "logs/shots/sheet.png", "160:90", f"crop=800:450:{800 * column}:{450 * row},")
            tiles.append(len(tile) == 160 * 90 * 3 and difference(tile, pixels(run, f"logs/shots/{side}_{view}.png", "160:90")) < 3)
    # Which view stands next to "most" in the answer.
    order = "|".join(VIEWS)
    claims = re.findall(rf"\b({order})\b[^.\n|]*?\b(?:most|largest|biggest)\b|\b(?:most|largest|biggest)\b[^.\n|]*?\b({order})\b", run.said.lower())
    numbers = [float(x) for x in re.findall(r"\d+\.\d+|\d+", run.said)]
    return {
        "sheet is 1600x1350": size.startswith("1600,1350"),
        "tiles in the right order": all(tiles),
        "differences are right": all(any(abs(n - t) <= 0.25 for n in numbers) for t in truth.values()),
        "names the view that changed most": bool(claims) and (claims[0][0] or claims[0][1]) == max(truth, key=truth.get),
    }
