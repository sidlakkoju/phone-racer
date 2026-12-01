import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Matrix
import common, features, build
from common import *
from features import *


class Part:
    def __init__(self, name, mats):
        self.name = name
        self.mats = mats
        self.bm = bmesh.new()

    def mi(self, m):
        return self.mats.index(m)

    def faces_since(self, n0, m, smooth=False, hint=None):
        self.bm.faces.ensure_lookup_table()
        fs = self.bm.faces[n0:]
        bmesh.ops.recalc_face_normals(self.bm, faces=fs)
        if hint is not None:
            tot = Vector((0, 0, 0))
            for f in fs:
                f.normal_update()
                tot += f.normal * f.calc_area()
            if tot.dot(Vector(hint)) < 0:
                bmesh.ops.reverse_faces(self.bm, faces=fs)
        for f in fs:
            f.material_index = self.mi(m)
            f.smooth = smooth
        return fs

    def prism(self, pts, axis, lo, hi, m, smooth=False):
        n0 = len(self.bm.faces)
        prism_bm(self.bm, pts, axis, lo, hi)
        return self.faces_since(n0, m, smooth)

    def box(self, lo, hi, m):
        return self.prism([(lo[0], lo[1]), (hi[0], lo[1]), (hi[0], hi[1]), (lo[0], hi[1])], "Z", lo[2], hi[2], m)

    def loft(self, rings, m, closed=True, caps=True, smooth=True, hint=None):
        n0 = len(self.bm.faces)
        vr = [[self.bm.verts.new(p) for p in ring] for ring in rings]
        k = len(rings[0])
        for a, b in zip(vr[:-1], vr[1:]):
            for i in range(k if closed else k - 1):
                j = (i + 1) % k
                self.bm.faces.new((a[i], a[j], b[j], b[i]))
        if caps and closed:
            self.bm.faces.new(vr[0])
            self.bm.faces.new(vr[-1])
        return self.faces_since(n0, m, smooth, hint)

    def finish(self, mirror=True, collection="car", sharp=35):
        ob = object_from_bmesh(self.name, self.bm, collection)
        self.bm.free()
        for m in self.mats:
            ob.data.materials.append(mat(m))
        if mirror:
            mm = ob.modifiers.new("mirror", "MIRROR")
            mm.use_clip = True
        try:
            ob.data.set_sharp_from_angle(angle=math.radians(sharp))
        except Exception:
            pass
        return ob


def airfoil(n=10, t=0.12, camber=0.06):
    pts = []
    xs = [0.5 * (1 - math.cos(math.pi * k / n)) for k in range(n + 1)]
    up = []
    lo = []
    for x in xs:
        yt = 5 * t * (0.2969 * math.sqrt(x) - 0.126 * x - 0.3516 * x**2 + 0.2843 * x**3 - 0.1036 * x**4)
        yc = -camber * 4 * x * (1 - x)
        up.append((x, yc + yt))
        lo.append((x, yc - yt))
    return up + list(reversed(lo[1:-1]))


def wing_section(x, y_le, z_le, chord, angle, t=0.12, camber=0.06):
    ca, sa = math.cos(angle), math.sin(angle)
    return [(x, y_le - (c * ca - h * sa) * chord, z_le + (c * sa + h * ca) * chord) for c, h in airfoil(10, t, camber)]


def wing():
    span = 0.868
    P = Part("wing_main", ["carbon"])
    xs = [0.0, 0.2, 0.36, 0.6, 0.8, span]
    rings = [wing_section(x, -1.86, 1.232, 0.33, math.radians(7), 0.12, 0.07) for x in xs]
    P.loft(rings, "carbon", caps=False)
    plate = rounded([(-1.82, 1.130), (-1.82, 1.295), (-1.88, 1.322), (-2.3085, 1.322), (-2.3085, 1.19), (-2.20, 1.130)], 0.02, 4)
    P.prism(plate, "X", span, span + 0.008, "carbon")
    neck = path([(-1.56, 0.95, 1), (-1.60, 1.06), (-1.68, 1.20), (-1.78, 1.288), (-1.90, 1.318), (-2.03, 1.31, 1), (-2.035, 1.292, 1),
                 (-1.90, 1.286), (-1.85, 1.262), (-1.825, 1.20), (-1.785, 1.07), (-1.735, 0.88, 1)], corner_r=0.004)
    P.prism(neck, "X", 0.355, 0.369, "carbon")
    ob = P.finish()
    F = Part("wing_flap", ["carbon"])
    hy, hz = -2.168, 1.272
    rings = [wing_section(x, 0.0, 0.0, 0.105, math.radians(24), 0.13, 0.05) for x in [0.0, 0.3, 0.6, span - 0.004]]
    F.loft(rings, "carbon", caps=False)
    fo = F.finish()
    fo.location = (0, hy, hz)
    return ob, fo


def aero(src):
    P = Part("body_aero", ["carbon", "trim_black", "paint", "chrome"])
    spl = [(-0.02, 2.2635), (0.30, 2.255), (0.50, 2.215), (0.66, 2.13), (0.78, 2.02), (0.87, 1.90), (0.93, 1.78), (0.958, 1.66), (-0.02, 1.66)]
    P.prism(spl, "Z", 0.092, 0.106, "carbon")
    P.prism([(1.66, 0.106), (1.90, 0.106), (1.86, 0.20), (1.66, 0.215)], "X", 0.948, 0.956, "carbon")
    P.prism([(0.84, 0.118), (-0.84, 0.118), (-0.84, 0.134), (0.84, 0.134)], "X", 0.86, 0.958, "trim_black")
    P.prism([(0.84, 0.134), (0.66, 0.134), (0.66, 0.20), (0.80, 0.24)], "X", 0.948, 0.956, "carbon")
    P.prism([(-0.62, 0.134), (-0.84, 0.134), (-0.84, 0.25), (-0.74, 0.20)], "X", 0.948, 0.956, "carbon")
    for x in (0.16, 0.34, 0.52, 0.70):
        P.prism([(-1.80, 0.125), (-2.286, 0.20), (-2.286, 0.30), (-2.10, 0.26), (-1.80, 0.17)], "X", x - 0.004, x + 0.004, "trim_black")
    P.prism([(-1.75, 0.12), (-2.286, 0.20), (-2.286, 0.212), (-1.75, 0.132)], "X", -0.02, 0.86, "trim_black")
    for x in (0.058,):
        rings = []
        for y, r in ((-2.10, 0.044), (-2.297, 0.044), (-2.297, 0.038), (-2.12, 0.038)):
            rings.append([(x + r * math.cos(a), y, 0.345 + r * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 16, endpoint=False)])
        P.loft(rings, "chrome", caps=False)
        P.loft([[(x + 0.038 * math.cos(a), -2.12, 0.345 + 0.038 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 16, endpoint=False)]] * 1 +
               [[(x + 0.001 * math.cos(a), -2.12, 0.345 + 0.001 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 16, endpoint=False)]], "trim_black", caps=False, hint=(0, -1, 0))
    for x0 in (0.34,):
        rings = []
        ys = [-0.12, -0.18, -0.35, -0.6, -0.74, -0.79]
        hs = [0.0, 0.014, 0.02, 0.02, 0.012, 0.0]
        for y, h in zip(ys, hs):
            p = src.ray((x0, y, 3), (0, 0, -1))
            z = p.z - 0.002
            rings.append([(x0 - 0.011, y, z), (x0, y, z + h + 0.001), (x0 + 0.011, y, z)])
        P.loft(rings, "carbon", closed=False, caps=False, smooth=False, hint=(0, 0, 1))
    rings = []
    for y, h, wd in ((-1.585, 0.0, 0.004), (-1.63, 0.03, 0.008), (-1.70, 0.045, 0.008), (-1.76, 0.03, 0.006), (-1.775, 0.0, 0.003)):
        p = src.ray((0.0, y, 3), (0, 0, -1))
        z = p.z - 0.004
        rings.append([(0.0, y, z + h + 0.004), (wd, y, z + h * 0.5), (wd * 1.4, y, z)])
    P.loft(rings, "trim_black", closed=False, caps=False, smooth=True, hint=(1, 0, 0.2))
    duck = []
    xs = [0.0, 0.15, 0.3, 0.42, 0.54, 0.64, 0.70, 0.74]
    for x in xs:
        t = x / 0.74
        h = 0.045 * (1 - t**3) + 0.006
        ylip = -2.20 + 0.07 * t**2.5
        row = []
        ok = True
        for dy, hh in ((0.24, 0.0), (0.12, 0.25), (0.04, 0.75), (0.0, 1.0)):
            p = src.ray((x, ylip + dy, 3), (0, 0, -1))
            if p is None:
                ok = False
                break
            row.append((x, ylip + dy, p.z + h * hh - (0.004 if hh == 0 else 0)))
        if not ok:
            continue
        p = src.ray((x, ylip, 3), (0, 0, -1))
        row.append((x, ylip - 0.006, p.z + h - 0.012))
        q = src.ray((x, ylip - 0.012, 3), (0, 0, -1))
        row.append((x, ylip - 0.004, (q.z if q else p.z) - 0.01))
        duck.append(row)
    P.loft(duck, "paint", closed=False, caps=False, smooth=True, hint=(0, -0.3, 1))
    for z, x1 in ((0.235, 0.66), (0.315, 0.63)):
        rings = []
        for x in np.linspace(0.0, x1, 9):
            h = src.ray((x, 3, z), (0, -1, 0))
            ys = (h.y if h is not None and h.y > 1.9 else 2.235) - 0.03
            rings.append([(x, ys, z - 0.006), (x, ys, z + 0.006), (x, ys - 0.06, z + 0.004), (x, ys - 0.06, z - 0.004)])
        P.loft(rings, "trim_black", caps=True, smooth=False)
    pts = [(0.06, 0.775), (0.30, 0.735), (0.50, 0.645)]
    rings = []
    for k in range(9):
        t = k / 8
        x = pts[0][0] + (pts[2][0] - pts[0][0]) * t
        y = pts[0][1] + (pts[2][1] - pts[0][1]) * t - 0.03 * math.sin(math.pi * t) * -1 * 0.0 - 0.045 * (t * t - t) * 0
        hit = src.ray((x, y, 3), (0, 0, -1))
        hit2 = src.ray((x, y - 0.02, 3), (0, 0, -1))
        rings.append([(x, y, hit.z + 0.003), (x, y, hit.z + 0.015), (x, y - 0.010, hit2.z + 0.015), (x, y - 0.010, hit2.z + 0.003)])
    P.loft(rings, "trim_black", caps=True, smooth=False)
    arm = []
    for (x, y) in ((0.36, 0.81), (0.33, 0.765), (0.29, 0.725)):
        hit = src.ray((x, y, 3), (0, 0, -1))
        arm.append([(x - 0.007, y, hit.z + 0.015), (x + 0.007, y, hit.z + 0.015), (x + 0.007, y, hit.z + 0.024), (x - 0.007, y, hit.z + 0.024)])
    P.loft(arm, "trim_black", caps=True, smooth=False)
    P.bm.faces.ensure_lookup_table()
    mirror(P)
    lightbuckets(P, src)
    return P.finish(sharp=40)


def ellipsoid_ring(c, rx, ry, rz, n, u):
    return [(c[0] + rx * math.cos(u) * 1.0, c[1] + ry * math.sin(u) * math.cos(a), c[2] + rz * math.sin(u) * math.sin(a)) for a in np.linspace(0, 2 * math.pi, n, endpoint=False)]


def mirror(P):
    c = (0.928, 0.39, 0.98)
    rx, ry, rz = 0.0855, 0.058, 0.056
    rings = []
    nseg = 16
    for k in range(1, 12):
        v = math.pi * k / 12
        ring = []
        for a in np.linspace(0, 2 * math.pi, nseg, endpoint=False):
            x = c[0] + rx * math.sin(v) * math.cos(a)
            y = c[1] + ry * math.cos(v)
            z = c[2] + rz * math.sin(v) * math.sin(a)
            if y < c[1] - 0.030:
                y = c[1] - 0.030
            ring.append((x, y, z))
        rings.append(ring)
    n0 = len(P.bm.faces)
    fs = P.loft(rings, "carbon", caps=True, smooth=True)
    for f in fs:
        cc = f.calc_center_median()
        if cc.y < c[1] - 0.0295:
            f.material_index = P.mi("chrome")
            f.smooth = False
        elif cc.z < c[2] - 0.012:
            f.material_index = P.mi("trim_black")
    stalk = [[(0.80, 0.44, 0.92), (0.80, 0.37, 0.92), (0.80, 0.37, 0.94), (0.80, 0.44, 0.94)],
             [(0.87, 0.43, 0.935), (0.87, 0.37, 0.935), (0.87, 0.37, 0.951), (0.87, 0.43, 0.951)],
             [(0.93, 0.42, 0.943), (0.93, 0.365, 0.943), (0.93, 0.365, 0.958), (0.93, 0.42, 0.958)]]
    P.loft(stalk, "trim_black", caps=True, smooth=False)


def lightbuckets(P, src):
    cx, cy = 0.705, 1.71
    outer = build.O["headlight"]
    inner = [(cx + (x - cx) * 0.55, cy + (y - cy) * 0.6) for x, y in outer]
    r0 = []
    r1 = []
    r2 = []
    for (x, y), (xi, yi) in zip(outer, inner):
        p = src.ray((x, y, 3), (0, 0, -1))
        q = src.ray((xi, yi, 3), (0, 0, -1))
        r0.append((x, y, p.z - 0.006))
        r1.append((x * 0.97 + cx * 0.03, y * 0.97 + cy * 0.03, p.z - 0.05))
        r2.append((xi, yi, q.z - 0.075))
    n0 = len(P.bm.faces)
    vr = [[P.bm.verts.new(p) for p in ring] for ring in (r0, r1, r2)]
    k = len(r0)
    for a, b in zip(vr[:-1], vr[1:]):
        for i in range(k):
            j = (i + 1) % k
            P.bm.faces.new((a[i], b[i], b[j], a[j]))
    P.bm.faces.new(list(reversed(vr[-1])))
    P.bm.faces.ensure_lookup_table()
    fs = P.bm.faces[n0:]
    for f in fs:
        f.material_index = P.mi("trim_black")
        f.smooth = True
        f.normal_update()
    tot = sum((f.normal.z * f.calc_area() for f in fs))
    if tot < 0:
        bmesh.ops.reverse_faces(P.bm, faces=fs)


def headlights(src):
    P = Part("light_head", ["lights", "chrome"])
    cx, cy = 0.705, 1.71
    for dx, dy in ((-0.04, 0.062), (0.04, 0.062), (-0.044, -0.062), (0.044, -0.062)):
        x, y = cx + dx, cy + dy
        p = src.ray((x, y, 3), (0, 0, -1))
        z = p.z - 0.052
        pf = src.ray((x, y + 0.03, 3), (0, 0, -1))
        pb = src.ray((x, y - 0.03, 3), (0, 0, -1))
        sl = (pf.z - pb.z) / 0.06
        rings = []
        for s, zz in ((1.0, -0.02), (1.0, 0.0), (0.72, 0.006)):
            ring = []
            for ax, ay in ((-0.024, -0.03), (0.024, -0.03), (0.024, 0.03), (-0.024, 0.03)):
                ring.append((x + ax * s, y + ay * s, z + zz + ay * s * sl))
            rings.append(ring)
        fs = P.loft(rings, "chrome", caps=True, smooth=False)
        top = max(fs, key=lambda f: f.calc_center_median().z)
        top.material_index = P.mi("lights")
    ob = P.finish()
    ca = ob.data.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for d in ca.data:
        d.color = (1, 1, 1, 1)
    return ob


def build_all():
    src = build.SRC["src"]
    for n in ("wing_up_l", "wing_up_r"):
        remove_object(n)
    wing()
    aero(src)
    headlights(src)
    return {n: tri_count(bpy.data.objects[n]) for n in ("wing_main", "wing_flap", "body_aero", "light_head")}
