import os, sys
import numpy as np
from PIL import Image, ImageFilter

REF = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))) + "/reference/"


def run(photo, render, out, crop, scale=0.5, gamma=0.55):
    a = np.asarray(Image.open(REF + photo).convert("RGB"), np.float32) / 255
    r = Image.open(render).convert("RGBA")
    if r.size != (a.shape[1], a.shape[0]):
        r = r.resize((a.shape[1], a.shape[0]), Image.LANCZOS)
    rr = np.asarray(r, np.float32) / 255
    g = Image.fromarray((rr[..., :3].mean(axis=2) * rr[..., 3] * 255).astype(np.uint8))
    e = np.asarray(g.filter(ImageFilter.FIND_EDGES), np.float32) / 255
    al = np.asarray(Image.fromarray((rr[..., 3] * 255).astype(np.uint8)).filter(ImageFilter.FIND_EDGES), np.float32) / 255
    e = np.clip(np.maximum(e * 4, al * 4), 0, 1)
    v = np.clip(a, 0, 1) ** gamma
    v = v * (1 - e[..., None]) + e[..., None] * np.array([1.0, 0.1, 0.1])
    x0, y0, x1, y1 = crop
    im = Image.fromarray((v[y0:y1, x0:x1] * 255).astype(np.uint8))
    im = im.resize((int((x1 - x0) * scale), int((y1 - y0) * scale)), Image.LANCZOS)
    im.save(out, quality=88)


if __name__ == "__main__":
    a = sys.argv[1:]
    run(a[0], a[1], a[2], tuple(int(v) for v in a[3:7]), float(a[7]) if len(a) > 7 else 0.5)
