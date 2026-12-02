import bpy
import bmesh
import math
from mathutils import Vector, Matrix
from rd_common import *


def wheel_mesh(R, W, side):
    bm = bmesh.new()
    Rr = R - 0.072
    h = W / 2
    tire = [(-h + 0.012, Rr), (-h + 0.002, Rr + 0.022), (-h, R - 0.045), (-h + 0.012, R - 0.014), (-h + 0.04, R),
            (-h * 0.35, R + 0.002), (h * 0.35, R + 0.002),
            (h - 0.04, R), (h - 0.012, R - 0.014), (h, R - 0.045), (h - 0.002, Rr + 0.022), (h - 0.012, Rr)]
    lathe(bm, tire, segs=48, axis="x", mat_index=0)
    barrel = [(h - 0.012, Rr), (h - 0.006, Rr - 0.004), (h - 0.012, Rr - 0.012), (h - 0.03, Rr - 0.016),
              (-h + 0.02, Rr - 0.016), (-h + 0.012, Rr)]
    lathe(bm, barrel, segs=48, axis="x", mat_index=1)
    a0 = h - 0.022
    disc = [(a0 - 0.004, Rr - 0.014), (a0, Rr - 0.03), (a0 - 0.012, 0.085), (a0 - 0.004, 0.075)]
    lathe(bm, disc, segs=48, axis="x", mat_index=2)
    hub = [(a0 - 0.004, 0.075), (a0 + 0.006, 0.07), (a0 + 0.012, 0.05), (a0 + 0.012, 0.0005)]
    lathe(bm, hub, segs=6, axis="x", mat_index=1)
    ns = 6
    for k in range(ns):
        ang = 2 * math.pi * k / ns + math.pi / 2
        for sgn in (-1, 1):
            r0, r1 = 0.06, Rr - 0.018
            w0, w1 = 0.012, 0.010
            off0, off1 = sgn * 0.022, sgn * 0.030
            d0, d1 = a0 - 0.010, a0 + 0.002
            t0, t1 = 0.016, 0.012
            pts = []
            for (r, off, w, d, t) in ((r0, off0, w0, d0, t0), (r1, off1, w1, d1, t1)):
                for (du, dd) in ((-w, 0), (w, 0), (w, t), (-w, t)):
                    u = off + du
                    y = r * math.cos(ang) - u * math.sin(ang)
                    z = r * math.sin(ang) + u * math.cos(ang)
                    pts.append(bm.verts.new((d - 0.004 + dd, y, z)))
            for idx in [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]:
                f = bm.faces.new([pts[i] for i in idx])
                f.material_index = 1
        r0, r1 = 0.075, Rr - 0.032
        q = []
        for (r, wv, d) in ((r0, 0.012, a0 - 0.0075), (r1, 0.021, a0 + 0.0005)):
            for u in (-wv, wv):
                y = r * math.cos(ang) - u * math.sin(ang)
                z = r * math.sin(ang) + u * math.cos(ang)
                q.append(bm.verts.new((d, y, z)))
        f = bm.faces.new((q[0], q[1], q[3], q[2]))
        f.material_index = 3
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    flip = [f for f in bm.faces if f.material_index in (2, 3) and f.normal.x < 0]
    bmesh.ops.reverse_faces(bm, faces=flip)
    if side < 0:
        bmesh.ops.scale(bm, vec=(-1, 1, 1), verts=bm.verts)
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    return bm


def brake_mesh(R, side, part):
    bm = bmesh.new()
    Rd = R - 0.10
    if part == "disc":
        lathe(bm, [(0.02, 0.09), (0.02, Rd), (0.05, Rd), (0.05, 0.09)], segs=32, axis="x", mat_index=0)
        lathe(bm, [(0.05, 0.09), (0.10, 0.08), (0.10, 0.0005)], segs=16, axis="x", mat_index=1)
    else:
        n = 8
        a0, a1 = math.radians(-35), math.radians(35)
        rings = []
        for i in range(n + 1):
            a = a0 + (a1 - a0) * i / n
            ring = []
            for (x, r) in ((0.0, Rd - 0.07), (0.0, Rd + 0.012), (0.07, Rd + 0.012), (0.07, Rd - 0.07)):
                ring.append(bm.verts.new((x, -r * math.cos(a), r * math.sin(a))))
            rings.append(ring)
        for i in range(n):
            for k in range(4):
                f = bm.faces.new((rings[i][k], rings[i][(k + 1) % 4], rings[i + 1][(k + 1) % 4], rings[i + 1][k]))
        bm.faces.new(rings[0][::-1])
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if side < 0:
        bmesh.ops.scale(bm, vec=(-1, 1, 1), verts=bm.verts)
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    return bm


def build_wheels():
    wipe(["wheel_", "disc_", "caliper_"])
    spec = {"fl": (-1, FA, FR, FTW, FTX), "fr": (1, FA, FR, FTW, FTX), "rl": (-1, RA, RR, RTW, RTX), "rr": (1, RA, RR, RTW, RTX)}
    for key, (s, y, R, W, tx) in spec.items():
        o = new_obj("wheel_" + key, wheel_mesh(R, W, s), ["rubber", "rim", "rim_disc", "titanium"], angle=30)
        o.location = (s * tx, y, R)
        d = new_obj("disc_" + key, brake_mesh(R, s, "disc"), ["disc", "metal_dark"])
        d.location = (s * (tx - 0.06), y, R)
        c = new_obj("caliper_" + key, brake_mesh(R, s, "cal"), ["titanium"])
        c.location = (s * (tx - 0.075), y, R)
