import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Matrix, Euler
import common, features, build, parts
from common import *
from features import *
from parts import Part

DRV = -0.365
SW_POS = (DRV, 0.115, 0.815)
SW_TILT = math.radians(23)


def tube(P, pts, r, m, n=8, caps=True):
    rings = []
    pv = [Vector(p) for p in pts]
    for i, p in enumerate(pv):
        if i == 0:
            d = pv[1] - pv[0]
        elif i == len(pv) - 1:
            d = pv[-1] - pv[-2]
        else:
            d = (pv[i + 1] - pv[i - 1])
        d.normalize()
        up = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((0, 1, 0))
        a = d.cross(up).normalized()
        b = d.cross(a).normalized()
        rings.append([tuple(p + a * (r * math.cos(t)) + b * (r * math.sin(t))) for t in np.linspace(0, 2 * math.pi, n, endpoint=False)])
    return P.loft(rings, m, caps=caps, smooth=True)


def arc_pts(points, n=6):
    out = []
    for i in range(len(points) - 1):
        a = Vector(points[i]); b = Vector(points[i + 1])
        for k in range(n):
            out.append(tuple(a.lerp(b, k / n)))
    out.append(tuple(points[-1]))
    return out


def smooth3(points, n=5):
    pts = [np.array(p, float) for p in points]
    out = []
    m = len(pts)
    for i in range(m - 1):
        p0 = pts[i - 1] if i > 0 else pts[i] - (pts[i + 1] - pts[i])
        p1 = pts[i]; p2 = pts[i + 1]
        p3 = pts[i + 2] if i + 2 < m else p2 + (p2 - p1)
        for k in range(n):
            t = k / n
            q = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3)
            out.append(tuple(q))
    out.append(tuple(pts[-1]))
    return out


def seat(P, cx):
    th = math.radians(20)
    d = Vector((0, -math.sin(th), math.cos(th)))
    nrm = Vector((0, math.cos(th), math.sin(th)))
    base = Vector((cx, -0.50, 0.275))
    S = [0.0, 0.12, 0.3, 0.5, 0.62, 0.72, 0.80, 0.90, 0.97, 1.0]
    W = [0.235, 0.245, 0.245, 0.26, 0.265, 0.21, 0.145, 0.15, 0.13, 0.09]
    L0 = 0.83
    Bd = [0.10, 0.13, 0.10, 0.095, 0.11, 0.07, 0.035, 0.03, 0.02, 0.01]
    L = 0.83
    rings = []
    for s, w, b in zip(S, W, Bd):
        c = base + d * (L * s)
        t = 0.04
        sec = [(-w, b), (-w + 0.045, b * 0.35), (-w * 0.55, 0.0), (0, 0.004), (w * 0.55, 0.0), (w - 0.045, b * 0.35), (w, b),
               (w + 0.018, b - 0.005), (w + 0.02, -t), (0, -t - 0.012), (-w - 0.02, -t), (-w - 0.018, b - 0.005)]
        rings.append([tuple(c + Vector((u, 0, 0)) + nrm * v) for u, v in sec])
    fs = P.loft(rings, "carbon", caps=True, smooth=True)
    for f in fs:
        f.normal_update()
        if f.normal.dot(nrm) > 0.25 and abs(f.normal.x) < 0.8:
            f.material_index = P.mi("alcantara")
    rings = []
    for t in (0.0, 0.25, 0.6, 0.9, 1.0):
        y = -0.56 + 0.54 * t
        top = 0.285 + 0.045 * t - (0.03 if t == 1.0 else 0)
        w = 0.24 - 0.01 * t
        bol = 0.065 * (1 - 0.3 * t)
        sec = [(-w, top + bol), (-w + 0.05, top + 0.02), (-0.12, top), (0, top + 0.003), (0.12, top), (w - 0.05, top + 0.02), (w, top + bol),
               (w + 0.02, top + bol - 0.01), (w + 0.025, 0.19), (-w - 0.025, 0.19), (-w - 0.02, top + bol - 0.01)]
        rings.append([(cx + u, y, z) for u, z in sec])
    fs = P.loft(rings, "carbon", caps=True, smooth=True)
    for f in fs:
        f.normal_update()
        if f.normal.z > 0.3:
            f.material_index = P.mi("alcantara")
    for sx in (-1, 1):
        strap = []
        for s, u, v in ((0.74, 0.075, 0.03), (0.60, 0.085, 0.016), (0.35, 0.10, 0.014), (0.10, 0.13, 0.016), (0.02, 0.17, 0.03)):
            c = base + d * (L * s) + nrm * v
            strap.append([tuple(c + Vector((sx * (u - 0.024), 0, 0))), tuple(c + Vector((sx * (u + 0.024), 0, 0)))])
        P.loft(strap, "accent", closed=False, caps=False, smooth=True, hint=tuple(nrm))
    lap = []
    for u, z in ((-0.23, 0.36), (-0.12, 0.345), (0, 0.34), (0.12, 0.345), (0.23, 0.36)):
        lap.append([(cx + u, -0.36, z), (cx + u, -0.41, z + 0.012)])
    P.loft(lap, "accent", closed=False, caps=False, smooth=True, hint=(0, 0.2, 1))
    P.box((cx - 0.03, -0.40, 0.34), (cx + 0.03, -0.35, 0.36), "chrome")


def cage(P):
    r = 0.021
    hoop = smooth3([(0.60, -0.70, 0.17), (0.60, -0.70, 0.60), (0.585, -0.71, 0.90), (0.53, -0.72, 1.03), (0.42, -0.72, 1.13), (0.2, -0.72, 1.185), (0.0, -0.72, 1.20)], 4)
    tube(P, hoop, r, "trim_black", caps=False)
    tube(P, [(0.56, -0.715, 0.97), (0.52, -1.0, 0.86), (0.47, -1.36, 0.68)], r, "trim_black")
    tube(P, [(0.60, -0.705, 0.78), (0.0, -0.705, 0.78)], r, "trim_black", caps=False)
    tube(P, [(0.60, -0.705, 0.22), (0.02, -0.72, 1.18)], r * 0.9, "trim_black")
    tube(P, [(0.47, -1.36, 0.68), (0.0, -1.36, 0.68)], r * 0.9, "trim_black", caps=False)
    for z in (0.17,):
        P.box((0.54, -0.76, 0.155), (0.66, -0.64, 0.17), "trim_black")


def dash(P):
    sec = [(0.42, 0.905), (0.60, 0.895), (0.82, 0.865), (0.86, 0.70), (0.58, 0.60), (0.42, 0.66), (0.375, 0.78), (0.385, 0.875)]
    rings = []
    for x in (-0.76, -0.55, -0.2, 0.0, 0.2, 0.55, 0.76):
        k = 1.0 - 0.10 * (abs(x) / 0.76) ** 2
        rings.append([(x, 0.93 - (0.93 - y) * 1.0, 0.60 + (z - 0.60) * k) for y, z in sec])
    P.loft(rings, "alcantara", caps=True, smooth=True)
    rings = []
    for x, h in ((DRV - 0.20, 0.0), (DRV - 0.17, 0.035), (DRV - 0.08, 0.055), (DRV, 0.06), (DRV + 0.08, 0.055), (DRV + 0.17, 0.035), (DRV + 0.20, 0.0)):
        rings.append([(x, 0.60, 0.895), (x, 0.36, 0.895 + h), (x, 0.345, 0.885 + h), (x, 0.44, 0.88)])
    P.loft(rings, "alcantara", closed=True, caps=True, smooth=True)
    cy, cz = 0.42, 0.875
    P.prism([(DRV - 0.165, 0.825), (DRV + 0.165, 0.825), (DRV + 0.165, 0.935), (DRV - 0.165, 0.935)], "Y", cy, cy + 0.01, "trim_black")
    for dx, w in ((-0.105, 0.05), (0.105, 0.05)):
        P.prism([(DRV + dx - w, 0.838), (DRV + dx + w, 0.838), (DRV + dx + w, 0.922), (DRV + dx - w, 0.922)], "Y", cy - 0.003, cy, "screen")
    ring = []
    for rr, yy in ((0.060, cy - 0.004), (0.060, cy - 0.018), (0.053, cy - 0.018), (0.053, cy - 0.004)):
        ring.append([(DRV + rr * math.cos(a), yy, 0.88 + rr * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 20, endpoint=False)])
    P.loft(ring, "chrome", caps=False, smooth=True)
    P.prism(circle((DRV, 0.88), 0.053, 20), "Y", cy - 0.006, cy - 0.004, "screen")
    for k in range(10):
        a = math.radians(225 - 30 * k)
        c0 = (DRV + 0.040 * math.cos(a), 0.88 + 0.040 * math.sin(a))
        c1 = (DRV + 0.050 * math.cos(a), 0.88 + 0.050 * math.sin(a))
        t = (-math.sin(a) * 0.002, math.cos(a) * 0.002)
        P.prism([(c0[0] - t[0], c0[1] - t[1]), (c0[0] + t[0], c0[1] + t[1]), (c1[0] + t[0], c1[1] + t[1]), (c1[0] - t[0], c1[1] - t[1])], "Y", cy - 0.008, cy - 0.006, "chrome")
    P.prism([(DRV - 0.003, 0.88), (DRV + 0.003, 0.878), (DRV + 0.034, 0.914), (DRV + 0.030, 0.918)], "Y", cy - 0.011, cy - 0.008, "accent")
    P.prism(rounded([(-0.135, 0.795), (0.135, 0.795), (0.135, 0.895), (-0.135, 0.895)], 0.01, 3), "Y", 0.368, 0.385, "screen")
    P.prism(rounded([(-0.15, 0.785), (0.15, 0.785), (0.15, 0.905), (-0.15, 0.905)], 0.012, 3), "Y", 0.372, 0.39, "trim_black")
    for x in (-0.66, 0.66):
        P.prism(rounded([(x - 0.06, 0.80), (x + 0.06, 0.80), (x + 0.06, 0.865), (x - 0.06, 0.865)], 0.012, 3), "Y", 0.365, 0.39, "trim_black")
    for x in (-0.08, 0.08):
        P.prism(rounded([(x - 0.055, 0.735), (x + 0.055, 0.735), (x + 0.055, 0.775), (x - 0.055, 0.775)], 0.008, 3), "Y", 0.372, 0.392, "trim_black")
    for k in range(5):
        x = -0.10 + 0.05 * k
        P.box((x - 0.012, 0.36, 0.705), (x + 0.012, 0.385, 0.722), "rim")
    sec = [(-0.115, 0.0), (-0.10, 1.0), (0.10, 1.0), (0.115, 0.0)]
    rings = []
    for y, z in ((0.45, 0.70), (0.25, 0.60), (0.0, 0.52), (-0.35, 0.47), (-0.75, 0.46)):
        rings.append([(-0.125, y, 0.14), (-0.11, y, z), (0.11, y, z), (0.125, y, 0.14)])
    P.loft(rings, "alcantara", closed=True, caps=True, smooth=False)
    P.prism(rounded([(-0.085, 0.20), (0.085, 0.20), (0.085, -0.22), (-0.085, -0.22)], 0.02, 3), "Z", 0.50, 0.575, "carbon")
    tube(P, [(0.0, 0.03, 0.56), (0.0, 0.015, 0.66)], 0.011, "chrome", 8)
    rings = []
    for z, r in ((0.655, 0.016), (0.675, 0.027), (0.70, 0.029), (0.715, 0.022), (0.722, 0.008)):
        rings.append([(r * math.cos(a), 0.012 + r * math.sin(a), z) for a in np.linspace(0, 2 * math.pi, 10, endpoint=False)])
    P.loft(rings, "alcantara", caps=True, smooth=True)
    P.prism(rounded([(-0.06, -0.30), (0.06, -0.30), (0.06, -0.55), (-0.06, -0.55)], 0.02, 3), "Z", 0.46, 0.50, "alcantara")
    tube(P, [(DRV, 0.42, 0.69), (DRV, 0.16, 0.796)], 0.045, "trim_black", 10)
    tube(P, [(DRV - 0.05, 0.25, 0.83), (DRV - 0.19, 0.22, 0.85)], 0.011, "trim_black", 6)
    tube(P, [(DRV + 0.05, 0.25, 0.83), (DRV + 0.19, 0.22, 0.85)], 0.011, "trim_black", 6)
    for x in (DRV - 0.06, DRV + 0.07):
        P.prism(rounded([(x - 0.035, 0.22), (x + 0.035, 0.22), (x + 0.035, 0.36), (x - 0.035, 0.36)], 0.01, 3), "Y", 0.80, 0.812, "chrome")
        tube(P, [(x, 0.81, 0.33), (x, 0.90, 0.45)], 0.008, "trim_black", 6)
    P.prism(rounded([(DRV - 0.22, 0.16), (DRV - 0.14, 0.16), (DRV - 0.14, 0.34), (DRV - 0.22, 0.34)], 0.01, 3), "Y", 0.78, 0.80, "trim_black")
    P.box((-0.11, 0.0, 1.085), (0.11, 0.02, 1.14), "trim_black")
    P.prism(rounded([(-0.10, 1.092), (0.10, 1.092), (0.10, 1.134), (-0.10, 1.134)], 0.008, 3), "Y", -0.005, 0.0, "chrome")
    tube(P, [(0.0, 0.015, 1.12), (0.0, 0.04, 1.17)], 0.012, "trim_black", 6)
    ex = [(0.20, 0.30, 0.215), (0.50, 0.30, 0.215)]
    tube(P, ex, 0.05, "accent", 12)
    tube(P, [(0.50, 0.30, 0.215), (0.545, 0.30, 0.215)], 0.022, "trim_black", 8)
    tube(P, [(0.53, 0.30, 0.215), (0.53, 0.30, 0.29)], 0.01, "chrome", 6)
    for x in (0.26, 0.44):
        tube(P, [(x - 0.008, 0.30, 0.215), (x + 0.008, 0.30, 0.215)], 0.053, "trim_black", 12)


def doors(P, src):
    for sx in (-1, 1):
        arm = []
        for y in (0.45, 0.2, -0.1, -0.4, -0.52):
            hit = src.ray((sx * 2.0, y, 0.74), (-sx, 0, 0))
            xw = hit.x - sx * 0.045
            arm.append([(xw, y, 0.70), (xw - sx * 0.055, y, 0.705), (xw - sx * 0.06, y, 0.74), (xw - sx * 0.05, y, 0.765), (xw, y, 0.775)])
        P.loft(arm, "alcantara", closed=False, caps=False, smooth=True, hint=(-sx, 0, 0.3))
        hit = src.ray((sx * 2.0, 0.0, 0.80), (-sx, 0, 0))
        xw = hit.x - sx * 0.05
        loop = smooth3([(xw, 0.10, 0.80), (xw - sx * 0.035, 0.07, 0.80), (xw - sx * 0.045, 0.0, 0.80), (xw - sx * 0.035, -0.07, 0.80), (xw, -0.10, 0.80)], 3)
        rings = [[(p[0], p[1], p[2] - 0.014), (p[0], p[1], p[2] + 0.014)] for p in loop]
        P.loft(rings, "accent", closed=False, caps=False, smooth=True, hint=(-sx, 0, 0))
        hit = src.ray((sx * 2.0, 0.33, 0.86), (-sx, 0, 0))
        xw = hit.x - sx * 0.05
        loop = smooth3([(xw, 0.37, 0.86), (xw - sx * 0.025, 0.35, 0.86), (xw - sx * 0.03, 0.31, 0.86), (xw - sx * 0.025, 0.27, 0.86), (xw, 0.25, 0.86)], 3)
        rings = [[(p[0], p[1], p[2] - 0.01), (p[0], p[1], p[2] + 0.01)] for p in loop]
        P.loft(rings, "accent", closed=False, caps=False, smooth=True, hint=(-sx, 0, 0))
        hit = src.ray((sx * 2.0, 0.42, 0.45), (-sx, 0, 0))
        xw = hit.x - sx * 0.042
        P.prism(circle((0.42, 0.45), 0.075, 14), "X", min(xw, xw - sx * 0.006), max(xw, xw - sx * 0.006), "trim_black")


def humps(P):
    for (cy, cz), r, x0, x1 in ((build.RA, build.RAR + 0.03, 0.47, 0.80), (build.FA, build.FAR + 0.03, 0.49, 0.80)):
        for sx in (-1, 1):
            n = 14
            a0, a1 = math.radians(-20), math.radians(200)
            rings = []
            for k in range(n + 1):
                a = a0 + (a1 - a0) * k / n
                y = cy + r * math.cos(a)
                z = cz + r * math.sin(a)
                rings.append([(sx * x1, y, z), (sx * x0, y, z), (sx * (x0 - 0.0), cy + (y - cy) * 0.0, cz + (z - cz) * 0.0)])
            P.loft(rings, "alcantara", closed=False, caps=False, smooth=True, hint=(-sx * 0.3, 0, 1))
    P.prism([(-0.72, 0.14), (0.72, 0.14), (0.72, 0.78), (-0.72, 0.78)], "Y", 0.955, 0.96, "trim_black")
    shelf = [[(-0.75, -0.80, 0.42), (0.75, -0.80, 0.42)], [(-0.75, -1.05, 0.50), (0.75, -1.05, 0.50)],
             [(-0.72, -1.40, 0.74), (0.72, -1.40, 0.74)], [(-0.65, -1.62, 0.90), (0.65, -1.62, 0.90)]]
    P.loft(shelf, "alcantara", closed=False, caps=False, smooth=True, hint=(0, 0.5, 1))
    P.prism([(-0.80, 0.14), (0.80, 0.14), (0.80, 0.44), (-0.80, 0.44)], "Y", -0.805, -0.80, "alcantara")


def liner(cage_ob):
    u = solid_half(cage_ob, "interior_liner", 1)
    bm = bmesh.new()
    bm.from_mesh(u.data)
    bm.normal_update()
    for v in bm.verts:
        if abs(v.co.x) > 1e-5:
            n = v.normal.copy()
            v.co -= n * 0.032
            if v.co.x < 0:
                v.co.x = 0
    bm.to_mesh(u.data)
    bm.free()
    O = build.O
    cut_hole(u, offset(O["arch_f"], 0.02), "X", 0.4, 1.2)
    cut_hole(u, offset(O["arch_r"], 0.02), "X", 0.4, 1.2)
    for key, axis, lo, hi in (("dlo", "X", 0.4, 1.2), ("windscreen", "Z", 0.75, 1.5), ("rear_window", "Z", 0.85, 1.5)):
        pts = O[key]
        d = 0.004 if area(pts) < 0 else -0.004
        cut_hole(u, offset(pts, d), axis, lo, hi)
    strip(u, ("cut", "cap", "endcap"))
    bm = bmesh.new()
    bm.from_mesh(u.data)
    dead = [f for f in bm.faces if not (-1.68 < f.calc_center_median().y < 0.97)]
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    bmesh.ops.reverse_faces(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    return bm


def steering(src=None):
    P = Part("steering_wheel", ["alcantara", "trim_black", "rim", "accent"])
    R, r = 0.178, 0.0165
    rings = []
    nseg = 32
    for k in range(nseg):
        a = 2 * math.pi * k / nseg
        c = Vector((R * math.sin(a), 0, R * math.cos(a)))
        rad = Vector((math.sin(a), 0, math.cos(a)))
        rings.append([tuple(c + rad * (r * math.cos(t)) + Vector((0, 1, 0)) * (r * math.sin(t))) for t in np.linspace(0, 2 * math.pi, 8, endpoint=False)])
    rings.append(rings[0])
    fs = P.loft(rings, "alcantara", caps=False, smooth=True)
    for f in fs:
        c = f.calc_center_median()
        if abs(c.x) < 0.02 and c.z > 0:
            f.material_index = P.mi("accent")
    hub = []
    for y, rr in ((0.02, 0.05), (-0.012, 0.062), (-0.03, 0.058), (-0.04, 0.045), (-0.043, 0.0)):
        hub.append([(rr * math.cos(a), y, rr * math.sin(a) - 0.0) for a in np.linspace(0, 2 * math.pi, 16, endpoint=False)])
    P.loft(hub, "trim_black", caps=False, smooth=True)
    for ang in (90, -90, 180):
        a = math.radians(ang)
        dx, dz = math.sin(a), math.cos(a)
        tx, tz = math.cos(a), -math.sin(a)
        secs = []
        for rad, w, t in ((0.045, 0.026, 0.02), (0.10, 0.022, 0.014), (0.165, 0.02, 0.012)):
            c = Vector((dx * rad, -0.012, dz * rad))
            secs.append([tuple(c + Vector((tx * w, -t / 2, tz * w))), tuple(c + Vector((tx * w, t / 2, tz * w))),
                         tuple(c + Vector((-tx * w, t / 2, -tz * w))), tuple(c + Vector((-tx * w, -t / 2, -tz * w)))])
        P.loft(secs, "trim_black", caps=True, smooth=False)
    for sx in (-1, 1):
        P.prism(rounded([(sx * 0.07, 0.065), (sx * 0.155, 0.075), (sx * 0.16, -0.035), (sx * 0.075, -0.02)], 0.012, 3), "Y", 0.035, 0.042, "rim")
        for dz in (0.03, -0.03):
            rr = []
            for y, rad in ((-0.02, 0.014), (-0.036, 0.014), (-0.04, 0.010)):
                rr.append([(sx * 0.085 + rad * math.cos(a), y, dz - 0.012 + rad * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 8, endpoint=False)])
            P.loft(rr, "rim", caps=True, smooth=True)
    ob = P.finish(mirror=False)
    ob.location = SW_POS
    ob.rotation_euler = Euler((-SW_TILT, 0, 0))
    return ob


def build_all():
    src = build.SRC["src"]
    P = Part("interior", ["alcantara", "carbon", "trim_black", "chrome", "accent", "screen", "rim"])
    for cx in (DRV, -DRV):
        seat(P, cx)
    n0 = len(P.bm.faces)
    cage(P)
    P.bm.faces.ensure_lookup_table()
    cage_faces = list(P.bm.faces[n0:])
    r = bmesh.ops.duplicate(P.bm, geom=cage_faces)
    newv = [g for g in r["geom"] if isinstance(g, bmesh.types.BMVert)]
    newf = [g for g in r["geom"] if isinstance(g, bmesh.types.BMFace)]
    for v in newv:
        v.co.x = -v.co.x
    bmesh.ops.reverse_faces(P.bm, faces=newf)
    dash(P)
    doors(P, src)
    humps(P)
    lb = liner(bpy.data.objects["cage_body"])
    lme = bpy.data.meshes.new("_liner")
    lb.to_mesh(lme)
    lb.free()
    remove_object("interior_liner")
    P.bm.from_mesh(lme)
    n1 = len(P.bm.faces)
    P.bm.faces.ensure_lookup_table()
    lf = [f for f in P.bm.faces if f.index >= 0][-len(lme.polygons):]
    r = bmesh.ops.duplicate(P.bm, geom=lf)
    newv = [g for g in r["geom"] if isinstance(g, bmesh.types.BMVert)]
    newf = [g for g in r["geom"] if isinstance(g, bmesh.types.BMFace)]
    for v in newv:
        v.co.x = -v.co.x
    bmesh.ops.reverse_faces(P.bm, faces=newf)
    for f in lf + newf:
        f.material_index = P.mi("alcantara")
    bmesh.ops.remove_doubles(P.bm, verts=[v for v in P.bm.verts if abs(v.co.x) < 1e-4], dist=1e-4)
    bpy.data.meshes.remove(lme)
    ob = P.finish(mirror=False, sharp=40)
    sw = steering()
    return {"interior": tri_count(ob), "steering_wheel": tri_count(sw)}
