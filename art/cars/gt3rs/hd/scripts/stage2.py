import bpy, bmesh, sys, json, math, os, time
import numpy as np
sys.path.insert(0, "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/hd/scripts")
import hdlib as H
import OpenImageIO as oiio
from OpenImageIO import ImageBuf

bpy.ops.wm.open_mainfile(filepath=H.HD + "/work/stage1.blend")
TMP = H.HD + "/work/vis"
os.makedirs(TMP, exist_ok=True)
SKIP_RIG = ("wheel", "disc", "caliper", "brakemisc")
SEE_THROUGH = ("glass",)


parts = []
objs = []
for o in H.meshes():
    if o["rig"] in SKIP_RIG:
        continue
    me = o.data
    if o["rig"] in SEE_THROUGH or o["mat"] in ("mesh", "lens"):
        o.hide_render = True
        continue
    base = len(parts)
    nl = len(me.loops)
    npoly = len(me.polygons)
    lt = np.empty(npoly, dtype=np.int64)
    me.polygons.foreach_get("loop_total", lt)
    pid = base + np.repeat(np.arange(npoly), lt) + 1
    parts.extend([0] * npoly)
    uniq = lt
    inv = None
    for a in list(me.color_attributes):
        me.color_attributes.remove(a)
    ca = me.color_attributes.new("vis", "BYTE_COLOR", "CORNER")
    col = np.ones((nl, 4), dtype=np.float32)
    col[:, 0] = ((pid & 63) * 4 + 2) / 255.0
    col[:, 1] = (((pid >> 6) & 63) * 4 + 2) / 255.0
    col[:, 2] = (((pid >> 12) & 63) * 4 + 2) / 255.0
    ca.data.foreach_set("color_srgb", col.reshape(-1))
    me.color_attributes.active_color = ca
    me.color_attributes.render_color_index = 0
    o["comp_base"] = base
    objs.append((o, inv))
for o in H.meshes():
    if o["rig"] in SKIP_RIG:
        o.hide_render = True
print("PARTS", len(parts))
assert len(parts) < 262000
sc = bpy.context.scene
sc.render.engine = "BLENDER_WORKBENCH"
sh = sc.display.shading
sh.light = "FLAT"; sh.color_type = "VERTEX"; sh.show_backface_culling = False
sh.show_cavity = False; sh.show_shadows = False; sh.show_xray = False; sh.show_object_outline = False
sc.display.render_aa = "OFF"
sc.render.film_transparent = True
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGBA"
sc.render.image_settings.color_depth = "8"
sc.render.image_settings.compression = 0
sc.view_settings.view_transform = "Standard"
sc.view_settings.look = "None"
sc.render.dither_intensity = 0
seen = np.zeros(len(parts) + 1, dtype=np.int64)
bad = 0


def shoot(eye, at, lens, w=1600, h=1000):
    global bad
    cam = H.cam_free("cam_vis", eye, at, lens)
    p = TMP + "/v.png"
    sc.camera = cam
    sc.render.resolution_x = w; sc.render.resolution_y = h; sc.render.resolution_percentage = 100
    sc.render.filepath = p
    bpy.ops.render.render(write_still=True)
    a = np.asarray(ImageBuf(p).get_pixels(oiio.UINT8))
    m = a[..., 3] > 127
    c = a[m][:, :3].astype(np.int64)
    q = (c - 2 + 2) // 4
    r = c - (q * 4 + 2)
    bad += int((np.abs(r) > 1).any(axis=1).sum())
    pid = q[:, 0] | (q[:, 1] << 6) | (q[:, 2] << 12)
    pid = pid[pid <= len(parts)]
    np.add.at(seen, pid, 1)


t0 = time.time()
n = 0
for tgt, dist, lens in (((0, 0, 0.6), 7.5, 45), ((0, 1.5, 0.5), 4.0, 40), ((0, 0, 0.6), 4.0, 40), ((0, -1.5, 0.6), 4.0, 40)):
    for el in (-75, -50, -25, -8, 8, 25, 50, 80):
        for az in range(0, 360, 15 if abs(el) < 60 else 45):
            e = math.radians(el); a = math.radians(az + (7 if el > 0 else 0))
            eye = (tgt[0] + dist * math.cos(e) * math.sin(a), tgt[1] + dist * math.cos(e) * math.cos(a), tgt[2] + dist * math.sin(e))
            shoot(eye, tgt, lens); n += 1
for hx in (-0.37, 0.37):
    for hy, hz in ((-0.05, 1.05), (0.25, 1.1), (-0.6, 1.0)):
        for d in ((0, 1, -0.15), (0, 1, -0.7), (1, 0.3, -0.3), (-1, 0.3, -0.3), (0, -1, -0.2), (0.6, 0.6, -0.5), (-0.6, 0.6, -0.5), (0, 0.2, 1), (0, 0.3, -1)):
            eye = (hx, hy, hz)
            shoot(eye, (hx + d[0], hy + d[1], hz + d[2]), 14); n += 1
print("VIEWS", n, "time", time.time() - t0, "bad", bad)
np.save(TMP + "/seen.npy", seen)
rep = {}
removed = 0
RINGS = 2
for o, inv in objs:
    me = o.data
    base = o["comp_base"]
    npoly = len(me.polygons)
    fs = seen[base + 1: base + 1 + npoly] > 0
    lt = np.empty(npoly, dtype=np.int64)
    me.polygons.foreach_get("loop_total", lt)
    lv = np.empty(len(me.loops), dtype=np.int64)
    me.loops.foreach_get("vertex_index", lv)
    lf = np.repeat(np.arange(npoly), lt)
    keep = fs.copy()
    for _ in range(RINGS):
        vs = np.zeros(len(me.vertices), dtype=bool)
        vs[lv[keep[lf]]] = True
        k2 = np.zeros(npoly, dtype=bool)
        np.logical_or.at(k2, lf, vs[lv])
        keep |= k2
    kill = ~keep
    t_before = H.tris(o)
    if kill.any():
        bm = bmesh.new(); bm.from_mesh(me)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.faces[i] for i in np.where(kill)[0]], context="FACES")
        bm.to_mesh(me); bm.free()
    me.color_attributes.remove(me.color_attributes["vis"])
    t_after = H.tris(o) if len(me.polygons) else 0
    rep[o.name] = [t_before, t_after, int(fs.sum()), int(seen[base + 1: base + 1 + npoly].sum())]
    removed += t_before - t_after
    if len(me.polygons) == 0:
        bpy.data.objects.remove(o)
for o in H.meshes():
    o.hide_render = False
json.dump(rep, open(H.HD + "/work/stage2.json", "w"), indent=1)
print("REMOVED", removed, "left", sum(H.tris(o) for o in H.meshes()))
bpy.ops.wm.save_as_mainfile(filepath=H.HD + "/work/stage2.blend")
