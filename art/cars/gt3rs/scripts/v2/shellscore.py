import sys, json
import numpy as np
import imgtool as T, cam as C, score as SC, overlay as OV
from maskflood import fill_poly, boundary, expand

ROOT = C.ROOT
SCALE = 0.5


def load_mask(view):
    m = T.load(ROOT + "/blueprint/%s_mask_raw.png" % view)[..., 0] > 0.5
    m = m[::2, ::2]
    a = m.copy()
    for _ in range(2):
        b = a.copy()
        b[1:] &= a[:-1]; b[:-1] &= a[1:]; b[:, 1:] &= a[:, :-1]; b[:, :-1] &= a[:, 1:]
        a = b
    for _ in range(2):
        b = a.copy()
        b[1:] |= a[:-1]; b[:-1] |= a[1:]; b[:, 1:] |= a[:, :-1]; b[:, :-1] |= a[:, 1:]
        a = b
    return a & m


def valid_mask(view, shape):
    v = np.ones(shape, bool)
    cfg = json.load(open(ROOT + "/blueprint/shell_valid.json")).get(view, {})
    for poly in cfg.get("exclude", []):
        tmp = np.zeros(shape, bool)
        fill_poly(tmp, [(x * SCALE, y * SCALE) for x, y in expand(poly)])
        v &= ~tmp
    if "include" in cfg:
        inc = np.zeros(shape, bool)
        for poly in cfg["include"]:
            fill_poly(inc, [(x * SCALE, y * SCALE) for x, y in expand(poly)])
        v &= inc
    return v


def run(view, sh, G, mu, mv, out=None, crop=None, mm_per_px=None, table=True, view_scale=0.7):
    cam = C.load_cams()[view]
    ref = load_mask(view)
    quads = SC.grid_quads(G)
    ids = SC.raster_ids(cam, quads, ref.shape, SCALE)
    mod = SC.close_mask(ids >= 0, 1)
    valid = valid_mask(view, ref.shape)
    stats, det = SC.compare(ref, mod, valid)
    k = 1.0 / SCALE * (mm_per_px or 1.0)
    for key in ("mean", "p95", "max"):
        stats[key + "_mm"] = stats[key] * k
    rows = []
    if table:
        nq = (G.shape[0] - 1) * (G.shape[1] - 1)
        pb = det["pb"]
        sign = np.where(ref[pb[:, 1], pb[:, 0]], -1.0, 1.0)
        err = det["d_mod"] * sign * k
        h, w = ref.shape
        qid = np.full(len(pb), -1)
        for dy in (0, -1, 1, 0, 0, -1, 1, -1, 1):
            pass
        for (dx, dy) in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)):
            xx = np.clip(pb[:, 0] + dx, 0, w - 1); yy = np.clip(pb[:, 1] + dy, 0, h - 1)
            cand = ids[yy, xx]
            qid = np.where((qid < 0) & (cand >= 0), cand, qid)
        ok = qid >= 0
        side = np.where(qid[ok] >= nq, -1, 1)
        q = qid[ok] % nq
        qi = q // (G.shape[1] - 1); qj = q % (G.shape[1] - 1)
        ki = np.round((qi + 0.5) / mu).astype(int); kj = np.round((qj + 0.5) / mv).astype(int)
        e = err[ok]
        px = pb[ok]
        agg = {}
        for a, b, sd, ee, p in zip(ki, kj, side, e, px):
            agg.setdefault((a, b, sd), []).append((ee, p[0], p[1]))
        for (a, b, sd), lst in agg.items():
            arr = np.array(lst)
            rows.append((sh.names[a], int(b), int(sd), len(lst), float(arr[:, 0].mean()), float(arr[:, 0].min()), float(arr[:, 0].max()), int(arr[:, 1].mean() / SCALE), int(arr[:, 2].mean() / SCALE)))
        rows.sort(key=lambda r: (sh.names.index(r[0]), r[1]))
    if out:
        img = OV.photo(view)[::2, ::2] ** 1.2
        v = img * 0.75
        only_ref = ref & ~mod & valid
        only_mod = mod & ~ref & valid
        v[only_ref] = v[only_ref] * 0.4 + np.array([0, 0, 0.6])
        v[only_mod] = v[only_mod] * 0.4 + np.array([0.6, 0, 0])
        v[boundary(mod)] = (1, 0.2, 0.2)
        v[boundary(ref)] = (0.2, 0.6, 1)
        v[~valid] *= 0.5
        x0, y0, x1, y1 = [int(c * SCALE) for c in (crop or (0, 0, img.shape[1] * 2, img.shape[0] * 2))]
        T.grid_crop(np.ascontiguousarray(v), x0, y0, x1, y1, out, 1.0 / SCALE * view_scale, 50)
    return stats, rows


def fmt(rows, min_n=3, min_abs=0.0):
    out = []
    for r in rows:
        if r[3] >= min_n and abs(r[4]) >= min_abs:
            out.append("%-7s s%d %s n=%3d mean=%+6.1f [%+.0f..%+.0f] @(%d,%d)" % (r[0], r[1], "far " if r[2] > 0 else "near", r[3], r[4], r[5], r[6], r[7], r[8]))
    return "\n".join(out)


VIEWS = {"high": ((850, 250, 2400, 1500), 1.9, 1.1), "side": ((680, 820, 3350, 1640), 1.75, 0.7), "front": ((700, 520, 1700, 1800), 1.2, 1.4), "rear": ((780, 620, 1680, 1340), 1.25, 1.6)}

if __name__ == "__main__":
    import design
    sh = design.make()
    mu = mv = 4
    us, vs, G = sh.eval_grid(mu, mv)
    S = sys.argv[1]
    thr = float(sys.argv[2]) if len(sys.argv) > 2 else 5.0
    for view in (sys.argv[3:] or ["side", "front", "rear"]):
        crop, mm, vsc = VIEWS[view]
        st, rows = run(view, sh, G, mu, mv, S + "/sc_%s.png" % view, crop, mm, view_scale=vsc)
        print(view, " ".join("%s=%.3f" % kv for kv in st.items() if kv[0] in ("iou", "mean_mm", "p95_mm", "max_mm")))
        print(fmt(rows, 3, thr))
