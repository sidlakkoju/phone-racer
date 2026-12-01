import bpy, sys, os
import numpy as np
sys.path.insert(0, "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/hd/scripts")
import hdlib as H
import imgtool as T, overlay as OV

argv = sys.argv[sys.argv.index("--") + 1:]
blend, outdir = argv[0], argv[1]
views = argv[2].split(",") if len(argv) > 2 else ["front", "side", "rear", "high", "heck", "below", "low"]
bpy.ops.wm.open_mainfile(filepath=blend)
os.makedirs(outdir, exist_ok=True)
H.studio()
cams = H.ref_cams()
CROP = {"side": (650, 800, 3350, 1680), "front": (700, 480, 2500, 1900), "rear": (750, 430, 2450, 1500), "high": (850, 200, 3300, 1800), "heck": (500, 450, 3400, 1900), "low": (300, 500, 3700, 2000)}
for k in views:
    if k in cams:
        ob, c = cams[k]
        p = "%s/%s.png" % (outdir, k)
        H.render(p, ob, c.w // 2, c.h // 2)
        r = T.load(p)
        ph = OV.photo(k)[::2, ::2]
        if r.shape != ph.shape:
            r = T.resize(r, ph.shape[1], ph.shape[0])
        x0, y0, x1, y1 = [v // 2 for v in CROP[k]]
        horiz = k in ("front", "rear")
        T.save("%s/%s_sbs.png" % (outdir, k), np.concatenate([ph[y0:y1, x0:x1], r[y0:y1, x0:x1]], axis=1 if horiz else 0))
        T.save("%s/%s_blend.png" % (outdir, k), 0.5 * ph[y0:y1, x0:x1] + 0.5 * r[y0:y1, x0:x1])
    elif k == "below":
        cam = H.cam_free("cam_below", (1.2, 2.6, -3.2), (0, 0, 0.3), 35)
        H.render("%s/below.png" % outdir, cam, 1800, 1200)
    elif k == "top":
        cam = H.cam_free("cam_top", (0, 0, 9), (0, 0, 0), 60)
        H.render("%s/top.png" % outdir, cam, 1800, 1200)
    elif k == "f34":
        cam = H.cam_free("cam_f34", (-3.2, 4.6, 1.5), (0, 0.2, 0.55), 50)
        H.render("%s/f34.png" % outdir, cam, 1800, 1100)
    elif k == "r34":
        cam = H.cam_free("cam_r34", (3.4, -4.6, 1.6), (0, -0.2, 0.55), 50)
        H.render("%s/r34.png" % outdir, cam, 1800, 1100)
