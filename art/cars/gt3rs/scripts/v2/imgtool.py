import sys, json
import numpy as np
import OpenImageIO as oiio
from OpenImageIO import ImageBuf, ImageBufAlgo, ImageSpec, ROI


def load(path):
    b = ImageBuf(path)
    a = np.asarray(b.get_pixels(oiio.FLOAT))
    if a.ndim == 2:
        a = a[:, :, None]
    return a[:, :, :3] if a.shape[2] >= 3 else np.repeat(a[:, :, :1], 3, axis=2)


def save(path, a):
    a = np.clip(a, 0, 1).astype(np.float32)
    if a.ndim == 2:
        a = a[:, :, None]
    h, w, c = a.shape
    spec = ImageSpec(w, h, c, oiio.UINT8)
    b = ImageBuf(spec)
    b.set_pixels(ROI(0, w, 0, h), a)
    b.write(path)


def resize(a, w, h):
    src = ImageBuf(ImageSpec(a.shape[1], a.shape[0], a.shape[2], oiio.FLOAT))
    src.set_pixels(ROI(0, a.shape[1], 0, a.shape[0]), a.astype(np.float32))
    dst = ImageBufAlgo.resize(src, roi=ROI(0, w, 0, h, 0, 1, 0, a.shape[2]))
    return np.asarray(dst.get_pixels(oiio.FLOAT))


FONT = {
    "0": "111101101101111", "1": "010110010010111", "2": "111001111100111", "3": "111001111001111",
    "4": "101101111001001", "5": "111100111001111", "6": "111100111101111", "7": "111001001001001",
    "8": "111101111101111", "9": "111101111001111", "-": "000000111000000", ".": "000000000000010",
}


def text(a, x, y, s, col=(1, 0.2, 0.2), k=2):
    for ch in s:
        g = FONT.get(ch)
        if g:
            for i, bit in enumerate(g):
                if bit == "1":
                    r, c = divmod(i, 3)
                    yy, xx = y + r * k, x + c * k
                    if 0 <= yy < a.shape[0] - k and 0 <= xx < a.shape[1] - k:
                        a[yy:yy + k, xx:xx + k] = col
        x += 4 * k


def line(a, x0, y0, x1, y1, col):
    n = int(max(abs(x1 - x0), abs(y1 - y0))) + 1
    xs = np.round(np.linspace(x0, x1, n)).astype(int)
    ys = np.round(np.linspace(y0, y1, n)).astype(int)
    m = (xs >= 0) & (xs < a.shape[1]) & (ys >= 0) & (ys < a.shape[0])
    a[ys[m], xs[m]] = col


def boxblur(a, r):
    p = np.pad(a, ((r, r), (r, r), (0, 0)), mode="edge")
    cs = np.cumsum(np.cumsum(p, axis=0), axis=1)
    cs = np.pad(cs, ((1, 0), (1, 0), (0, 0)))
    k = 2 * r + 1
    h, w = a.shape[:2]
    return (cs[k:k + h, k:k + w] - cs[:h, k:k + w] - cs[k:k + h, :w] + cs[:h, :w]) / (k * k)


def local_contrast(c, r, k):
    g = np.sqrt(np.clip(c, 0, 1))
    b = boxblur(g, r)
    return np.clip(0.5 + k * (g - b) + 0.35 * (b - 0.5), 0, 1)


def grad(g):
    gy = np.zeros_like(g)
    gx = np.zeros_like(g)
    gy[1:-1] = g[2:] - g[:-2]
    gx[:, 1:-1] = g[:, 2:] - g[:, :-2]
    return gx, gy


def edge_view(c):
    g = boxblur(np.sqrt(np.clip(c, 0, 1)), 1).mean(axis=2)
    gx, gy = grad(g)
    m = np.hypot(gx, gy)
    e = np.clip(np.log1p(m * 400) / np.log(1 + 400 * 0.3), 0, 1)
    out = np.repeat((0.25 + 0.5 * g)[:, :, None], 3, axis=2) * (1 - e[:, :, None])
    out[:, :, 0] += e
    out[:, :, 1] += e * 0.9
    out[:, :, 2] += e * 0.9
    return 1 - np.clip(out, 0, 1) if False else np.clip(out, 0, 1)


def grid_crop(path, x0, y0, x1, y1, out, scale=1.0, step=50, gamma=1.0, polys=None, pts=None, grid=True):
    a = load(path) if isinstance(path, str) else path
    c = a[y0:y1, x0:x1].copy()
    if gamma <= -100:
        c = edge_view(c)
    elif gamma < 0:
        c = local_contrast(c, 30, -gamma)
    elif gamma != 1.0:
        c = c ** gamma
    w = int((x1 - x0) * scale)
    h = int((y1 - y0) * scale)
    if scale != 1.0:
        c = resize(c, w, h)
    c = np.ascontiguousarray(c)
    if grid:
        gx = (x0 // step + 1) * step
        while gx < x1:
            px = int((gx - x0) * scale)
            major = gx % (step * 2) == 0
            line(c, px, 0, px, h - 1, (1, 1, 0) if major else (0, 1, 1))
            if major:
                text(c, px + 3, 3, str(gx))
            gx += step
        gy = (y0 // step + 1) * step
        while gy < y1:
            py = int((gy - y0) * scale)
            major = gy % (step * 2) == 0
            line(c, 0, py, w - 1, py, (1, 1, 0) if major else (0, 1, 1))
            if major:
                text(c, 3, py + 3, str(gy))
            gy += step
    cols = [(1, 0, 0), (0, 1, 0), (1, 0, 1), (0, 0.5, 1), (1, 0.5, 0)]
    for i, p in enumerate(polys or []):
        col = cols[i % len(cols)]
        for (ax, ay), (bx, by) in zip(p[:-1], p[1:]):
            line(c, (ax - x0) * scale, (ay - y0) * scale, (bx - x0) * scale, (by - y0) * scale, col)
    for (ax, ay) in (pts or []):
        px, py = (ax - x0) * scale, (ay - y0) * scale
        line(c, px - 6, py, px + 6, py, (0, 1, 0))
        line(c, px, py - 6, px, py + 6, (0, 1, 0))
    save(out, c)


if __name__ == "__main__":
    args = sys.argv[1:]
    path, x0, y0, x1, y1, out = args[0], int(args[1]), int(args[2]), int(args[3]), int(args[4]), args[5]
    scale = float(args[6]) if len(args) > 6 else 1.0
    step = int(args[7]) if len(args) > 7 else 50
    gamma = float(args[8]) if len(args) > 8 else 1.0
    grid_crop(path, x0, y0, x1, y1, out, scale, step, gamma)
