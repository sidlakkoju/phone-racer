import sys, json
import numpy as np
import imgtool as T, cam as C
from maskflood import fill_poly, boundary

ROOT = C.ROOT


def raster_ids(cam, quads, shape, scale):
    ids = np.full(shape, -1, np.int32)
    uv, d = cam.project(quads.reshape(-1, 3))
    uv = uv.reshape(-1, 4, 2) * scale
    h, w = shape
    tmp = np.zeros(shape, bool)
    for k, q in enumerate(uv):
        x0, x1 = int(q[:, 0].min()), int(q[:, 0].max()) + 2
        y0, y1 = int(q[:, 1].min()), int(q[:, 1].max()) + 2
        if x1 < 0 or y1 < 0 or x0 >= w or y0 >= h:
            continue
        x0 = max(x0 - 1, 0); y0 = max(y0 - 1, 0); x1 = min(x1, w); y1 = min(y1, h)
        sub = tmp[y0:y1, x0:x1]
        sub[:] = False
        fill_poly(sub, q - np.array([x0, y0]))
        ids[y0:y1, x0:x1][sub] = k
    return ids


def raster_quads(cam, quads, shape, scale):
    m = np.zeros(shape, bool)
    Pf = quads.reshape(-1, 3)
    uv, d = cam.project(Pf)
    uv = uv.reshape(-1, 4, 2) * scale
    h, w = shape
    for q in uv:
        x0, x1 = q[:, 0].min(), q[:, 0].max()
        y0, y1 = q[:, 1].min(), q[:, 1].max()
        if x1 < 0 or y1 < 0 or x0 >= w or y0 >= h:
            continue
        fill_poly(m, q)
    return m


def grid_quads(G, sides=(1, -1)):
    out = []
    for s in sides:
        P = G.copy(); P[..., 0] *= s
        q = np.stack([P[:-1, :-1], P[1:, :-1], P[1:, 1:], P[:-1, 1:]], axis=2).reshape(-1, 4, 3)
        out.append(q)
    return np.concatenate(out)


def close_mask(m, r=1):
    a = m.copy()
    for _ in range(r):
        b = a.copy()
        b[1:] |= a[:-1]; b[:-1] |= a[1:]; b[:, 1:] |= a[:, :-1]; b[:, :-1] |= a[:, 1:]
        a = b
    for _ in range(r):
        b = a.copy()
        b[1:] &= a[:-1]; b[:-1] &= a[1:]; b[:, 1:] &= a[:, :-1]; b[:, :-1] &= a[:, 1:]
        a = b
    return a


def nn_dist(A, B, chunk=2000):
    if len(A) == 0 or len(B) == 0:
        return np.zeros(len(A))
    out = np.empty(len(A))
    B = B.astype(np.float32)
    for i in range(0, len(A), chunk):
        a = A[i:i + chunk].astype(np.float32)
        d = (a[:, None, 0] - B[None, :, 0]) ** 2 + (a[:, None, 1] - B[None, :, 1]) ** 2
        out[i:i + chunk] = np.sqrt(d.min(axis=1))
    return out


def compare(ref, mod, valid=None):
    if valid is None:
        valid = np.ones_like(ref)
    a = ref & valid; b = mod & valid
    iou = (a & b).sum() / max(1, (a | b).sum())
    vin = valid.copy()
    for _ in range(3):
        n = vin.copy()
        n[1:] &= vin[:-1]; n[:-1] &= vin[1:]; n[:, 1:] &= vin[:, :-1]; n[:, :-1] &= vin[:, 1:]
        vin = n
    ba = boundary(a) & vin; bb = boundary(b) & vin
    pa = np.argwhere(ba)[:, ::-1]; pb = np.argwhere(bb)[:, ::-1]
    d_mod = nn_dist(pb, np.argwhere(boundary(a))[:, ::-1])
    d_ref = nn_dist(pa, np.argwhere(boundary(b))[:, ::-1])
    d = np.concatenate([d_mod, d_ref]) if len(d_mod) + len(d_ref) else np.zeros(1)
    stats = dict(iou=float(iou), mean=float(d.mean()), p95=float(np.percentile(d, 95)), max=float(d.max()))
    return stats, dict(pa=pa, pb=pb, d_ref=d_ref, d_mod=d_mod)
