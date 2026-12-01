import sys, importlib
import numpy as np
import imgtool as T, cam as C

ROOT = C.ROOT
PHOTOS = {
    "side": ROOT + "/reference/porsche/Studio_direct_side_highres.jpeg",
    "front": ROOT + "/reference/porsche/Studio_direkte_front_V1_1507_LR_highres.jpeg",
    "rear": ROOT + "/reference/porsche/Studio_direct_back_highres.jpeg",
    "high": ROOT + "/reference/porsche/Studio_4_front_high_V3_1507_highres.jpeg",
    "low": ROOT + "/reference/porsche/Studio_3-4_front_low_highres.jpeg",
    "heck": ROOT + "/reference/porsche/Studio_3-4tel_Heck_V3_1707-2_highres.jpeg",
}
_cache = {}


def photo(name):
    if name not in _cache:
        _cache[name] = T.load(PHOTOS[name])
    return _cache[name]


def wire(view, G, out, crop, scale=1.0, step_u=1, step_v=1, sides=(-1,), gamma=1.3, extra=None, mu=4, mv=4):
    cam = C.load_cams()[view]
    polys = []
    for sgn in sides:
        P = G.copy(); P[..., 0] *= sgn
        for j in range(0, P.shape[1], step_v):
            uv, _ = cam.project(P[:, j]); polys.append((uv, 0 if j % mv == 0 else 3))
        for i in range(0, P.shape[0], step_u):
            uv, _ = cam.project(P[i]); polys.append((uv, 1 if i % mu == 0 else 4))
    img = photo(view) ** gamma
    x0, y0, x1, y1 = crop
    c = np.ascontiguousarray(img[y0:y1, x0:x1])
    w, h = int((x1 - x0) * scale), int((y1 - y0) * scale)
    if scale != 1.0:
        c = np.ascontiguousarray(T.resize(c, w, h))
    cols = [(1, 0, 0), (0, 0.9, 0), (1, 0, 1), (1, 0.6, 0.6), (0.6, 1, 0.6)]
    for uv, ci in polys:
        for a, b in zip(uv[:-1], uv[1:]):
            T.line(c, (a[0] - x0) * scale, (a[1] - y0) * scale, (b[0] - x0) * scale, (b[1] - y0) * scale, cols[ci])
    for uv, col in (extra or []):
        for a, b in zip(uv[:-1], uv[1:]):
            T.line(c, (a[0] - x0) * scale, (a[1] - y0) * scale, (b[0] - x0) * scale, (b[1] - y0) * scale, col)
    step = 100
    gx = (x0 // step + 1) * step
    while gx < x1:
        T.text(c, int((gx - x0) * scale) + 2, 2, str(gx), (0, 0.8, 1)); T.line(c, (gx - x0) * scale, 0, (gx - x0) * scale, 8, (0, 0.8, 1)); gx += step
    gy = (y0 // step + 1) * step
    while gy < y1:
        T.text(c, 2, int((gy - y0) * scale) + 2, str(gy), (0, 0.8, 1)); T.line(c, 0, (gy - y0) * scale, 8, (gy - y0) * scale, (0, 0.8, 1)); gy += step
    T.save(out, c)


if __name__ == "__main__":
    import design
    sh = design.make()
    mu = mv = 4
    us, vs, G = sh.eval_grid(mu, mv)
    S = sys.argv[1]
    which = sys.argv[2:] or ["side", "front", "rear"]
    if "side" in which:
        wire("side", G, S + "/ov_side_a.png", (680, 820, 2080, 1640), 1.35, mu, mv)
        wire("side", G, S + "/ov_side_b.png", (1950, 820, 3350, 1640), 1.35, mu, mv)
    if "front" in which:
        wire("front", G, S + "/ov_front.png", (700, 520, 2500, 1900), 1.05, mu, mv, sides=(1, -1))
    if "rear" in which:
        wire("rear", G, S + "/ov_rear.png", (750, 430, 2450, 1500), 1.1, mu, mv, sides=(1, -1))
