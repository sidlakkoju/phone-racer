import bpy
import bmesh
import math
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
from rd_common import *


def body_bvh():
    o = bpy.data.objects["body"]
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.transform(bm, matrix=o.matrix_world, verts=bm.verts)
    t = BVHTree.FromBMesh(bm)
    return t, bm


def project(tree, p, direction=(0, 0, -1), start=3.0):
    d = Vector(direction).normalized()
    origin = Vector(p) - d * start
    hit = tree.ray_cast(origin, d)
    if hit[0] is None:
        return None, None
    return hit[0], hit[1]


def ribbon(bm, tree, pts, direction, width=0.006, lift=0.002, mat_index=0, sub=12, closed=False):
    path = []
    n = len(pts)
    segs = n if closed else n - 1
    for k in range(segs):
        a = Vector(pts[k])
        b = Vector(pts[(k + 1) % n])
        for s in range(sub):
            path.append(a.lerp(b, s / sub))
    if not closed:
        path.append(Vector(pts[-1]))
    hits = []
    for p in path:
        h, nrm = project(tree, p, direction)
        if h is not None and nrm.dot(-Vector(direction).normalized()) > 0.25:
            hits.append((h, nrm))
    rows = []
    m = len(hits)
    for k, (h, nrm) in enumerate(hits):
        a = hits[max(k - 1, 0)][0]
        b = hits[min(k + 1, m - 1)][0]
        if closed:
            a = hits[(k - 1) % m][0]
            b = hits[(k + 1) % m][0]
        t = (b - a)
        if t.length < 1e-6:
            t = Vector((0, 1, 0))
        side = t.normalized().cross(nrm).normalized()
        c = h + nrm * lift
        rows.append((bm.verts.new(c - side * width / 2), bm.verts.new(c + side * width / 2)))
    for k in range(len(rows) - 1 + (1 if closed else 0)):
        r0 = rows[k]
        r1 = rows[(k + 1) % len(rows)]
        f = bm.faces.new((r0[0], r0[1], r1[1], r1[0]))
        f.material_index = mat_index


def patch(bm, tree, poly, direction, lift=0.003, mat_index=0, n=10):
    a, b, c, d = [Vector(p) for p in poly]
    grid = []
    for i in range(n + 1):
        row = []
        for j in range(n + 1):
            p = a.lerp(b, i / n).lerp(d.lerp(c, i / n), j / n)
            h, nrm = project(tree, p, direction)
            row.append(bm.verts.new(h + nrm * lift) if h is not None else None)
        grid.append(row)
    for i in range(n):
        for j in range(n):
            q = (grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1])
            if all(q) and len(set(q)) == 4:
                try:
                    f = bm.faces.new(q)
                    f.material_index = mat_index
                except ValueError:
                    pass


def mirror_x(bm):
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    ret = bmesh.ops.duplicate(bm, geom=geom)
    vs = [g for g in ret["geom"] if isinstance(g, bmesh.types.BMVert)]
    fs = [g for g in ret["geom"] if isinstance(g, bmesh.types.BMFace)]
    bmesh.ops.scale(bm, vec=(-1, 1, 1), verts=vs)
    bmesh.ops.reverse_faces(bm, faces=fs)


def build_front():
    wipe(["body_front", "light_head", "body_seams"])
    tree, tb = body_bvh()
    bm = bmesh.new()
    xs = [0.0, 0.25, 0.45, 0.60, 0.72, 0.84]
    ys = [2.31, 2.315, 2.305, 2.27, 2.20, 2.02]
    top, bot, back = [], [], []
    for x, y in zip(xs, ys):
        top.append(bm.verts.new((x, y, 0.135 + 0.012 * (1 - x))))
        bot.append(bm.verts.new((x, y, 0.118 + 0.012 * (1 - x))))
        back.append(bm.verts.new((min(x * 1.12, 0.90), 1.82, 0.125)))
    for k in range(len(xs) - 1):
        bm.faces.new((top[k], top[k + 1], back[k + 1], back[k])).material_index = 0
        bm.faces.new((bot[k + 1], bot[k], back[k], back[k + 1])).material_index = 0
        bm.faces.new((bot[k], bot[k + 1], top[k + 1], top[k])).material_index = 0
    for (x0, x1, z0, z1, y, mi) in ((0.0, 0.57, 0.275, 0.425, 2.262, 1), (0.0, 0.64, 0.16, 0.275, 2.25, 0)):
        vs = [bm.verts.new(p) for p in ((x0, y, z0), (x1, y - 0.035, z0), (x1, y - 0.035, z1), (x0, y, z1))]
        bm.faces.new(vs).material_index = mi
    vs = [bm.verts.new(p) for p in ((0.0, 2.272, 0.285), (0.36, 2.262, 0.285), (0.36, 2.262, 0.305), (0.0, 2.272, 0.305))]
    bm.faces.new(vs).material_index = 0
    mirror_x(bm)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("body_front", bm, ["carbon", "trim_black"])

    bm = bmesh.new()
    down = (0, 0, -1)
    ribbon(bm, tree, [(0.555, 2.24, 0), (0.52, 1.95, 0), (0.485, 1.64, 0)], down)
    ribbon(bm, tree, [(0.0, 1.78, 0), (0.50, 1.78, 0)], down, width=0.004)
    ribbon(bm, tree, [(0.63, 2.15, 0), (0.71, 1.93, 0), (0.565, 1.95, 0)], down, closed=True, width=0.005)
    ribbon(bm, tree, [(0.0, 1.648, 0), (0.455, 1.632, 0)], down, width=0.03, lift=0.003)
    for y in (-0.40, 0.42):
        ribbon(bm, tree, [(0.0, y, 0), (0.54, y, 0)], down, width=0.012, lift=0.003)
    ribbon(bm, tree, [(0.0, 0.42, 0), (0.0, -0.40, 0)], down, width=0.03, lift=0.003)
    ribbon(bm, tree, [(0.60, -1.03, 0), (0.80, -1.04, 0), (0.985, -1.02, 0)], down, width=0.006)
    ribbon(bm, tree, [(0.0, -2.10, 0), (0.97, -2.085, 0)], down, width=0.006)
    mirror_x(bm)
    new_obj("body_seams", bm, ["trim_black"], smooth=True)

    bm = bmesh.new()
    patch(bm, tree, [(0.632, 2.13, 0), (0.70, 1.94, 0), (0.575, 1.955, 0), (0.575, 1.955, 0)], down, lift=0.0025, n=8)
    mirror_x(bm)
    new_obj("light_head", bm, ["paint"], smooth=True)
    tb.free()


def side_seams():
    wipe(["body_sideseams", "light_marker"])
    tree, tb = body_bvh()
    bm = bmesh.new()
    for sx in (1, -1):
        d = (-sx, 0, 0)
        for path in ([(0.887, 0.795), (0.875, 0.59), (0.80, 0.27)], [(-0.367, 0.925), (-0.30, 0.66), (-0.19, 0.285)]):
            ribbon(bm, tree, [(sx * 1.0, y, z) for y, z in path], d, width=0.006)
    new_obj("body_sideseams", bm, ["trim_black"], smooth=True)
    bm = bmesh.new()
    for sx in (1, -1):
        d = (-sx, 0, 0)
        patch(bm, tree, [(sx, 1.10, 0.585), (sx, 0.895, 0.585), (sx, 0.90, 0.555), (sx, 1.06, 0.555)], d, lift=0.003, mat_index=0, n=4)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("light_marker", bm, ["light_marker"], smooth=True)
    tb.free()


def fan(bm, c, r):
    cx, cy, cz = c
    lathe(bm, [(cy + 0.02, r), (cy - 0.10, r * 0.96)], segs=20, axis="y", center=(cx, 0, cz), mat_index=0)
    lathe(bm, [(cy - 0.10, r * 0.96), (cy - 0.10, 0.001)], segs=20, axis="y", center=(cx, 0, cz), mat_index=1)
    lathe(bm, [(cy - 0.09, r * 0.42), (cy - 0.02, r * 0.40), (cy + 0.02, r * 0.22), (cy + 0.05, r * 0.16), (cy + 0.05, 0.001)], segs=14, axis="y", center=(cx, 0, cz), mat_index=2)
    nb = 7
    for k in range(nb):
        a = 2 * math.pi * k / nb
        a2 = a + 0.55
        p = []
        for (ang, rr, yy) in ((a, r * 0.40, cy - 0.03), (a, r * 0.95, cy - 0.03), (a2, r * 0.95, cy - 0.075), (a2, r * 0.40, cy - 0.075)):
            p.append(bm.verts.new((cx + rr * math.sin(ang), yy, cz + rr * math.cos(ang))))
        bm.faces.new(p).material_index = 2


def nozzle(bm, c, r, length=0.10, mi=3, axis=(0, -1, 0), throat=0.45):
    ax = Vector(axis).normalized()
    up = Vector((0, 0, 1)) if abs(ax.z) < 0.9 else Vector((1, 0, 0))
    u = ax.cross(up).normalized()
    v = ax.cross(u).normalized()
    prof = [(-length, r * throat), (-length * 0.6, r * 0.62), (-length * 0.25, r * 0.86), (0, r), (0.004, r * 1.04), (0, r * 1.08), (-length * 0.3, r * 0.96), (-length, r * (throat + 0.12))]
    segs = 20
    rings = []
    C = Vector(c)
    for (a, rr) in prof:
        rings.append([bm.verts.new(C + ax * a + rr * (math.cos(2 * math.pi * i / segs) * u + math.sin(2 * math.pi * i / segs) * v)) for i in range(segs)])
    for k in range(len(rings) - 1):
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i])).material_index = mi
    bm.faces.new(rings[0]).material_index = 1


def shift(o, dy=-0.06):
    for v in o.data.vertices:
        v.co.y += dy


def build_rear():
    wipe(["body_rear", "light_tail", "light_brake", "light_reverse", "branding_plate", "thruster_rear", "fan_"])
    bm = bmesh.new()
    box(bm, (-0.66, -2.02, 0.17), (0.66, -1.98, 0.61), 1)
    box(bm, (-0.66, -2.19, 0.585), (0.66, -1.98, 0.61), 0)
    box(bm, (-0.64, -2.20, 0.405), (0.64, -2.0, 0.42), 0)
    for x in (-0.31, 0.0, 0.31):
        box(bm, (x - 0.006, -2.19, 0.19), (x + 0.006, -2.0, 0.41), 0)
    fl = [bm.verts.new(p) for p in ((-0.66, -1.55, 0.125), (0.66, -1.55, 0.125), (0.66, -2.23, 0.19), (-0.66, -2.23, 0.19))]
    bm.faces.new(fl).material_index = 0
    fl2 = [bm.verts.new(p) for p in ((-0.66, -1.55, 0.14), (0.66, -1.55, 0.14), (0.66, -2.23, 0.205), (-0.66, -2.23, 0.205))]
    bm.faces.new(fl2[::-1]).material_index = 0
    for x in (-0.62, -0.31, 0.0, 0.31, 0.62):
        box(bm, (x - 0.005, -2.24, 0.13), (x + 0.005, -1.7, 0.20), 0)
    for sx in (-1, 1):
        pts = [(sx * 0.66, -2.21, 0.19), (sx * 0.66, -2.21, 0.50), (sx * 0.60, -2.21, 0.60), (-sx * 0.0, -2.21, 0.60)]
        tube(bm, pts, 0.014, segs=8, mat_index=0)
        side = [bm.verts.new(p) for p in ((sx * 1.0, -1.86, 0.30), (sx * 1.0, -1.90, 0.60), (sx * 0.985, -2.17, 0.585), (sx * 0.975, -2.19, 0.30))]
        bm.faces.new(side).material_index = 0
        inner = [bm.verts.new(p) for p in ((sx * 0.70, -1.86, 0.20), (sx * 0.70, -2.20, 0.22), (sx * 0.72, -2.225, 0.56), (sx * 0.70, -1.86, 0.60))]
        bm.faces.new(inner).material_index = 0
        lowf = [bm.verts.new(p) for p in ((sx * 0.70, -2.20, 0.22), (sx * 0.975, -2.19, 0.30), (sx * 0.985, -2.17, 0.585), (sx * 0.72, -2.225, 0.56))]
        bm.faces.new(lowf).material_index = 0
    for x in (-0.47, -0.16, 0.16, 0.47):
        fan(bm, (x, -2.02, 0.30), 0.105)
    for x in (-0.305, 0.0, 0.305, -0.61 + 0.06, 0.61 - 0.06):
        lathe(bm, [(-2.10, 0.03), (-2.03, 0.034), (-2.03, 0.02), (-2.10, 0.018)], segs=12, axis="y", center=(x, 0, 0.505), mat_index=1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj("body_rear", bm, ["carbon", "trim_black", "metal_dark"])
    shift(o)

    bm = bmesh.new()
    for x in (-0.46, -0.155, 0.155, 0.46):
        nozzle(bm, (x, -2.125, 0.505), 0.048, length=0.11, mi=0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    shift(new_obj("thruster_rear", bm, ["titanium", "trim_black"]))

    bm = bmesh.new()
    box(bm, (-0.955, -2.165, 0.795), (0.955, -2.06, 0.835), 1)
    box(bm, (-0.93, -2.172, 0.806), (0.93, -2.16, 0.824), 0)
    new_obj("light_tail", bm, ["light_tail", "trim_black"], smooth=False)

    bm = bmesh.new()
    for sx in (-1, 1):
        v = [bm.verts.new(p) for p in ((sx * 0.74, -2.228, 0.545), (sx * 0.96, -2.185, 0.565), (sx * 0.96, -2.185, 0.58), (sx * 0.74, -2.228, 0.56))]
        bm.faces.new(v if sx > 0 else v[::-1]).material_index = 0
    shift(new_obj("light_brake", bm, ["light_tail"], smooth=False))

    bm = bmesh.new()
    th = math.atan2(0.13, 0.265)
    c = Vector((0, -2.145, 0.69))
    n = Vector((0, -math.cos(th), math.sin(th)))
    up = Vector((0, math.sin(th), math.cos(th)))
    w, h = 0.155, 0.08
    vs = [bm.verts.new(c + n * 0.012 + Vector((sx * w, 0, 0)) + up * sz * h) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    bm.faces.new(vs).material_index = 0
    vb = [bm.verts.new(c + n * 0.001 + Vector((sx * (w + 0.008), 0, 0)) + up * sz * (h + 0.008)) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    for k in range(4):
        bm.faces.new((vb[k], vb[(k + 1) % 4], vs[(k + 1) % 4], vs[k])).material_index = 0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("branding_plate", bm, ["plate"], smooth=False)


def wing_section(bm, x, y0, z0, chord, thick, tilt, mi_top=0, mi_bot=1):
    prof = [(0.0, 0.0), (0.06, 0.55), (0.3, 1.0), (0.7, 0.7), (1.0, 0.08), (1.0, -0.08), (0.7, -0.25), (0.3, -0.35), (0.06, -0.3)]
    ring = []
    ct, st = math.cos(tilt), math.sin(tilt)
    for (u, t) in prof:
        dy = -u * chord
        dz = t * thick
        ring.append(bm.verts.new((x, y0 + dy * ct - dz * st, z0 + dy * st + dz * ct)))
    return ring


def build_wing():
    wipe(["wing_main", "wing_mount"])
    bm = bmesh.new()
    stations = [(-1.02, -0.20, 0.36), (-0.82, -0.02, 0.44), (-0.74, 0.0, 0.46), (0.74, 0.0, 0.46), (0.82, -0.02, 0.44), (1.02, -0.20, 0.36)]
    rings = []
    for (x, dz, chord) in stations:
        rings.append(wing_section(bm, x, 0.0, dz, chord, 0.022, math.radians(-8)))
    n = len(rings[0])
    for k in range(len(rings) - 1):
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
            f.material_index = 0 if i < 4 else 1
    bm.faces.new(rings[0]).material_index = 1
    bm.faces.new(rings[-1][::-1]).material_index = 1
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj("wing_main", bm, ["paint", "titanium"], angle=40)
    o.location = (0, -1.99, 1.03)

    bm = bmesh.new()
    for sx in (-1, 1):
        x = sx * 0.47
        pts = [(x, -2.16, 0.84), (x, -2.27, 0.89), (x, -2.335, 0.96), (x, -2.31, 1.015), (x, -2.23, 1.03)]
        prev = None
        for (px, py, pz) in pts:
            w = 0.012
            d = 0.035
            ring = [bm.verts.new(p) for p in ((px - w, py - d, pz), (px + w, py - d, pz), (px + w, py + d, pz), (px - w, py + d, pz))]
            if prev:
                for i in range(4):
                    bm.faces.new((prev[i], prev[(i + 1) % 4], ring[(i + 1) % 4], ring[i]))
            prev = ring
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("wing_mount", bm, ["trim_black"], angle=40)
