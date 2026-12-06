import bpy
import bmesh
import math
from mathutils import Vector
from rd_common import *
import rd_lines as RL
import rd_rear as RR_

HALF = [(0.0, 1.19), (0.12, 1.155), (0.28, 1.095), (0.44, 1.015), (0.58, 0.92), (0.70, 0.80), (0.78, 0.66), (0.81, 0.50), (0.82, -0.80), (0.36, -1.52)]
NF = 7
Z_PACK = 0.104
SKIRT_H = 0.10
SKIRT_T = 0.012


def outline():
    right = HALF
    left = [(-x, y) for x, y in HALF[::-1] if x > 0]
    return right + left


def wall(bm, pts, z0, z1, t, mi=0):
    n = len(pts)
    inner, outer = [], []
    for k, (x, y) in enumerate(pts):
        a = Vector(pts[max(k - 1, 0)])
        b = Vector(pts[min(k + 1, n - 1)])
        d = (b - a).normalized()
        nrm = Vector((d.y, -d.x))
        inner.append((x - nrm.x * t / 2, y - nrm.y * t / 2))
        outer.append((x + nrm.x * t / 2, y + nrm.y * t / 2))
    for k in range(n - 1):
        q = [bm.verts.new((outer[k][0], outer[k][1], z0)), bm.verts.new((outer[k + 1][0], outer[k + 1][1], z0)), bm.verts.new((outer[k + 1][0], outer[k + 1][1], z1)), bm.verts.new((outer[k][0], outer[k][1], z1))]
        r = [bm.verts.new((inner[k][0], inner[k][1], z0)), bm.verts.new((inner[k + 1][0], inner[k + 1][1], z0)), bm.verts.new((inner[k + 1][0], inner[k + 1][1], z1)), bm.verts.new((inner[k][0], inner[k][1], z1))]
        bm.faces.new(q).material_index = mi
        bm.faces.new(r[::-1]).material_index = mi
        bm.faces.new((q[0], r[0], r[1], q[1])).material_index = mi
        bm.faces.new((q[3], q[2], r[2], r[3])).material_index = mi
        if k == 0:
            bm.faces.new((q[0], q[3], r[3], r[0])).material_index = mi
        if k == n - 2:
            bm.faces.new((q[1], r[1], r[2], q[2])).material_index = mi


def skirt_obj(name, pts):
    bm = bmesh.new()
    wall(bm, pts, 0.0, SKIRT_H, SKIRT_T)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj(name, bm, ["rubber"], smooth=False)
    o.location = (0, 0, Z_PACK + 0.006)
    o["deploy_m"] = SKIRT_H
    o["deploy_axis_blender"] = "-Z"
    return o


def build_under():
    wipe(["skirt", "body_under_pack", "body_under_duct"])
    ol = outline()
    bm = bmesh.new()
    bot = [bm.verts.new((x, y, Z_PACK)) for x, y in ol]
    top = [bm.verts.new((x, y, Z_PACK + 0.02)) for x, y in ol]
    bm.faces.new(bot[::-1]).material_index = 0
    n = len(ol)
    for k in range(n):
        bm.faces.new((bot[k], bot[(k + 1) % n], top[(k + 1) % n], top[k])).material_index = 0
    for (x0, y0, x1, y1) in ((0.0, 1.15, 0.0, -1.50), (-0.79, 0.50, 0.79, 0.50), (-0.80, -0.20, 0.80, -0.20), (-0.62, -1.10, 0.62, -1.10)):
        d = Vector((x1 - x0, y1 - y0)).normalized()
        nrm = Vector((d.y, -d.x)) * 0.004
        q = [bm.verts.new((x0 + nrm.x, y0 + nrm.y, Z_PACK - 0.0008)), bm.verts.new((x1 + nrm.x, y1 + nrm.y, Z_PACK - 0.0008)), bm.verts.new((x1 - nrm.x, y1 - nrm.y, Z_PACK - 0.0008)), bm.verts.new((x0 - nrm.x, y0 - nrm.y, Z_PACK - 0.0008))]
        f = bm.faces.new(q)
        f.material_index = 1
    for k in range(n):
        a = Vector(ol[k])
        b = Vector(ol[(k + 1) % n])
        m = int((b - a).length / 0.22)
        for i in range(1, m):
            p = a.lerp(b, i / m)
            c = p * 0.965
            lathe(bm, [(Z_PACK - 0.004, 0.009), (Z_PACK, 0.009)], segs=6, axis="z", center=(c.x, c.y, 0), mat_index=2, cap=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    for f in bm.faces:
        if f.material_index == 1 and f.normal.z > 0:
            f.normal_flip()
    new_obj("body_under_pack", bm, ["carbon", "trim_black", "aluminium"], angle=40)

    bm = bmesh.new()
    y_a, y_b = -1.52, RR_.Y0 + 0.19
    secs = []
    for t in (0.0, 0.3, 0.6, 1.0):
        y = y_a + (y_b - y_a) * t
        w = 0.36 + (0.63 - 0.36) * t
        s = t * t * (3 - 2 * t)
        zb = Z_PACK + (0.205 - Z_PACK) * s
        zt = Z_PACK + 0.05 + (0.405 - Z_PACK - 0.05) * s
        secs.append([bm.verts.new(p) for p in ((-w, y, zb), (w, y, zb), (w, y, zt), (-w, y, zt))])
    for a, b in zip(secs, secs[1:]):
        for i in range(4):
            j = (i + 1) % 4
            f = bm.faces.new((a[i], a[j], b[j], b[i]))
            f.material_index = 0
    for x in (-0.31, 0.0, 0.31):
        q = [bm.verts.new(p) for p in ((x * 0.6, y_a + 0.25, Z_PACK + 0.03), (x, y_b, 0.21), (x, y_b, 0.40), (x * 0.6, y_a + 0.25, Z_PACK + 0.07))]
        bm.faces.new(q).material_index = 0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.reverse_faces(bm, faces=[f for f in bm.faces])
    new_obj("body_under_duct", bm, ["carbon"], angle=40)

    R = HALF
    L = [(-x, y) for x, y in HALF]
    skirt_obj("skirt_front", L[NF:0:-1] + R[0:NF + 1])
    skirt_obj("skirt_side_r", R[NF:NF + 2])
    skirt_obj("skirt_side_l", L[NF:NF + 2])
    sr = bmesh.new()
    wall(sr, R[NF + 1:NF + 3], 0.0, SKIRT_H, SKIRT_T)
    wall(sr, L[NF + 1:NF + 3], 0.0, SKIRT_H, SKIRT_T)
    bmesh.ops.recalc_face_normals(sr, faces=sr.faces)
    o = new_obj("skirt_rear", sr, ["rubber"], smooth=False)
    o.location = (0, 0, Z_PACK + 0.006)
    o["deploy_m"] = SKIRT_H
    o["deploy_axis_blender"] = "-Z"


def pack_outline(k):
    right = list(HALF[0:NF + 1]) + [(0.82, -0.93)]
    for a in (0, -30, -60, -90):
        right.append((0.70 + 0.12 * math.cos(math.radians(a)), -0.93 + 0.12 * math.sin(math.radians(a))))
    pts = right + [(-x, y) for x, y in right[::-1] if x > 0]
    cy = 0.1
    return [(x * k, cy + (y - cy) * k) for x, y in pts]


def scaled(k, dy=0.0):
    cy = 0.2
    return [(x * k, cy + (y - cy) * k + dy) for x, y in outline()]


def slab(bm, pts, z0, z1, mi, chamfer=0.0):
    n = len(pts)
    bot = [bm.verts.new((x, y, z0)) for x, y in pts]
    if chamfer:
        cx = sum(p[0] for p in pts) / n
        cyy = sum(p[1] for p in pts) / n
        mid = [bm.verts.new((x, y, z1 - chamfer)) for x, y in pts]
        top = [bm.verts.new((cx + (x - cx) * 0.96, cyy + (y - cyy) * 0.975, z1)) for x, y in pts]
        for k in range(n):
            j = (k + 1) % n
            bm.faces.new((bot[k], bot[j], mid[j], mid[k])).material_index = mi
            bm.faces.new((mid[k], mid[j], top[j], top[k])).material_index = mi
    else:
        top = [bm.verts.new((x, y, z1)) for x, y in pts]
        for k in range(n):
            j = (k + 1) % n
            bm.faces.new((bot[k], bot[j], top[j], top[k])).material_index = mi
    bm.faces.new(top).material_index = mi
    bm.faces.new(bot[::-1]).material_index = mi
    return top


def build_powertrain():
    wipe(["battery_pack", "drive_unit"])
    bm = bmesh.new()
    Z0 = Z_PACK + 0.022
    tray = pack_outline(0.975)
    slab(bm, tray, Z0, Z0 + 0.012, 1)
    lid = pack_outline(0.90)
    slab(bm, lid, Z0 + 0.012, Z0 + 0.105, 0, chamfer=0.03)
    for k, (x, y) in enumerate(tray):
        a = Vector(tray[k])
        b = Vector(tray[(k + 1) % len(tray)])
        m = max(int((b - a).length / 0.30), 1)
        for i in range(m):
            p = a.lerp(b, (i + 0.5) / m)
            d = (b - a).normalized()
            nrm = Vector((d.y, -d.x))
            c = p + nrm * 0.022
            box(bm, (c.x - 0.03, c.y - 0.03, Z0), (c.x + 0.03, c.y + 0.03, Z0 + 0.008), 1)
    for yy, hw in ((0.74, 0.50), (0.3, 0.62), (-0.2, 0.62)):
        box(bm, (-hw, yy - 0.004, Z0 + 0.105), (hw, yy + 0.004, Z0 + 0.108), 1)
    box(bm, (-0.30, -0.93, Z0 + 0.105), (0.30, -0.62, Z0 + 0.185), 2)
    for x in (-0.24, -0.12, 0.0, 0.12, 0.24):
        box(bm, (x - 0.02, -0.94, Z0 + 0.12), (x + 0.02, -0.61, Z0 + 0.195), 2)
    arc = [(-x, y) for x, y in HALF[NF:0:-1]] + HALF[0:NF + 1]
    for k, zz in ((0.945, Z0 + 0.028), (0.925, Z0 + 0.052), (0.905, Z0 + 0.028)):
        tube(bm, [(x * k, 0.2 + (y - 0.2) * k, zz) for x, y in arc], 0.013, segs=6, mat_index=2)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("battery_pack", bm, ["pack_lid", "cast_alu", "trim_black"], angle=35)

    bm = bmesh.new()
    zc = 0.27
    for (yy, sx) in ((-1.36, 1), (-1.56, -1)):
        prof = [(-0.17, 0.085), (-0.16, 0.098), (0.14, 0.098), (0.15, 0.085)]
        lathe(bm, prof, segs=20, axis="x", center=(0, yy, zc), mat_index=0, cap=True)
        for a in (-0.12, -0.08, -0.04, 0.0, 0.04, 0.08, 0.12):
            lathe(bm, [(a - 0.006, 0.098), (a - 0.006, 0.108), (a + 0.006, 0.108), (a + 0.006, 0.098)], segs=20, axis="x", center=(0, yy, zc), mat_index=0)
        g = sx * 0.21
        lathe(bm, [(g - sx * 0.06, 0.10), (g - sx * 0.05, 0.15), (g + sx * 0.02, 0.15), (g + sx * 0.05, 0.11), (g + sx * 0.06, 0.05), (g + sx * 0.06, 0.03)], segs=24, axis="x", center=(0, yy - 0.02, zc + 0.015), mat_index=0)
        for k in range(10):
            t = 2 * math.pi * k / 10
            box(bm, (g + sx * 0.02 - 0.006, yy - 0.02 + 0.135 * math.cos(t) - 0.008, zc + 0.015 + 0.135 * math.sin(t) - 0.008), (g + sx * 0.03 + 0.006, yy - 0.02 + 0.135 * math.cos(t) + 0.008, zc + 0.015 + 0.135 * math.sin(t) + 0.008), 0)
        wx = sx * (RTX - RTW / 2 + 0.02)
        tube(bm, [(g + sx * 0.06, yy - 0.02, zc + 0.015), (wx, RA, RR)], 0.022, segs=8, mat_index=3)
        box(bm, (-0.15 * 1 + (0.02 if sx > 0 else -0.02), yy - 0.075, zc + 0.10), (0.15 + (0.02 if sx > 0 else -0.02), yy + 0.075, zc + 0.16), 0)
        box(bm, (-0.11, yy - 0.05, zc + 0.16), (0.11, yy + 0.05, zc + 0.172), 0)
        for xo in (-0.09, 0.09):
            tube(bm, [(xo, yy, zc + 0.17), (xo, yy + 0.06, zc + 0.185), (xo * 0.8, -1.10, zc + 0.12), (xo * 0.8, -0.92, Z_PACK + 0.20)], 0.014, segs=6, mat_index=1)
        for xm in (-0.19, 0.19):
            box(bm, (xm - 0.02, yy - 0.03, zc - 0.13), (xm + 0.02, yy + 0.03, zc - 0.05), 2)
    box(bm, (-0.16, -1.52, zc - 0.07), (0.16, -1.40, zc + 0.07), 0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("drive_unit", bm, ["cast_alu", "hv_orange", "trim_black", "metal_dark"], angle=35)
