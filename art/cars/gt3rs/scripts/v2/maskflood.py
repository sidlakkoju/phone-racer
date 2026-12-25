import sys, json
from collections import deque
import numpy as np
import imgtool as T


def flood(passable, seeds):
    h, w = passable.shape
    out = np.zeros((h, w), bool)
    q = deque()
    for (x, y) in seeds:
        if passable[y, x] and not out[y, x]:
            out[y, x] = True
            q.append((x, y))
    P = passable
    while q:
        x, y = q.popleft()
        if x > 0 and P[y, x - 1] and not out[y, x - 1]:
            out[y, x - 1] = True; q.append((x - 1, y))
        if x < w - 1 and P[y, x + 1] and not out[y, x + 1]:
            out[y, x + 1] = True; q.append((x + 1, y))
        if y > 0 and P[y - 1, x] and not out[y - 1, x]:
            out[y - 1, x] = True; q.append((x, y - 1))
        if y < h - 1 and P[y + 1, x] and not out[y + 1, x]:
            out[y + 1, x] = True; q.append((x, y + 1))
    return out


def edge_strength(a, blur=1):
    g = T.boxblur(a ** 0.5, blur)
    m = np.zeros(g.shape[:2])
    for c in range(3):
        gx, gy = T.grad(g[:, :, c])
        m = np.maximum(m, np.hypot(gx, gy))
    return m


def draw_poly(mask, pts, val, width=1):
    for (ax, ay), (bx, by) in zip(pts[:-1], pts[1:]):
        n = int(max(abs(bx - ax), abs(by - ay))) * 2 + 1
        xs = np.round(np.linspace(ax, bx, n)).astype(int)
        ys = np.round(np.linspace(ay, by, n)).astype(int)
        for dx in range(-width, width + 1):
            for dy in range(-width, width + 1):
                xx = np.clip(xs + dx, 0, mask.shape[1] - 1)
                yy = np.clip(ys + dy, 0, mask.shape[0] - 1)
                mask[yy, xx] = val


def fill_poly(mask, pts):
    pts = np.asarray(pts, float)
    h, w = mask.shape
    x0, y0 = pts[:, 0], pts[:, 1]
    x1, y1 = np.roll(x0, -1), np.roll(y0, -1)
    for y in range(max(0, int(pts[:, 1].min())), min(h, int(pts[:, 1].max()) + 1)):
        yc = y + 0.5
        m = ((y0 <= yc) & (y1 > yc)) | ((y1 <= yc) & (y0 > yc))
        if not m.any():
            continue
        xs = np.sort(x0[m] + (yc - y0[m]) * (x1[m] - x0[m]) / (y1[m] - y0[m]))
        for a, b in zip(xs[0::2], xs[1::2]):
            mask[y, max(0, int(round(a))):min(w, int(round(b)))] = True


def arc(cx, cy, r, a0, a1, n=60, ymax=None):
    out = []
    for t in np.linspace(a0, a1, n):
        x, y = cx + r * np.cos(np.radians(t)), cy + r * np.sin(np.radians(t))
        if ymax is not None:
            y = min(y, ymax)
        out.append((x, y))
    return out


def expand(poly):
    out = []
    for p in poly:
        if isinstance(p, dict):
            out += arc(p["c"][0], p["c"][1], p["r"], p["a0"], p["a1"], p.get("n", 60), p.get("ymax"))
        else:
            out.append(tuple(p))
    return out


def erode(m, r):
    for _ in range(r):
        n = m.copy()
        n[1:] &= m[:-1]; n[:-1] &= m[1:]; n[:, 1:] &= m[:, :-1]; n[:, :-1] &= m[:, 1:]
        m = n
    return m


def dilate(m, r):
    for _ in range(r):
        n = m.copy()
        n[1:] |= m[:-1]; n[:-1] |= m[1:]; n[:, 1:] |= m[:, :-1]; n[:, :-1] |= m[:, 1:]
        m = n
    return m


def run(cfg):
    a = T.load(cfg["image"])
    x0, y0, x1, y1 = cfg["roi"]
    c = a[y0:y1, x0:x1]
    e = edge_strength(c, cfg.get("blur", 1))
    passable = e < cfg["thr"]
    for rgn in cfg.get("thr_regions", []):
        rx0, ry0, rx1, ry1, t = rgn
        passable[ry0 - y0:ry1 - y0, rx0 - x0:rx1 - x0] = e[ry0 - y0:ry1 - y0, rx0 - x0:rx1 - x0] < t
    for p in cfg.get("barriers", []):
        draw_poly(passable, [(x - x0, y - y0) for x, y in p], False, 1)
    for p in cfg.get("openings", []):
        draw_poly(passable, [(x - x0, y - y0) for x, y in p], True, cfg.get("open_w", 2))
    h, w = passable.shape
    seeds = [(x, 0) for x in range(w)] + [(x, h - 1) for x in range(w)] + [(0, y) for y in range(h)] + [(w - 1, y) for y in range(h)]
    seeds += [(x - x0, y - y0) for x, y in cfg.get("seeds", [])]
    bg = flood(passable, seeds)
    car = ~bg
    for poly in cfg.get("fill", []):
        fill_poly(car, [(x - x0, y - y0) for x, y in expand(poly)])
    for poly in cfg.get("cut", []):
        tmp = np.zeros_like(car)
        fill_poly(tmp, [(x - x0, y - y0) for x, y in expand(poly)])
        car &= ~tmp
    if "keep_seed" in cfg:
        sx, sy = cfg["keep_seed"]
        car = flood(car, [(sx - x0, sy - y0)])
    car = erode(car, cfg.get("erode", 1))
    full = np.zeros(a.shape[:2], bool)
    full[y0:y1, x0:x1] = car
    return a, full


def boundary(m):
    b = np.zeros_like(m)
    b[1:-1, 1:-1] = m[1:-1, 1:-1] & ~(m[:-2, 1:-1] & m[2:, 1:-1] & m[1:-1, :-2] & m[1:-1, 2:])
    return b


def overlay(a, m, out, crop=None, scale=1.0, step=100):
    v = a.copy() ** 0.6
    v[~m] = v[~m] * 0.6 + np.array([0.0, 0.0, 0.4])
    b = boundary(m)
    v[b] = (1, 0, 0)
    x0, y0, x1, y1 = crop or (0, 0, a.shape[1], a.shape[0])
    T.grid_crop(v, x0, y0, x1, y1, out, scale, step)


if __name__ == "__main__":
    cfg = json.load(open(sys.argv[1]))
    a, m = run(cfg)
    T.save(cfg["mask_out"], m.astype(np.float32))
    for i, (crop, scale) in enumerate(cfg.get("views", [])):
        overlay(a, m, cfg["view_prefix"] + "%d.png" % i, crop, scale, cfg.get("step", 100))
    print("area", int(m.sum()))
