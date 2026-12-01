import bpy, bmesh, math
import numpy as np
from mathutils import Vector
import common, features
from common import *
from features import *

FA = (1.2285, 0.350)
RA = (-1.2285, 0.367)
FAR = 0.378
RAR = 0.397

O = {}
SRC = {}


def outlines():
    O.clear()
    O["arch_f"] = circle(FA, FAR, 56)
    O["arch_r"] = circle(RA, RAR, 56)
    O["dlo"] = path([(0.25, 0.928, 1), (0.13, 0.99), (-0.02, 1.06), (-0.14, 1.095), (-0.3, 1.112), (-0.5, 1.115),
                     (-0.7, 1.10), (-0.9, 1.055), (-1.03, 0.995), (-1.09, 0.97), (-1.10, 0.958), (-1.08, 0.951),
                     (-0.8, 0.947), (-0.5, 0.94), (-0.2, 0.933), (0.05, 0.929)])
    O["door"] = path([(0.71, 0.245, 1), (0.705, 0.60), (0.66, 0.86), (0.50, 0.905), (0.34, 0.925), (0.17, 1.01), (0.0, 1.085),
                      (-0.14, 1.125), (-0.3, 1.143), (-0.48, 1.147, 1), (-0.52, 1.06),
                      (-0.555, 0.95), (-0.60, 0.80), (-0.635, 0.45), (-0.655, 0.245, 1)], corner_r=0.03)
    O["windscreen"] = rounded([(-0.05, 0.80), (0.25, 0.785, 0.3), (0.5, 0.69, 0.3), (0.695, 0.47, 0.05), (0.64, 0.27, 0.5),
                               (0.59, 0.08, 0.5), (0.552, -0.04, 0.05), (0.3, -0.095, 0.5), (-0.05, -0.10)], 0.04, 6)
    O["rear_window"] = rounded([(-0.05, -0.84), (0.30, -0.845, 0.4), (0.45, -0.89, 0.06), (0.47, -1.2, 0.8), (0.45, -1.47, 0.06),
                                (0.3, -1.525, 0.4), (-0.05, -1.535)], 0.05, 6)
    O["hood"] = rounded([(-0.05, 2.115), (0.28, 2.10, 0.4), (0.46, 2.03, 0.10), (0.525, 1.75, 0.6), (0.595, 1.2, 0.8),
                         (0.72, 0.56, 0.05), (0.5, 0.775, 0.3), (0.25, 0.86, 0.3), (-0.05, 0.875)], 0.05, 6)
    O["cowl"] = [(-0.05, 1.0), (0.5, 1.0), (0.74, 0.57), (0.70, 0.455), (-0.05, 0.4)]
    O["seam_cowl"] = [(0.752, 0.60), (0.688, 0.435)]
    O["roof"] = rounded([(-0.05, -0.135), (0.3, -0.13, 0.4), (0.47, -0.09, 0.05), (0.46, -0.45, 0.8), (0.415, -0.80, 0.04), (-0.05, -0.795)], 0.04, 6)
    O["engine_lid"] = rounded([(-0.05, -1.57), (0.3, -1.565, 0.4), (0.50, -1.52, 0.05), (0.56, -1.8, 0.8), (0.54, -2.09, 0.05), (-0.05, -2.12)], 0.05, 6)
    O["headlight"] = superellipse((0.705, 1.71), 0.125, 0.18, 2.1, 48, math.radians(-4))
    O["nostril"] = rounded([(0.07, 1.84), (0.40, 1.88), (0.45, 1.50), (0.07, 1.42)], 0.04, 5)
    O["louvre"] = rounded([(0.66, 1.44), (0.78, 1.47), (0.87, 1.38), (0.885, 1.15), (0.86, 0.97), (0.68, 0.95), (0.62, 1.2)], 0.04, 5)
    O["intake_r"] = rounded([(-0.93, 0.80), (-0.895, 0.83), (-0.84, 0.80), (-0.71, 0.58), (-0.735, 0.545), (-0.79, 0.57)], 0.018, 4)
    O["handle"] = rounded([(-0.28, 0.725), (-0.46, 0.725), (-0.46, 0.698), (-0.28, 0.698)], 0.012, 4)
    O["seam_fb"] = crspline([(1.53, 0.59), (1.555, 0.60), (1.58, 0.612)], False, 4)
    O["seam_rb"] = crspline([(-1.59, 0.56), (-1.80, 0.63), (-1.97, 0.72)], False, 6)
    O["skirt"] = [(0.72, 0.235), (-0.90, 0.235)]
    O["outlet_f"] = rounded([(0.97, 0.64), (0.89, 0.67), (0.82, 0.62), (0.735, 0.185), (0.93, 0.185)], 0.02, 4)
    O["rear_low"] = [(-1.60, 0.35), (-2.4, 0.35)]
    O["mouth"] = rounded([(-0.05, 0.39), (0.62, 0.39, 0.05), (0.70, 0.16, 0.05), (-0.05, 0.16)], 0.05, 5)
    O["mouth_side"] = rounded([(0.70, 0.39), (0.84, 0.41), (0.86, 0.20), (0.74, 0.18)], 0.03, 5)
    O["tail"] = rounded([(-0.05, 0.762), (0.80, 0.762), (0.85, 0.744), (0.80, 0.726), (-0.05, 0.726)], 0.008, 4)
    O["brake"] = rounded([(0.30, 0.720), (0.80, 0.720), (0.80, 0.698), (0.30, 0.698)], 0.006, 3)
    O["reverse"] = rounded([(-0.05, 0.720), (0.14, 0.720), (0.14, 0.700), (-0.05, 0.700)], 0.006, 3)
    O["grille"] = rounded([(-0.05, -1.60), (0.36, -1.60), (0.40, -1.80), (-0.05, -1.82)], 0.03, 4)
    O["brake3"] = rounded([(-0.05, -0.812), (0.15, -0.812), (0.15, -0.830), (-0.05, -0.830)], 0.004, 3)
    O["plate"] = rounded([(-0.05, 0.615), (0.33, 0.615), (0.36, 0.40), (-0.05, 0.40)], 0.035, 4)
    return O


HOLES = [("arch_f", "X", 0.5, 1.2), ("arch_r", "X", 0.5, 1.2), ("nostril", "Z", 0.5, 0.95), ("louvre", "Z", 0.6, 0.95),
         ("intake_r", "X", 0.6, 1.2), ("outlet_f", "X", 0.75, 1.2), ("mouth", "Y", 1.9, 2.4), ("mouth_side", "Y", 1.8, 2.4)]

SLITS = [("door", "X", 0.4, 1.2, 0.005, True), ("dlo", "X", 0.4, 1.2, 0.012, True), ("windscreen", "Z", 0.75, 1.5, 0.012, True),
         ("rear_window", "Z", 0.85, 1.5, 0.012, True), ("hood", "Z", 0.45, 1.1, 0.005, True), ("roof", "Z", 1.05, 1.5, 0.006, True),
         ("engine_lid", "Z", 0.6, 1.2, 0.005, True), ("headlight", "Z", 0.45, 0.95, 0.006, True),
         ("seam_fb", "X", 0.6, 1.2, 0.004, False), ("seam_rb", "X", 0.6, 1.2, 0.004, False), ("skirt", "X", 0.75, 1.2, 0.004, False),
         ("rear_low", "X", -0.1, 1.2, 0.004, False), ("grille", "Z", 0.7, 1.2, 0.004, True), ("brake3", "Z", 1.15, 1.4, 0.003, True),
         ("handle", "X", 0.7, 1.2, 0.003, True), ("seam_cowl", "Z", 0.75, 1.05, 0.004, False), ("tail", "Y", -2.5, -1.85, 0.004, True), ("brake", "Y", -2.5, -1.85, 0.003, True),
         ("reverse", "Y", -2.5, -1.85, 0.003, True), ("plate", "Y", -2.5, -2.0, 0.004, True)]

REGIONS = [("glass", "dlo", "X", 0.4, 1.2), ("glass", "windscreen", "Z", 0.75, 1.5), ("glass", "rear_window", "Z", 0.85, 1.5),
           ("lens", "headlight", "Z", 0.45, 0.95), ("trim_black", "cowl", "Z", 0.75, 1.0), ("carbon", "roof", "Z", 1.05, 1.5),
           ("brake", "brake3", "Z", 1.15, 1.4), ("trim_black", "grille", "Z", 0.7, 1.2),
           ("tail", "tail", "Y", -2.5, -1.85), ("brake", "brake", "Y", -2.5, -1.85), ("reverse", "reverse", "Y", -2.5, -1.85),
           ("trim_black", "plate", "Y", -2.5, -2.0)]

TARGET = {"paint": ("body", "paint"), "carbon": ("body", "carbon"), "trim_black": ("body", "trim_black"),
          "glass": ("glass", "glass"), "lens": ("glass", "glass"), "tail": ("light_tail", "lights"),
          "brake": ("light_brake", "lights"), "reverse": ("light_reverse", "lights")}
LIGHT_COL = {"light_tail": (0.9, 0.02, 0.01, 1), "light_brake": (1.0, 0.0, 0.0, 1), "light_reverse": (1, 1, 1, 1), "light_head": (1, 1, 1, 1)}


def classify(c):
    for name, key, axis, lo, hi in REGIONS:
        p, e = proj(axis, c)
        if lo <= e <= hi and inside(p, O[key]):
            if key == "cowl" and inside(p, O["hood"]):
                continue
            return name
    if c[0] > 0.75 and c[2] < 0.235 and -0.90 < c[1] < 0.70:
        return "trim_black"
    if c[1] < -1.6 and c[2] < 0.35:
        return "trim_black"
    if c[1] > 1.6 and c[2] < 0.175:
        return "trim_black"
    if c[2] < 0.14:
        return "trim_black"
    return "paint"


def split_objects(w, tags, names):
    bm = bmesh.new()
    bm.from_mesh(w.data)
    bm.faces.ensure_lookup_table()
    groups = {}
    for f in bm.faces:
        obname, matname = TARGET[tags[f.index]] if f.index < len(tags) else ("body", names[f.material_index])
        groups.setdefault(obname, []).append((f, matname))
    out = {}
    for obname, items in groups.items():
        nb = bmesh.new()
        mats = []
        vm = {}
        for f, matname in items:
            if matname not in mats:
                mats.append(matname)
            vs = []
            for v in f.verts:
                if v not in vm:
                    vm[v] = nb.verts.new(v.co)
                vs.append(vm[v])
            try:
                nf = nb.faces.new(vs)
            except ValueError:
                continue
            nf.material_index = mats.index(matname)
            nf.smooth = True
        ob = object_from_bmesh(obname, nb, "car")
        nb.free()
        for m in mats:
            ob.data.materials.append(mat(m))
        out[obname] = ob
    bm.free()
    return out


def build(level=2):
    outlines()
    cage = bpy.data.objects["cage_body"]
    cage.hide_viewport = False
    src_me = smooth_source(cage, 3)
    src = NormalSource(src_me)
    SRC["src"] = src
    SRC["me"] = src_me
    w = solid_half(cage, "body_work", level)
    for key, axis, lo, hi in HOLES:
        cut_hole(w, O[key], axis, lo, hi)
    for key, axis, lo, hi, width, closed in SLITS:
        cut_slit(w, O[key], axis, lo, hi, width, closed)
    strip(w)
    endcap = [i for i, m in enumerate(w.data.materials) if m.name == "endcap"]
    tags = []
    for p in w.data.polygons:
        tags.append(classify(p.center))
    obs = split_objects(w, tags, [])
    remove_object("body_work")
    body = obs["body"]
    names = [m.name for m in body.data.materials]
    if "trim_black" not in names:
        body.data.materials.append(mat("trim_black"))
        names.append("trim_black")
    if "carbon" not in names:
        body.data.materials.append(mat("carbon"))
        names.append("carbon")
    tb = names.index("trim_black")
    ymax = max(p[1] for p in O["nostril"])
    hole_walls(body, O["nostril"], "Z", 0.5, 0.95, lambda p: 0.012 + 0.12 * (ymax - p[1]) / 0.46, tb)
    hole_walls(body, O["louvre"], "Z", 0.6, 0.95, lambda p: 0.03, tb)
    hole_walls(body, O["intake_r"], "X", 0.6, 1.2, lambda p: 0.08, tb)
    hole_walls(body, O["mouth"], "Y", 1.9, 2.4, lambda p: 0.14, tb)
    hole_walls(body, O["mouth_side"], "Y", 1.8, 2.4, lambda p: 0.10, tb)
    slats(body, src, names.index("carbon"), "louvre", [0.995 + 0.05 * k for k in range(10)], (0.60, 0.90), 0.019, 0.016, lift=0.0)
    slats(body, src, tb, "grille", [-1.63 - 0.032 * k for k in range(6)], (0.0, 0.42), 0.012, -0.004, lift=0.010)
    flange(body, 0.010, src)
    for ob in obs.values():
        fix_winding(ob, src)
        apply_normals(ob, src, 0.0075)
        mm = ob.modifiers.new("mirror", "MIRROR")
        mm.use_clip = True
        mm.merge_threshold = 0.0002
        if ob.name == "glass":
            sd = ob.modifiers.new("solid", "SOLIDIFY")
            sd.thickness = 0.004
            sd.offset = -1.0
        if ob.name in LIGHT_COL:
            ca = ob.data.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
            for d in ca.data:
                d.color = LIGHT_COL[ob.name]
    under(cage)
    cage.hide_render = True
    failed = list(features.FAILED)
    features.FAILED.clear()
    res = {"failed": failed}
    for n in list(obs.keys()) + ["body_under"]:
        res[n] = tri_count(bpy.data.objects[n])
    return res


def slats(body, src, mi, key, ys, xr, half, drop, lift=0.002):
    bm = bmesh.new()
    bm.from_mesh(body.data)
    for y in ys:
        xs = [x for x in np.linspace(xr[0], xr[1], 41) if inside((x, y), O[key])]
        if len(xs) < 2:
            continue
        x0, x1 = (xs[0] + 0.004 if xs[0] > 0.01 else 0.0), xs[-1] - 0.004
        n = 4
        front = []
        back = []
        for k in range(n + 1):
            x = x0 + (x1 - x0) * k / n
            a = src.ray((x, y + half, 3), (0, 0, -1))
            b = src.ray((x, y - half, 3), (0, 0, -1))
            if a is None or b is None:
                continue
            front.append(bm.verts.new((x, y + half, a.z - drop)))
            back.append(bm.verts.new((x, y - half, b.z + lift)))
        for k in range(len(front) - 1):
            f = bm.faces.new((front[k], front[k + 1], back[k + 1], back[k]))
            f.material_index = mi
            f.normal_update()
            if f.normal.z < 0:
                f.normal_flip()
    bm.to_mesh(body.data)
    bm.free()


def under(cage):
    u = solid_half(cage, "body_under", 1)
    bm = bmesh.new()
    bm.from_mesh(u.data)
    bm.normal_update()
    for v in bm.verts:
        if abs(v.co.x) > 1e-5:
            n = v.normal.copy()
            v.co -= n * 0.014
            if v.co.x < 0:
                v.co.x = 0
    bm.to_mesh(u.data)
    bm.free()
    cut_hole(u, offset(O["arch_f"], -0.01), "X", 0.5, 1.2)
    cut_hole(u, offset(O["arch_r"], -0.01), "X", 0.5, 1.2)
    for key, axis, lo, hi in (("dlo", "X", 0.4, 1.2), ("windscreen", "Z", 0.75, 1.5), ("rear_window", "Z", 0.85, 1.5),
                              ("nostril", "Z", 0.5, 0.95), ("louvre", "Z", 0.6, 0.95), ("headlight", "Z", 0.45, 0.95),
                              ("mouth", "Y", 1.9, 2.4), ("mouth_side", "Y", 1.8, 2.4), ("intake_r", "X", 0.6, 1.2)):
        pts = O[key]
        d = 0.004 if area(pts) < 0 else -0.004
        cut_hole(u, offset(pts, d), axis, lo, hi)
    strip(u)
    liners(u)
    u.data.materials.clear()
    u.data.materials.append(mat("trim_black"))
    for c in list(u.users_collection):
        c.objects.unlink(u)
    get_collection("car").objects.link(u)
    mm = u.modifiers.new("mirror", "MIRROR")
    mm.use_clip = True
    shade_smooth(u)
    return u


def liners(u):
    bm = bmesh.new()
    bm.from_mesh(u.data)
    for (cy, cz), r, x0, x1 in ((FA, FAR + 0.012, 0.52, 0.87), (RA, RAR + 0.012, 0.50, 0.87)):
        n = 28
        a0, a1 = math.radians(-25), math.radians(205)
        ring0 = []
        ring1 = []
        for k in range(n + 1):
            a = a0 + (a1 - a0) * k / n
            y = cy + r * math.cos(a)
            z = cz + r * math.sin(a)
            ring0.append(bm.verts.new((x0, y, z)))
            ring1.append(bm.verts.new((x1, y, z)))
        c = bm.verts.new((x0, cy, cz))
        for k in range(n):
            bm.faces.new((ring0[k], ring0[k + 1], ring1[k + 1], ring1[k]))
            bm.faces.new((c, ring0[k + 1], ring0[k]))
    bm.to_mesh(u.data)
    bm.free()


def fix_winding(ob, src):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.normal_update()
    bad = []
    for f in bm.faces:
        c = f.calc_center_median()
        loc, n = src.at(c)
        if loc is not None and (loc - c).length < 0.003 and f.normal.dot(n) < 0:
            bad.append(f)
    if bad:
        bmesh.ops.reverse_faces(bm, faces=bad)
    bm.to_mesh(ob.data)
    bm.free()
    return len(bad)
