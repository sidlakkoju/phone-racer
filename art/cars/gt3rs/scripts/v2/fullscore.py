import sys, json, os
import numpy as np
import imgtool as T, cam as C, score as SC, overlay as OV, shellscore as SS
from maskflood import boundary, fill_poly, expand

ROOT = C.ROOT
MM = {"side": 1.75, "front": 1.2, "rear": 1.25, "high": 1.9, "heck": 1.6}
CROP = {"side": (650, 800, 3350, 1680), "front": (700, 480, 2500, 1900), "rear": (750, 430, 2450, 1500), "high": (850, 200, 3300, 1800), "heck": (500, 450, 3400, 1900)}


def valid_full(view, shape):
    cfg = json.load(open(ROOT + "/blueprint/full_valid.json")).get(view, {})
    v = np.ones(shape, bool)
    if "include" in cfg:
        v[:] = False
        for poly in cfg["include"]:
            tmp = np.zeros(shape, bool)
            fill_poly(tmp, [(x * 0.5, y * 0.5) for x, y in expand(poly)])
            v |= tmp
    for poly in cfg.get("exclude", []):
        tmp = np.zeros(shape, bool)
        fill_poly(tmp, [(x * 0.5, y * 0.5) for x, y in expand(poly)])
        v &= ~tmp
    return v


def run(view, sil_path, outdir, render_path=None):
    ref = SS.load_mask(view)
    a = T.load(sil_path)
    from OpenImageIO import ImageBuf
    import OpenImageIO as oiio
    b = ImageBuf(sil_path)
    px = np.asarray(b.get_pixels(oiio.FLOAT))
    mod = px[..., 3] > 0.5 if px.shape[2] == 4 else px[..., 0] > 0.5
    valid = valid_full(view, ref.shape)
    st, det = SC.compare(ref, mod, valid)
    k = 2.0 * MM[view]
    st = dict(iou=st["iou"], mean_mm=st["mean"] * k, p95_mm=st["p95"] * k, max_mm=st["max"] * k)
    os.makedirs(outdir, exist_ok=True)
    ph = OV.photo(view)[::2, ::2]
    x0, y0, x1, y1 = [c // 2 for c in CROP[view]]
    T.save("%s/%s_ref.png" % (outdir, view), ph[y0:y1, x0:x1])
    if render_path:
        r = T.load(render_path)
        if r.shape[0] != ph.shape[0]:
            r = T.resize(r, ph.shape[1], ph.shape[0])
        T.save("%s/%s_model.png" % (outdir, view), r[y0:y1, x0:x1])
        T.save("%s/%s_blend.png" % (outdir, view), 0.5 * r[y0:y1, x0:x1] + 0.5 * ph[y0:y1, x0:x1])
        horiz = view not in ("side", "heck")
        T.save("%s/%s_sbs.png" % (outdir, view), np.concatenate([ph[y0:y1, x0:x1], r[y0:y1, x0:x1]], axis=1 if horiz else 0))
    v = ph ** 1.2 * 0.7
    only_ref = ref & ~mod & valid; only_mod = mod & ~ref & valid
    v[only_ref] = v[only_ref] * 0.35 + np.array([0, 0.1, 0.65])
    v[only_mod] = v[only_mod] * 0.35 + np.array([0.65, 0, 0])
    v[boundary(mod)] = (1, 0.25, 0.2)
    v[boundary(ref)] = (0.2, 0.7, 1)
    v[~valid] *= 0.45
    T.save("%s/%s_diff.png" % (outdir, view), v[y0:y1, x0:x1])
    return st


if __name__ == "__main__":
    S = sys.argv[1]; outdir = sys.argv[2]
    res = {}
    for view in ("side", "front", "rear", "high", "heck"):
        rp = "%s/r_%s.png" % (S, view)
        res[view] = run(view, "%s/sil_%s.png" % (S, view), outdir, rp if os.path.exists(rp) else None)
        print(view, " ".join("%s=%.3f" % kv for kv in res[view].items()))
    json.dump(res, open(outdir + "/metrics.json", "w"), indent=1)
