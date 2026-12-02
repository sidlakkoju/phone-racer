import json
import re
import sys
from pathlib import Path

game = Path(sys.argv[1]).resolve()


def res_path(p):
    return game / p.removeprefix("res://")


def read(path):
    return path.read_text() if path.exists() else ""


def ext_resources(text):
    return {m.group(2): m.group(1) for m in re.finditer(r'\[ext_resource[^\]]*path="([^"]+)"[^\]]*id="([^"]+)"', text)}


def value(text, key):
    m = re.search(rf"^{key} = (.+)$", text, re.M)
    return m.group(1).strip() if m else None


def number(text, key, default):
    v = value(text, key)
    try:
        return float(v) if v is not None else default
    except ValueError:
        return default


catalog = read(game / "scripts/car/car_catalog.gd")
paths = re.findall(r'"(res://[^"]+\.tres)"', catalog.split("PATHS", 1)[1].split("\n", 1)[0]) if "PATHS" in catalog else []
cars = []
for p in paths:
    text = read(res_path(p))
    if not text:
        continue
    ext = ext_resources(text)
    car_id = (value(text, "id") or "").strip('"')
    detailed = (value(text, "detailed_model_path") or "").strip('"')
    model_ref = re.search(r'ExtResource\("([^"]+)"\)', value(text, "model") or "")
    model = ext.get(model_ref.group(1), "") if model_ref else ""
    source = ""
    for candidate in (detailed, model):
        if candidate and res_path(candidate).exists():
            source = str(res_path(candidate))
            break
    tune_ref = re.search(r'ExtResource\("([^"]+)"\)', value(text, "factory_tuning") or "")
    tune = read(res_path(ext[tune_ref.group(1)])) if tune_ref and tune_ref.group(1) in ext else ""
    paint = re.search(r"Color\(([\d.]+), ([\d.]+), ([\d.]+)", value(text, "paints") or "")
    cars.append({
        "id": car_id,
        "source": source,
        "standin": {
            "length": number(tune, "body_length", 4.2),
            "width": number(tune, "body_width", 1.8),
            "wheelbase": number(tune, "wheelbase", 2.7),
            "track": number(tune, "track_front", 1.6),
            "wheel_radius": number(tune, "wheel_radius_front", 0.33),
            "wheel_width": number(tune, "wheel_width_front", 0.24),
            "color": [float(c) for c in paint.groups()] if paint else [0.8, 0.8, 0.8],
        },
    })
catalog_path = Path(sys.argv[2]) if len(sys.argv) > 2 else None
if catalog_path and catalog_path.exists():
    listed = json.loads(catalog_path.read_text()).get("cars", [])
    known = {c["id"]: c for c in cars}
    ordered = []
    for entry in listed:
        car = known.get(entry.get("id"), {"id": entry.get("id"), "source": "", "standin": {
            "length": 4.2, "width": 1.8, "wheelbase": 2.7, "track": 1.6, "wheel_radius": 0.33, "wheel_width": 0.24, "color": [0.8, 0.8, 0.8]}})
        source = entry.get("source", "")
        if source and res_path(source).exists():
            car["source"] = str(res_path(source))
        elif "source" in entry:
            car["source"] = ""
        ordered.append(car)
    cars = ordered
json.dump(cars, sys.stdout, indent=1)
