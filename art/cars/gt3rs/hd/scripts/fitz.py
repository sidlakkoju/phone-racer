import bpy, sys, os
import numpy as np
sys.path.insert(0, "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/hd/scripts")
import hdlib as H
import imgtool as T, shellscore as SS
import OpenImageIO as oiio
from OpenImageIO import ImageBuf

argv = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.open_mainfile(filepath=argv[0])
out = argv[1]
os.makedirs(out, exist_ok=True)
cams = H.ref_cams()
for o in H.meshes():
    n = o.name
    if n.startswith("Object_4") or "wheels_20x9" in n or n.startswith("amdb11") or n.startswith("wheel_") or n.startswith("disc_") or n.startswith("caliper_"):
        o.hide_render = True
sc = bpy.context.scene
res = {}
for k in ("side", "front", "rear"):
    ob, c = cams[k]
    sc.display.shading.light = "FLAT"; sc.display.shading.color_type = "SINGLE"; sc.display.shading.single_color = (1, 1, 1)
    sc.display.render_aa = "OFF"
    sc.render.image_settings.color_mode = "RGBA"
    p = "%s/sil_%s.png" % (out, k)
    H.render(p, ob, c.w // 2, c.h // 2, engine="BLENDER_WORKBENCH", transparent=True)
    px = np.asarray(ImageBuf(p).get_pixels(oiio.FLOAT))
    mod = px[..., 3] > 0.5
    ref = SS.load_mask(k)
    def top(m):
        any_ = m.any(axis=0)
        t = np.argmax(m, axis=0).astype(float)
        t[~any_] = np.nan
        return t
    tm, tr = top(mod), top(ref)
    cols = np.where(~np.isnan(tm) & ~np.isnan(tr))[0]
    d = (tm - tr)[cols]
    res[k] = dict(top_med=float(np.median(d)), top_q=[float(np.percentile(d, q)) for q in (10, 25, 50, 75, 90)],
                  left=[int(np.where(mod.any(axis=0))[0][0]), int(np.where(ref.any(axis=0))[0][0])],
                  right=[int(np.where(mod.any(axis=0))[0][-1]), int(np.where(ref.any(axis=0))[0][-1])])
    if k == "side":
        prof = []
        for x in range(cols[0], cols[-1], 60):
            if x in cols:
                prof.append((int(x), float(tm[x] - tr[x])))
        res["side_profile"] = prof
import json
print("RES", json.dumps(res))
