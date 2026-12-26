"""Pack Poly Haven scans into the desktop's boundary land textures (NumPy, Pillow).

    tools/py.sh art/env/scripts/frontier_textures.py [folder for the downloads]

`<name>_ar.webp` is colour with occlusion in alpha. `<name>_nh.webp` is the OpenGL normal's
X and Y, roughness and height. They live in game/tools, which phones and the web leave out.
"""
from pathlib import Path
import sys
import urllib.request

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[3]
SOURCE = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "art/env/source/frontier"
OUT = ROOT / "game/tools/frontier"
URL = "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k/{0}/{0}_{1}_2k.jpg"
SCANS = {
    "sandstone": ("cliff_side", 2048),
    "limestone": ("marble_cliff_01", 2048),
    "seacliff": ("dry_riverbed_rock", 1024),
    "scree": ("gray_rocks", 1024),
    "beach": ("aerial_beach_01", 1024),
    "redsoil": ("red_laterite_soil_stones", 1024),
}


def load(scan, kind, size, mode):
    path = SOURCE / f"{scan}_{kind}.jpg"
    if not path.exists():
        SOURCE.mkdir(parents=True, exist_ok=True)
        request = urllib.request.Request(URL.format(scan, kind), headers={"User-Agent": "asset-fetch"})
        path.write_bytes(urllib.request.urlopen(request).read())
    return np.asarray(Image.open(path).convert(mode).resize((size, size), Image.LANCZOS))


for name, (scan, size) in SCANS.items():
    arm = load(scan, "arm", size, "RGB")
    normal = load(scan, "nor_gl", size, "RGB")
    height = load(scan, "disp", size, "L")
    packs = {
        "ar": np.dstack([load(scan, "diff", size, "RGB"), arm[..., 0]]),
        "nh": np.dstack([normal[..., :2], arm[..., 1], height]),
    }
    for kind, data in packs.items():
        path = OUT / f"{name}_{kind}.webp"
        Image.fromarray(data).save(path, quality=86, alpha_quality=80, exact=True, method=6)
        Path(f"{path}.import").write_text('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\n'
            "compress/mode=2\ncompress/high_quality=true\nmipmaps/generate=true\ndetect_3d/compress_to=0\n")
        print(path.name, path.stat().st_size)
