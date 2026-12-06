import os, sys
import numpy as np
from PIL import Image, ImageDraw

REF = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))) + "/reference/"


def load(path):
    return np.asarray(Image.open(path).convert("RGB"), np.float32) / 255.0


def grid_crop(path, x0, y0, x1, y1, out, scale=1.0, step=50, gamma=1.0, pts=None, polys=None):
    a = load(path) if isinstance(path, str) else path
    c = a[y0:y1, x0:x1].copy()
    if gamma != 1.0:
        c = np.clip(c, 0, 1) ** gamma
    im = Image.fromarray((np.clip(c, 0, 1) * 255).astype(np.uint8))
    w, h = int((x1 - x0) * scale), int((y1 - y0) * scale)
    im = im.resize((w, h), Image.LANCZOS)
    d = ImageDraw.Draw(im)
    if step:
        gx = (x0 // step + 1) * step
        while gx < x1:
            px = (gx - x0) * scale
            major = gx % (step * 2) == 0
            d.line([(px, 0), (px, h)], fill=(255, 255, 0) if major else (0, 200, 200), width=1)
            if major:
                d.text((px + 2, 2), str(gx), fill=(255, 80, 80))
            gx += step
        gy = (y0 // step + 1) * step
        while gy < y1:
            py = (gy - y0) * scale
            major = gy % (step * 2) == 0
            d.line([(0, py), (w, py)], fill=(255, 255, 0) if major else (0, 200, 200), width=1)
            if major:
                d.text((2, py + 2), str(gy), fill=(255, 80, 80))
            gy += step
    cols = [(255, 0, 0), (0, 255, 0), (255, 0, 255), (0, 128, 255), (255, 128, 0)]
    for i, p in enumerate(polys or []):
        d.line([((x - x0) * scale, (y - y0) * scale) for x, y in p], fill=cols[i % len(cols)], width=1)
    for (ax, ay) in (pts or []):
        px, py = (ax - x0) * scale, (ay - y0) * scale
        d.line([(px - 6, py), (px + 6, py)], fill=(0, 255, 0))
        d.line([(px, py - 6), (px, py + 6)], fill=(0, 255, 0))
    im.save(out, quality=88)


if __name__ == "__main__":
    a = sys.argv[1:]
    grid_crop(REF + a[0], int(a[1]), int(a[2]), int(a[3]), int(a[4]), a[5], float(a[6]) if len(a) > 6 else 1.0, int(a[7]) if len(a) > 7 else 50, float(a[8]) if len(a) > 8 else 1.0)
