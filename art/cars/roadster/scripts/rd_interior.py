import bpy
import bmesh
import math
from mathutils import Vector, Matrix
from rd_common import *
from rd_details import nozzle, mirror_x

DX = -0.38
PX = 0.40


def slab(bm, pts, x0, x1, mi=0):
    a = [bm.verts.new((x0, y, z)) for (y, z) in pts]
    b = [bm.verts.new((x1, y, z)) for (y, z) in pts]
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((a[i], a[j], b[j], b[i])).material_index = mi
    bm.faces.new(a[::-1]).material_index = mi
    bm.faces.new(b).material_index = mi


def build_interior():
    wipe(["interior", "steering_wheel", "screen"])
    bm = bmesh.new()
    box(bm, (-0.84, -0.75, 0.125), (0.84, 1.30, 0.20), 1)
    slab(bm, [(1.30, 0.20), (1.30, 0.62), (1.18, 0.72), (0.95, 0.70), (0.86, 0.60), (0.92, 0.50), (1.05, 0.20)], -0.86, 0.06, 1)
    slab(bm, [(1.30, 0.20), (1.30, 0.62), (1.18, 0.70), (1.10, 0.20)], 0.06, 0.86, 1)
    slab(bm, [(0.95, 0.20), (0.95, 0.44), (0.60, 0.46), (-0.10, 0.40), (-0.62, 0.40), (-0.62, 0.20)], -0.11, 0.07, 0)
    slab(bm, [(-0.66, 0.20), (-0.66, 0.55), (-0.84, 0.94), (-0.96, 0.96), (-0.96, 0.20)], -0.56, 0.56, 1)
    slab(bm, [(-0.66, 0.20), (-0.66, 0.55), (-0.96, 0.55), (-0.96, 0.20)], -0.86, 0.86, 1)
    for sx in (-1, 1):
        slab(bm, [(1.30, 0.20), (1.30, 0.50), (-0.75, 0.62), (-0.75, 0.20)], sx * 0.80 - 0.03, sx * 0.80 + 0.03, 1)
    x0, x1 = DX - 0.25, DX + 0.25
    slab(bm, [(0.20, 0.215), (0.22, 0.30), (-0.28, 0.27), (-0.34, 0.20)], x0 + 0.03, x1 - 0.03, 0)
    slab(bm, [(-0.26, 0.24), (-0.36, 0.26), (-0.60, 0.86), (-0.63, 0.98), (-0.55, 1.00), (-0.50, 0.86)], x0 + 0.04, x1 - 0.04, 0)
    for sx in (x0, x1 - 0.06):
        slab(bm, [(0.20, 0.215), (0.22, 0.34), (-0.20, 0.36), (-0.30, 0.30), (-0.34, 0.20)], sx, sx + 0.06, 2)
        slab(bm, [(-0.22, 0.30), (-0.36, 0.26), (-0.58, 0.80), (-0.44, 0.84)], sx, sx + 0.06, 2)
    box(bm, (DX - 0.10, -0.585, 0.87), (DX + 0.10, -0.555, 0.93), 3)
    for x in (DX - 0.12, DX, DX + 0.12):
        box(bm, (x - 0.035, 1.02, 0.215), (x + 0.035, 1.06, 0.33), 4)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    warp_y(new_obj("interior", bm, ["interior_white", "suede", "suede", "screen", "aluminium"], angle=30))

    bm = bmesh.new()
    w, h, r = 0.17, 0.095, 0.017
    path = []
    cr = 0.05
    for (cx, cz, a0) in ((w - cr, h - cr, 0), (-w + cr, h - cr, 90), (-w + cr, -h + cr, 180), (w - cr, -h + cr, 270)):
        for k in range(5):
            a = math.radians(a0 + 90 * k / 4)
            path.append((cx + cr * math.cos(a), 0, cz + cr * math.sin(a)))
    path.append(path[0])
    tube(bm, path, r, segs=8, mat_index=0)
    box(bm, (-0.075, -0.03, -0.06), (0.075, 0.012, 0.06), 1)
    box(bm, (-w + 0.01, -0.012, -0.012), (w - 0.01, 0.006, 0.012), 1)
    lathe(bm, [(0.01, 0.045), (0.22, 0.05)], segs=12, axis="y", mat_index=1, cap=True)
    for sx in (-1, 1):
        box(bm, (sx * 0.10 - 0.02, -0.02, 0.02), (sx * 0.10 + 0.02, -0.012, 0.05), 2)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj("steering_wheel", bm, ["suede", "trim_black", "titanium"], angle=40)
    o.location = (DX, ymap(0.74), 0.71)
    o.rotation_euler = (math.radians(-20), 0, 0)

    bm = bmesh.new()
    t = math.radians(-12)
    c = Vector((0.02, 0.90, 0.75))
    ux = Vector((1, 0, 0))
    uz = Vector((0, math.sin(t), math.cos(t)))
    nrm = Vector((0, -math.cos(t), math.sin(t)))
    hw, hh = 0.21, 0.125
    f = [bm.verts.new(c + ux * sx * hw + uz * sz * hh) for sx, sz in ((1, -1), (-1, -1), (-1, 1), (1, 1))]
    b = [bm.verts.new(v.co - nrm * 0.012 + (v.co - c) * 0.03) for v in f]
    bm.faces.new(f).material_index = 0
    for k in range(4):
        bm.faces.new((f[(k + 1) % 4], f[k], b[k], b[(k + 1) % 4])).material_index = 1
    bm.faces.new(b[::-1]).material_index = 1
    box(bm, (0.0, 0.90, 0.56), (0.04, 0.94, 0.70), 1)
    for (cx, sgn) in ((DX - 0.11, 1), (DX + 0.11, 1)):
        cc = Vector((cx, 0.955, 0.715))
        q = [bm.verts.new(cc + ux * sx * 0.045 + uz * sz * 0.025) for sx, sz in ((1, -1), (-1, -1), (-1, 1), (1, 1))]
        bm.faces.new(q).material_index = 0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    warp_y(new_obj("screen", bm, ["screen", "trim_black"], smooth=False))


def copv(bm, c, r, L, axis, segs=28, mi=0, band=1, boss=2):
    prof = []
    nd = 8
    for k in range(nd + 1):
        a = math.pi / 2 * k / nd
        prof.append((-L / 2 - r * 0.72 * math.cos(a), max(r * math.sin(a), 0.0005) if k else 0.05))
    prof2 = [(-a, rr) for (a, rr) in prof[::-1]]
    lathe(bm, prof + prof2, segs=segs, axis=axis, center=c, mat_index=mi)
    for a in (-L / 2 + 0.01, L / 2 - 0.01, 0.0):
        w = 0.022
        lathe(bm, [(a - w, r + 0.001), (a - w, r + 0.006), (a + w, r + 0.006), (a + w, r + 0.001)], segs=segs, axis=axis, center=c, mat_index=band)
    e = L / 2 + r * 0.72
    for s in (-1, 1):
        pr = [(s * (e - 0.01), 0.05), (s * (e + 0.03), 0.05), (s * (e + 0.03), 0.03), (s * (e + 0.07), 0.03), (s * (e + 0.07), 0.0005)]
        lathe(bm, pr, segs=12, axis=axis, center=c, mat_index=boss)


def build_rocket():
    wipe(["copv_", "plumbing", "thruster_down", "thruster_yaw", "thruster_fairing", "skirt"])
    bm = bmesh.new()
    rp, Lp = 0.30, 1.02
    cp = (PX, 0.20, 0.53)
    copv(bm, cp, rp, Lp, "y")
    for y in (-0.22, 0.62):
        tube(bm, [(PX - 0.34, y, 0.20), (PX - 0.34, y, 0.50), (PX - 0.20, y, 0.80), (PX, y, 0.845), (PX + 0.20, y, 0.80), (PX + 0.34, y, 0.50), (PX + 0.34, y, 0.20)], 0.014, segs=8, mat_index=3)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    warp_y(new_obj("copv_cabin", bm, ["copv", "metal_dark", "aluminium", "trim_black"], angle=40))

    bm = bmesh.new()
    rt, Lt = 0.26, 0.60
    ct = (0.0, -1.34, 0.64)
    copv(bm, ct, rt, Lt, "x")
    for x in (-0.33, 0.33):
        tube(bm, [(x, -1.05, 0.36), (x, -1.06, 0.62), (x, -1.16, 0.86), (x, -1.34, 0.915), (x, -1.52, 0.86), (x, -1.62, 0.62), (x, -1.63, 0.36)], 0.016, segs=8, mat_index=3)
    tube(bm, [(-0.62, -1.07, 0.70), (-0.33, -1.06, 0.70), (0.33, -1.06, 0.70), (0.62, -1.07, 0.70)], 0.018, segs=8, mat_index=3)
    box(bm, (-0.86, -1.95, 0.30), (0.86, -0.95, 0.36), 3)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    warp_y(new_obj("copv_trunk", bm, ["copv", "metal_dark", "aluminium", "carbon"], angle=40))

    bm = bmesh.new()
    fy = FA - FR - 0.10
    ry = RA - RR - 0.10
    lines = [
        [(0.82, -1.28, 0.64), (0.86, -1.45, 0.50), (0.88, ry + 0.10, 0.42), (0.86, ry, 0.36), (0.86, ry, 0.30)],
        [(-0.82, -1.28, 0.64), (-0.86, -1.45, 0.50), (-0.88, ry + 0.10, 0.42), (-0.86, ry, 0.36), (-0.86, ry, 0.30)],
        [(0.60, -1.28, 0.40), (0.60, -1.95, 0.46), (0.46, -2.04, 0.505)],
        [(-0.60, -1.28, 0.40), (-0.60, -1.95, 0.46), (-0.46, -2.04, 0.505)],
        [(-0.46, -2.04, 0.505), (0.46, -2.04, 0.505)],
        [(PX, -0.60, 0.53), (PX, -0.72, 0.50), (0.30, -0.86, 0.42), (0.30, -1.15, 0.40), (0.60, -1.28, 0.40)],
        [(PX, 0.93, 0.53), (PX, 1.04, 0.42), (0.62, 1.16, 0.34), (0.90, fy + 0.05, 0.34), (0.955, fy, 0.34), (0.962, fy, 0.24)],
        [(0.62, 1.16, 0.34), (-0.62, 1.16, 0.34), (-0.90, fy + 0.05, 0.34), (-0.955, fy, 0.34), (-0.962, fy, 0.24)],
        [(0.62, 1.16, 0.34), (0.66, 1.75, 0.36), (0.78, 1.95, 0.38)],
        [(-0.62, 1.16, 0.34), (-0.66, 1.75, 0.36), (-0.78, 1.95, 0.38)],
    ]
    for ln in lines:
        tube(bm, ln, 0.013, segs=6, mat_index=0)
    for c in ((0.82, -1.28, 0.64), (-0.82, -1.28, 0.64), (PX, -0.60, 0.53), (PX, 0.93, 0.53)):
        box(bm, (c[0] - 0.03, c[1] - 0.03, c[2] - 0.03), (c[0] + 0.03, c[1] + 0.03, c[2] + 0.03), 1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("plumbing", bm, ["aluminium", "metal_dark"], angle=40)

    bm = bmesh.new()
    for sx in (-1, 1):
        nozzle(bm, (sx * 0.965, fy, 0.07), 0.045, length=0.14, mi=0, axis=(0, 0, -1), throat=0.6)
        nozzle(bm, (sx * 0.86, ry, 0.10), 0.05, length=0.18, mi=0, axis=(0, 0, -1), throat=0.6)
        lathe(bm, [(0.17, 0.05), (0.21, 0.058), (0.21, 0.05)], segs=16, axis="z", center=(sx * 0.965, fy, 0), mat_index=0)
        lathe(bm, [(0.27, 0.055), (0.31, 0.063), (0.31, 0.055)], segs=16, axis="z", center=(sx * 0.86, ry, 0), mat_index=0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("thruster_down", bm, ["aluminium", "trim_black"], angle=40)

    bm = bmesh.new()
    for sx in (-1, 1):
        lathe(bm, [(0.20, 0.06), (0.33, 0.06), (0.40, 0.048), (0.455, 0.026), (0.475, 0.0005)], segs=16, axis="z", center=(sx * 0.962, fy, 0), mat_index=0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("thruster_fairing", bm, ["paint"], angle=40)

    bm = bmesh.new()
    for sx in (-1, 1):
        nozzle(bm, (sx * 0.845, 1.98, 0.37), 0.04, length=0.09, mi=0, axis=(sx, 0.25, 0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("thruster_yaw", bm, ["titanium", "trim_black"], angle=40)

    bm = bmesh.new()
    t = 0.008
    for sx in (-1, 1):
        box(bm, (sx * 0.955 - t, RA + RR + 0.06, 0.0), (sx * 0.955 + t, FA - FR - 0.20, 0.11), 0)
    box(bm, (-0.955, FA - FR - 0.20 - t, 0.0), (0.955, FA - FR - 0.20 + t, 0.11), 0)
    box(bm, (-0.955, RA + RR + 0.06 - t, 0.0), (0.955, RA + RR + 0.06 + t, 0.11), 0)
    o = new_obj("skirt", bm, ["rubber"], smooth=False)
    o.location = (0, 0, 0.125)
