import bpy
import bmesh
import math
from mathutils import Vector, Matrix
from rd_common import *
from rd_details import nozzle, mirror_x, thruster_obj, thruster_bell, body_bvh, project, cut_port
import rd_lines as RL

YAW_Y, YAW_Z, YAW_R = 1.86, 0.215, 0.030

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
    wipe(["copv_", "plumbing", "thruster_down", "thruster_yaw", "thruster_fairing"])
    bm = bmesh.new()
    rp, Lp = 0.265, 1.02
    TX = 0.47
    cp = (TX, 0.14, 0.525)
    copv(bm, cp, rp, Lp, "y")
    for y in (-0.26, 0.54):
        tube(bm, [(TX - 0.30, y, 0.26), (TX - 0.30, y, 0.50), (TX - 0.18, y, 0.755), (TX, y, 0.80), (TX + 0.18, y, 0.755), (TX + 0.30, y, 0.50), (TX + 0.30, y, 0.26)], 0.012, segs=8, mat_index=3)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    warp_y(new_obj("copv_cabin", bm, ["copv", "metal_dark", "aluminium", "trim_black"], angle=40))

    bm = bmesh.new()
    rt, Lt = 0.32, 0.04
    ct = (0.0, -1.20, 0.74)
    copv(bm, ct, rt, Lt, "x")
    for x in (-0.33, 0.33):
        tube(bm, [(x * 0.6, ct[1] + 0.332 * math.cos(math.radians(a)), ct[2] + 0.332 * math.sin(math.radians(a))) for a in range(-40, 221, 20)], 0.012, segs=8, mat_index=3)
    tube(bm, [(-0.62, -0.99, 0.80), (-0.25, -0.86, 0.86), (0.25, -0.86, 0.86), (0.62, -0.99, 0.80)], 0.018, segs=8, mat_index=3)
    box(bm, (0.30, -1.25, 0.70), (0.42, -1.15, 0.80), 1)
    lathe(bm, [(0.42, 0.035), (0.56, 0.035), (0.56, 0.0005)], segs=12, axis="x", center=(0, -1.20, 0.75), mat_index=1)
    box(bm, (-0.56, -1.45, 0.50), (-0.40, -0.95, 0.53), 3)
    box(bm, (0.40, -1.45, 0.50), (0.56, -0.95, 0.53), 3)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("copv_trunk", bm, ["copv", "metal_dark", "aluminium", "carbon"], angle=40)

    bm = bmesh.new()
    fy = FA - FR - 0.10
    fty = 0.925
    ftx = float(RL.section(RL.unwarp_y(0.97, fty))[3][0])
    ftz = float(RL.section(RL.unwarp_y(0.97, fty))[3][2])
    ry = RA - RR - 0.10
    lines = [
        [(0.56, -1.20, 0.75), (0.60, -1.50, 0.70), (0.62, -1.70, 0.78), (0.70, -1.86, 0.82), (0.765, -1.998, 0.82), (0.765, -1.998, 0.76)],
        [(0.56, -1.20, 0.75), (0.56, -1.60, 0.62), (0.0, -1.80, 0.58), (-0.60, -1.70, 0.60), (-0.62, -1.70, 0.78), (-0.70, -1.86, 0.82), (-0.765, -1.998, 0.82), (-0.765, -1.998, 0.76)],
        [(0.56, -1.60, 0.62), (0.50, -1.95, 0.52), (0.46, -2.04, 0.505)],
        [(0.0, -1.80, 0.58), (0.0, -2.04, 0.505)],
        [(-0.46, -2.04, 0.505), (0.46, -2.04, 0.505)],
        [(PX, -0.60, 0.53), (PX, -0.72, 0.56), (0.50, -0.95, 0.66), (0.56, -1.20, 0.75)],
        [(PX, 0.93, 0.53), (PX, 1.04, 0.42), (0.62, 1.16, 0.34), (0.86, fy + 0.05, 0.34), (ftx - 0.03, fty, 0.36), (ftx - 0.005, fty, 0.33)],
        [(0.62, 1.16, 0.34), (-0.62, 1.16, 0.34), (-0.86, fy + 0.05, 0.34), (-(ftx - 0.03), fty, 0.36), (-(ftx - 0.005), fty, 0.33)],
        [(0.62, 1.16, 0.34), (0.66, 1.75, 0.36), (0.78, 1.95, 0.38)],
        [(-0.62, 1.16, 0.34), (-0.66, 1.75, 0.36), (-0.78, 1.95, 0.38)],
    ]
    for ln in lines:
        tube(bm, ln, 0.013, segs=6, mat_index=0)
    for c in ((PX, -0.60, 0.53), (PX, 0.93, 0.53)):
        box(bm, (c[0] - 0.03, c[1] - 0.03, c[2] - 0.03), (c[0] + 0.03, c[1] + 0.03, c[2] + 0.03), 1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("plumbing", bm, ["aluminium", "metal_dark"], angle=40)

    fb = bmesh.new()
    fr_ = 0.05
    fprof = [(ftz - 0.006, 0.0005), (ftz - 0.006, fr_ * 0.92), (ftz + 0.004, fr_ * 1.04), (0.33, fr_), (0.40, fr_ * 0.97), (0.44, fr_ * 0.88), (0.47, fr_ * 0.72), (0.495, fr_ * 0.48), (0.510, fr_ * 0.24), (0.519, 0.0005)]
    for sx in (-1, 1):
        n0 = len(fb.verts)
        lathe(fb, fprof, segs=32, axis="z", center=(sx * ftx, fty, 0), mat_index=0)
        fb.verts.ensure_lookup_table()
        for v in fb.verts[n0:]:
            v.co.x = sx * (ftx - 0.004) + (v.co.x - sx * ftx) * 0.72
    bmesh.ops.recalc_face_normals(fb, faces=fb.faces)
    new_obj("thruster_fairing_f", fb, ["paint"], angle=40)
    for sx, tag in ((-1, "l"), (1, "r")):
        thruster_bell("thruster_down_f" + tag, (sx * (ftx - 0.004), fty, 0.122), (0, 0, -1), 0.034, 0.075, 0.020, 0.026, 0.10, 0.034, ring=0.03, mats=["silver_dark", "silver_dark", "silver_dark", "trim_black"])
        thruster_bell("thruster_down_r" + tag, (sx * 0.765, -1.998, 0.204), (0, 0, -1), 0.039, 0.066, 0.016, 0.029, 0.53, 0.036, ring=0.02, mats=["silver_dark", "silver_dark", "silver_dark", "trim_black"])


    for sx, tag in ((-1, "l"), (1, "r")):
        tree, tb = body_bvh()
        h, nrm = project(tree, (sx * 1.6, YAW_Y, YAW_Z), (-sx, 0, 0))
        tb.free()
        if h is None:
            continue
        nrm = Vector(nrm).normalized()
        if nrm.x * sx < 0:
            nrm = -nrm
        body = bpy.data.objects["body"]
        cut_port(body, h, nrm, YAW_R + 0.003)
        import rd_body2
        rd_body2.apply_normals(body)
        thruster_bell("thruster_yaw_" + tag, Vector(h) + nrm * 0.0005, nrm, YAW_R, 0.058, 0.013, 0.017, 0.05, 0.022, ring=0.018, mats=["silver_dark", "silver_dark", "silver_dark", "trim_black"], bezel=0.006)
