import bpy
import bmesh
import math
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
from rd_common import *

FLOOR = 0.248
STEP_Y = -0.60
STEP_Z = 0.335
BULK_Y = -0.805
DX = -0.42
SEAT_X = (-0.42, 0.42)
SEAT_Y = -0.42
SEAT_Z = 0.31
RECLINE = 20.0
CUSH = 9.0
HUB = (DX, 0.19, 0.71)
COL = 20.0
SCR_C = (0.0, 0.40, 0.69)
SCR_W = 0.352
SCR_H = 0.22
SCR_TILT = 14.0
DASH_R = 0.45
DASH_TOP = 0.768
EYE = (DX, -0.47, 1.02)

BACK = [
    (-0.12, 0.25, 0.10, 0.10),
    (0.00, 0.258, 0.13, 0.10),
    (0.11, 0.264, 0.15, 0.10),
    (0.22, 0.27, 0.145, 0.095),
    (0.33, 0.275, 0.125, 0.09),
    (0.42, 0.278, 0.10, 0.085),
    (0.49, 0.278, 0.085, 0.08),
    (0.545, 0.255, 0.07, 0.075),
    (0.595, 0.195, 0.042, 0.07),
    (0.64, 0.152, 0.026, 0.07),
    (0.70, 0.158, 0.022, 0.07),
    (0.77, 0.152, 0.02, 0.068),
    (0.805, 0.124, 0.015, 0.065),
    (0.82, 0.09, 0.01, 0.06),
]

CUSHION = [
    (-0.05, 0.25, 0.07, 0.09),
    (0.05, 0.255, 0.085, 0.09),
    (0.20, 0.26, 0.11, 0.10),
    (0.34, 0.265, 0.12, 0.11),
    (0.44, 0.265, 0.11, 0.12),
    (0.50, 0.26, 0.08, 0.13),
    (0.53, 0.25, 0.03, 0.13),
]


def loft(bm, secs, mi=None, caps=(0, 0)):
    rings = [[bm.verts.new(Vector(p)) for p in s] for s in secs]
    n = len(secs[0])
    for k in range(len(rings) - 1):
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
            f.material_index = mi(k, i) if mi else 0
    for r, c in ((rings[0], caps[0]), (rings[-1], caps[1])):
        if c is not None:
            bm.faces.new(r[::-1] if r is rings[0] else r).material_index = c
    return rings


def pt(axis, u, v, a):
    if axis == "x":
        return Vector((a, u, v))
    if axis == "y":
        return Vector((u, a, v))
    return Vector((u, v, a))


def prism(bm, poly, axis, a0, a1, mi=0, side=None):
    return loft(bm, [[pt(axis, u, v, a0) for u, v in poly], [pt(axis, u, v, a1) for u, v in poly]],
                mi=(lambda k, i: side[i]) if side else (lambda k, i: mi), caps=(mi, mi))


def ring_loop(bm, ring, mi=0):
    f = bm.faces.new(ring)
    f.material_index = mi
    return f


def clamp_floor(bm, z=FLOOR + 0.002):
    for v in bm.verts:
        if v.co.z < z:
            v.co.z = z


def glass_probe():
    dg = bpy.context.evaluated_depsgraph_get()
    vs, ps = [], []
    for n in ("glass", "glass_trunk", "body", "body_under"):
        o = bpy.data.objects.get(n)
        if not o or o.type != "MESH":
            continue
        e = o.evaluated_get(dg)
        m = e.to_mesh()
        k = len(vs)
        vs += [o.matrix_world @ v.co for v in m.vertices]
        ps += [tuple(i + k for i in p.vertices) for p in m.polygons]
        e.to_mesh_clear()
    t = BVHTree.FromPolygons(vs, ps) if ps else None

    def gz(x, y):
        if t:
            h = t.ray_cast(Vector((x, y, 0.95)), Vector((0, 0, 1)), 1.0)
            if h[0] is not None:
                return h[0].z
        return 1.20 - 0.35 * max(0.0, y - 0.25) ** 1.2 - 0.04 * x * x
    return gz


def seat_prof(w, b, d):
    half = [(0.0, 0.0), (w * 0.45, 0.002), (w * 0.58, b * 0.18), (w * 0.70, b * 0.62), (w * 0.80, b * 0.93),
            (w * 0.88, b), (w * 0.95, b * 0.86), (w, b * 0.45), (w + 0.006, -d * 0.25), (w - 0.006, -d * 0.80),
            (w - 0.05, -d), (w * 0.5, -d * 1.05), (0.0, -d * 1.07)]
    return half + [(-x, t) for (x, t) in reversed(half[1:-1])]


SEAT_N = 24


def seat_mat(i, grey, cushion=False):
    e = i if i < SEAT_N // 2 else SEAT_N - 1 - i
    if e in (0, 1):
        return 0
    if e in (2, 3, 4):
        return 2 if grey else 0
    if e in (5, 6):
        return 2 if cushion else 0
    return 1


def crease_rings(bm, rings, idx, val=1.0, caps=0.0):
    cl = bm.edges.layers.float.get("crease_edge") or bm.edges.layers.float.new("crease_edge")
    n = len(rings[0])
    for k in range(len(rings) - 1):
        for i in idx:
            e = bm.edges.get((rings[k][i % n], rings[k + 1][i % n]))
            if e:
                e[cl] = val
    if caps:
        for r in (rings[0], rings[-1]):
            for i in range(n):
                e = bm.edges.get((r[i], r[(i + 1) % n]))
                if e:
                    e[cl] = caps


def crease_ring(bm, ring, val):
    cl = bm.edges.layers.float.get("crease_edge") or bm.edges.layers.float.new("crease_edge")
    n = len(ring)
    for i in range(n):
        e = bm.edges.get((ring[i], ring[(i + 1) % n]))
        if e:
            e[cl] = val


def subsurf(bm, levels=1):
    me = bpy.data.meshes.new("_cab_tmp")
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new("_cab_tmp", me)
    bpy.context.scene.collection.objects.link(o)
    m = o.modifiers.new("ss", "SUBSURF")
    m.levels = levels
    m.render_levels = levels
    try:
        m.boundary_smooth = "PRESERVE_CORNERS"
    except Exception:
        pass
    dg = bpy.context.evaluated_depsgraph_get()
    me2 = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
    out = bmesh.new()
    out.from_mesh(me2)
    bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.meshes.remove(me)
    bpy.data.meshes.remove(me2)
    cl = out.edges.layers.float.get("crease_edge")
    if cl:
        out.edges.layers.float.remove(cl)
    return out


def build_seat(name, xs):
    bm = bmesh.new()
    r = math.radians(RECLINE)
    a = math.radians(CUSH)
    p0 = Vector((xs, SEAT_Y, SEAT_Z))
    ex = Vector((1, 0, 0))
    ub = Vector((0, -math.sin(r), math.cos(r)))
    nb = Vector((0, math.cos(r), math.sin(r)))
    uc = Vector((0, math.cos(a), math.sin(a)))
    nc = Vector((0, -math.sin(a), math.cos(a)))

    def lum(s):
        return 0.022 * math.exp(-((s - 0.2) / 0.14) ** 2)

    def bp(s, x, t):
        return p0 + ex * x + ub * s + nb * (t + lum(s))

    ck = [7, 9, SEAT_N - 7, SEAT_N - 9]
    secs = [[bp(s, x, t) for x, t in seat_prof(w, b, d)] for (s, w, b, d) in BACK]
    rings = loft(bm, secs, mi=lambda k, i: seat_mat(i, BACK[k][0] < 0.45), caps=(1, 1))
    crease_rings(bm, rings, ck, 1.0, caps=1.0)
    crease_rings(bm, rings, [5, SEAT_N - 5], 0.6)
    for k, (s_, w_, b_, d_) in enumerate(BACK):
        if s_ in (0.545, 0.64):
            crease_ring(bm, rings[k], 0.6)

    secs = [[p0 + ex * x + uc * c + nc * t for x, t in seat_prof(w, b, d)] for (c, w, b, d) in CUSHION]
    rings = loft(bm, secs, mi=lambda k, i: seat_mat(i, True, True), caps=(1, 1))
    crease_rings(bm, rings, ck, 1.0, caps=0.9)
    crease_rings(bm, rings, [5, SEAT_N - 5], 0.6)

    hr = [(0.0, 0.066), (0.07, 0.066), (0.104, 0.050), (0.114, 0.016), (0.100, -0.012), (0.0, -0.014), (-0.100, -0.012), (-0.114, 0.016), (-0.104, 0.050), (-0.07, 0.066)]
    st = [(0.618, 0.66), (0.636, 0.88), (0.72, 1.0), (0.77, 0.95), (0.796, 0.68), (0.806, 0.42)]
    secs = [[bp(s, x * k, t * (1.0 if j < 5 else 0.85)) for x, t in hr] for j, (s, k) in enumerate(st)]
    rings = loft(bm, secs, mi=lambda k, i: 1, caps=(1, 1))
    crease_rings(bm, rings, [2, 3, 7, 8], 0.7, caps=0.8)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm = subsurf(bm, 1)

    bd = [(0.548, 0.066), (0.615, 0.084)]
    q = [bp(bd[0][0], -bd[0][1], 0.003), bp(bd[0][0], bd[0][1], 0.003), bp(bd[1][0], bd[1][1], 0.003), bp(bd[1][0], -bd[1][1], 0.003)]
    qb = [v - nb * 0.012 for v in q]
    loft(bm, [qb, q], mi=lambda k, i: 3, caps=(3, 3))
    q = [bp(0.578, -0.038, 0.0045), bp(0.578, 0.038, 0.0045), bp(0.585, 0.038, 0.0045), bp(0.585, -0.038, 0.0045)]
    ring_loop(bm, [bm.verts.new(v) for v in q], 4)

    clamp_floor(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, ["seat_white", "leather_white", "seat_grey", "trim_black", "ambient_red"], angle=40)


def dash_sec(x):
    ax = abs(x)
    yb = 1.50 if ax <= 0.47 else 1.30
    s = [(DASH_R, DASH_TOP), (yb, DASH_TOP), (yb, DASH_TOP - 0.02), (1.00, 0.715), (0.62, 0.635), (0.50, 0.625),
         (0.47, 0.648), (0.50, 0.672), (0.505, 0.700), (0.455, 0.712), (DASH_R - 0.01, DASH_TOP - 0.023)]
    if -0.47 <= x <= -0.33:
        s[0] = (0.535, DASH_TOP)
        s[3] = (1.00, 0.50)
        s[4] = (0.60, 0.48)
        s[5] = (0.56, 0.50)
        s[6] = (0.555, 0.53)
        s[7] = (0.57, 0.56)
        s[8] = (0.575, 0.68)
        s[9] = (0.55, 0.712)
        s[10] = (0.53, 0.745)
    if ax > 0.5:
        s[5] = (0.47, 0.622)
        s[6] = (0.425, 0.646)
    if ax >= 0.84:
        s[1] = (1.02, DASH_TOP)
        s[2] = (1.02, DASH_TOP - 0.02)
        s[3] = (0.95, 0.715)
        f = (ax - 0.84) / 0.03
        s = [(y + 0.03 * f, z - (z - 0.69) * 0.25 * f) for y, z in s]
    return s


def build_dash():
    bm = bmesh.new()
    xs = [-0.87, -0.84, -0.52, -0.48, -0.47, -0.33, -0.32, 0.48, 0.52, 0.84, 0.87]
    mats = [0, 0, 2, 2, 1, 1, 2, 2, 0, 0, 1]
    loft(bm, [[(x, y, z) for y, z in dash_sec(x)] for x in xs], mi=lambda k, i: 1 if k in (3, 5) and i in (6, 7, 8, 9, 10) else (2 if k == 4 and i in (8, 9, 10) else mats[i]), caps=(0, 0))

    hub = Vector(HUB)
    d = Vector((0, math.cos(math.radians(COL)), -math.sin(math.radians(COL))))
    up = Vector((0, math.sin(math.radians(COL)), math.cos(math.radians(COL))))
    ex = Vector((1, 0, 0))
    prof = [(0.07, 0.034), (0.10, 0.046), (0.20, 0.046), (0.215, 0.040), (0.30, 0.040), (0.31, 0.044), (0.52, 0.044)]
    n = 16
    rings = []
    for t, rr in prof:
        rings.append([hub + d * t + (ex * math.cos(2 * math.pi * i / n) + up * math.sin(2 * math.pi * i / n)) * rr for i in range(n)])
    loft(bm, rings, mi=lambda k, i: 3 if k in (1, 3) else 2, caps=(2, 2))

    c0 = hub + d * 0.415
    fr = []
    for (u, v) in ((-0.085, -0.075), (0.085, -0.075), (0.085, 0.10), (-0.085, 0.10)):
        fr.append(c0 + ex * u + up * v)
    inner = [c0 + (p - c0) * 0.8 for p in fr]
    loft(bm, [inner, fr, [p + d * 0.03 for p in fr], [p + d * 0.03 for p in inner]], mi=lambda k, i: 1, caps=(None, None))
    wing = [(0.452, -0.86), (0.372, -0.86), (0.362, -0.70), (0.418, -0.535), (0.452, -0.525)]
    prism(bm, [(x, y) for y, x in wing], "z", 0.716, 0.754, mi=0, side=[1, 1, 1, 1, 0])
    box(bm, (-0.82, 0.392, 0.700), (-0.62, 0.452, 0.716), 3)
    box(bm, (-0.825, 0.389, 0.6985), (-0.615, 0.393, 0.7175), 4)
    for sx in (-1, 1):
        box(bm, (min(sx * 0.60, sx * 0.84), 0.441, 0.716), (max(sx * 0.60, sx * 0.84), 0.462, 0.737), 3)
        box(bm, (min(sx * 0.60, sx * 0.84), 0.438, 0.7145), (max(sx * 0.60, sx * 0.84), 0.452, 0.717), 4)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj("dash", bm, ["cabin_suede", "carbon", "trim_black", "gloss_black", "aluminium"], angle=30)


def build_screen():
    bm = bmesh.new()
    c = Vector(SCR_C)
    t = math.radians(SCR_TILT)
    ux = Vector((1, 0, 0))
    uz = Vector((0, math.sin(t), math.cos(t)))
    nrm = Vector((0, -math.cos(t), math.sin(t)))
    hw, hh = SCR_W / 2, SCR_H / 2
    face = [bm.verts.new(c + ux * sx * hw + uz * sz * hh) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    f = bm.faces.new(face)
    f.material_index = 0
    uv = bm.loops.layers.uv.verify()
    for l, (u, v) in zip(f.loops, ((0, 0), (1, 0), (1, 1), (0, 1))):
        l[uv].uv = (u, v)
    b = 0.008
    outer = [bm.verts.new(c + ux * sx * (hw + b) + uz * sz * (hh + b) + nrm * 0.002) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    for k in range(4):
        bm.faces.new((face[k], face[(k + 1) % 4], outer[(k + 1) % 4], outer[k])).material_index = 1
    back = [bm.verts.new(c + ux * sx * (hw + b - 0.004) + uz * sz * (hh + b - 0.004) - nrm * 0.016) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    for k in range(4):
        bm.faces.new((outer[k], outer[(k + 1) % 4], back[(k + 1) % 4], back[k])).material_index = 1
    bm.faces.new(back[::-1]).material_index = 1
    m0 = c - nrm * 0.016 - uz * 0.02
    sq = [(-0.05, -0.04), (0.05, -0.04), (0.05, 0.04), (-0.05, 0.04)]
    r0 = [m0 + ux * u + uz * v for u, v in sq]
    r1 = [p + Vector((0, 0.05, 0)) for p in r0]
    loft(bm, [r0, r1], mi=lambda k, i: 1, caps=(None, 1))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for fc in bm.faces:
        if fc.material_index == 0 and fc.normal.dot(nrm) < 0:
            fc.normal_flip()
    return new_obj("screen", bm, ["screen", "gloss_black"], smooth=False)


def rim_path():
    top, bot, hw = 0.112, -0.122, 0.150
    corners = [((hw, top), 0.050, 0), ((-hw, top), 0.050, 90), ((-hw, bot), 0.085, 180), ((hw, bot), 0.085, 270)]
    pts = []
    for (cx, cz), r, a0 in corners:
        ox = cx - math.copysign(r, cx)
        oz = cz - math.copysign(r, cz)
        for k in range(7):
            a = math.radians(a0 + 90 * k / 6)
            pts.append((ox + r * math.cos(a), oz + r * math.sin(a)))
        if a0 in (0, 180):
            pts.append((0.0, cz))
        else:
            for f in ((0.3, 0.6) if a0 == 90 else (0.6, 0.3)):
                sx = -1 if a0 == 90 else 1
                z = top - 0.05 - (top - 0.05 - bot - 0.085) * f
                pts.append((sx * (hw + 0.010 * math.sin(math.pi * f)), z))
    return pts


def build_yoke():
    bm = bmesh.new()
    path = rim_path()
    n = len(path)
    sec_shape = [(1.0, 0.0), (0.8, 0.75), (0.2, 1.0), (-0.6, 0.85), (-1.0, 0.0), (-0.6, -0.85), (0.2, -1.0), (0.8, -0.75)]
    secs = []
    for k in range(n):
        x, z = path[k]
        xa, za = path[k - 1]
        xb, zb = path[(k + 1) % n]
        tx, tz = xb - xa, zb - za
        L = math.hypot(tx, tz)
        ox, oz = tz / L, -tx / L
        if ox * x + oz * z < 0:
            ox, oz = -ox, -oz
        g = min(1.0, max(0.0, (abs(x) - 0.07) / 0.06))
        rw = 0.014 + 0.011 * g
        ry = 0.020 + 0.014 * g
        secs.append([Vector((x + ox * rr * rw, aa * ry, z + oz * rr * rw)) for rr, aa in sec_shape])

    def rim_mat(k, i):
        x, z = path[k]
        if z > 0.08 and abs(x) < 0.085:
            return 1
        if z < -0.10 and abs(x) < 0.05:
            return 1
        return 0 if i in (7, 0, 1, 6) else 1
    rings = loft(bm, secs, mi=rim_mat, caps=(None, None))
    m = len(rings[0])
    for i in range(m):
        j = (i + 1) % m
        bm.faces.new((rings[-1][i], rings[-1][j], rings[0][j], rings[0][i])).material_index = rim_mat(n - 1, i)
    crease_rings(bm, rings + [rings[0]], [2, 6], 0.6)

    pad = [(-0.052, 0.060), (0.052, 0.060), (0.068, 0.030), (0.062, -0.026), (0.030, -0.066), (-0.030, -0.066), (-0.062, -0.026), (-0.068, 0.030)]
    r0 = [Vector((x * 1.04, 0.035, z * 1.04)) for x, z in pad]
    r1 = [Vector((x, -0.048, z)) for x, z in pad]
    r2 = [Vector((x * 0.90, -0.062, z * 0.90)) for x, z in pad]
    rings = loft(bm, [r0, r1, r2], mi=lambda k, i: 1, caps=(1, 1))
    crease_rings(bm, rings, range(8), 1.0, caps=0.9)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm = subsurf(bm, 1)
    lathe(bm, [(0.03, 0.058), (0.085, 0.055)], segs=16, axis="y", mat_index=1, cap=True)

    for sx in (-1, 1):
        prism(bm, [(-0.012, -0.002), (0.024, -0.002), (0.024, 0.036), (-0.012, 0.036)], "x", sx * 0.07, sx * 0.14, mi=1)
        prism(bm, [(-0.006, -0.072), (0.018, -0.072), (0.018, -0.052), (-0.006, -0.052)], "x", sx * 0.05, sx * 0.136, mi=1)
        pl = [(0.072, 0.040), (0.118, 0.040), (0.128, 0.082), (0.090, 0.082)]
        prism(bm, [(sx * u, v) for u, v in pl], "y", 0.026, 0.034, mi=2)
        pl = [(0.08, -0.020), (0.125, -0.020), (0.115, -0.068), (0.085, -0.052)]
        prism(bm, [(sx * u, v) for u, v in pl], "y", 0.026, 0.034, mi=2)
        prism(bm, [(sx * 0.094, 0.004), (sx * 0.12, 0.004), (sx * 0.12, 0.028), (sx * 0.094, 0.028)], "y", -0.017, -0.011, mi=2)
        q = [Vector((sx * u, -0.0205, v)) for u, v in ((0.088, 0.044), (0.128, 0.044), (0.128, 0.074), (0.088, 0.074))]
        ring_loop(bm, [bm.verts.new(v) for v in (q if sx > 0 else q[::-1])], 3)
        prism(bm, [(sx * 0.084, 0.040), (sx * 0.132, 0.040), (sx * 0.132, 0.078), (sx * 0.084, 0.078)], "y", -0.020, 0.0, mi=1)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0002)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj("steering_wheel", bm, ["yoke_suede", "trim_black", "titanium", "glass_dark"], angle=35)
    o.location = HUB
    o.rotation_euler = (math.radians(-COL), 0, 0)
    return o


def pedal(bm, x, w, h, ribs=3):
    t = math.radians(28)
    base = Vector((x, 0.905, FLOOR + 0.012))
    up = Vector((0, -math.sin(t), math.cos(t)))
    nrm = Vector((0, -math.cos(t), -math.sin(t)))
    ex = Vector((1, 0, 0))
    q = [base + ex * u + up * v for u, v in ((-w / 2, 0), (w / 2, 0), (w / 2, h), (-w / 2, h))]
    q2 = [p - nrm * 0.014 for p in q]
    loft(bm, [q2, q], mi=lambda k, i: 1, caps=(1, 1))
    for r in range(ribs):
        u0 = -w / 2 + 0.008 + r * (w - 0.016) / ribs
        u1 = u0 + (w - 0.016) / ribs * 0.55
        q = [base + ex * u + up * v + nrm * 0.0005 for u, v in ((u0, 0.02), (u1, 0.02), (u1, h - 0.02), (u0, h - 0.02))]
        q2 = [p + nrm * 0.006 for p in q]
        loft(bm, [q, q2], mi=lambda k, i: 5, caps=(None, 5))
    loft(bm, [[base + ex * u + Vector((0, 0.03, 0)) * v for u, v in ((-0.02, -0.4), (0.02, -0.4), (0.02, 0.4), (-0.02, 0.4))],
              [base + ex * u + Vector((0, 0.03, 0)) * v + Vector((0, 0, 0.03)) for u, v in ((-0.02, -0.4), (0.02, -0.4), (0.02, 0.4), (-0.02, 0.4))]],
         mi=lambda k, i: 1, caps=(1, 1))


def build_tub():
    bm = bmesh.new()
    C, TB, LW, GR, SU, AL, GB, RD = range(8)
    box(bm, (-0.955, STEP_Y, FLOOR - 0.008), (0.955, 0.91, FLOOR), C)
    box(bm, (-0.495, 0.90, FLOOR - 0.008), (0.495, 1.0, FLOOR), C)
    prism(bm, [(-0.82, 0.327), (STEP_Y - 0.005, 0.327), (STEP_Y - 0.005, FLOOR - 0.006), (STEP_Y + 0.005, FLOOR - 0.006), (STEP_Y + 0.005, STEP_Z), (-0.82, STEP_Z)], "x", -0.955, 0.955, mi=C)
    prism(bm, [(-0.82, 0.33), (BULK_Y, 0.33), (BULK_Y, 0.80), (-0.82, 0.815)], "x", -0.95, 0.95, mi=C)
    for sx in (-1, 1):
        prism(bm, [(sx * 0.875, FLOOR - 0.004), (sx * 0.965, FLOOR - 0.004), (sx * 0.965, 0.272), (sx * 0.875, 0.272)][::sx], "y", STEP_Y, 0.93, mi=C)
        prism(bm, [(sx * 0.50, FLOOR - 0.004), (sx * 0.95, FLOOR - 0.004), (sx * 0.95, 0.70), (sx * 0.50, 0.70)][::sx], "y", 0.895, 0.91, mi=TB)
        prism(bm, [(0.90, FLOOR - 0.004), (1.135, FLOOR - 0.004), (1.135, 0.715), (0.90, 0.70)], "x", sx * 0.488, sx * 0.497, mi=TB)
    prism(bm, [(0.995, FLOOR - 0.008), (1.015, FLOOR - 0.008), (1.145, 0.72), (1.125, 0.72)], "x", -0.49, 0.49, mi=TB)

    secs = []
    for y, zt, zb in ((BULK_Y + 0.002, 0.46, STEP_Z - 0.002), (STEP_Y - 0.006, 0.46, STEP_Z - 0.002), (STEP_Y - 0.004, 0.46, FLOOR - 0.004), (0.30, 0.46, FLOOR - 0.004), (0.52, 0.60, FLOOR - 0.004), (0.64, 0.63, FLOOR - 0.004)):
        secs.append([(-0.12, y, zb), (0.12, y, zb), (0.12, y, zt - 0.03), (0.10, y, zt), (-0.10, y, zt), (-0.12, y, zt - 0.03)])
    loft(bm, secs, mi=lambda k, i: TB if i in (3,) or k == 4 else C, caps=(C, C))
    secs = []
    for y, zt in ((-0.66, 0.565), (-0.05, 0.565), (0.03, 0.50)):
        secs.append([(-0.126, y, 0.455), (0.126, y, 0.455), (0.126, y, zt - 0.03), (0.104, y, zt), (-0.104, y, zt), (-0.126, y, zt - 0.03)])
    loft(bm, secs, mi=lambda k, i: GR if i in (1, 5) else LW, caps=(LW, LW))
    for sx in (-1, 1):
        prism(bm, [(-0.30, 0.488), (-0.27, 0.488), (-0.27, 0.502), (-0.30, 0.502)], "x", sx * 0.126, sx * 0.1275, mi=RD)
    box(bm, (-0.085, 0.06, 0.459), (0.085, 0.28, 0.4635), GB)

    a0 = Vector((0.0, 0.03, 0.465))
    a1 = Vector((0.0, 0.405, 0.575))
    d = (a1 - a0).normalized()
    ex = Vector((1, 0, 0))
    nz = d.cross(ex) * -1
    if nz.z < 0:
        nz = -nz
    sec = [(-0.075, -0.02), (0.075, -0.02), (0.075, 0.012), (0.062, 0.02), (-0.062, 0.02), (-0.075, 0.012)]
    r0 = [a0 + ex * u + nz * v for u, v in sec]
    r1 = [a1 + ex * u + nz * v for u, v in sec]
    loft(bm, [r0, r1], mi=lambda k, i: TB if i in (3,) else GB, caps=(GB, GB))
    q = [a0 + d * 0.03 + ex * -0.055 + nz * 0.0205, a0 + d * 0.03 + ex * 0.055 + nz * 0.0205, a1 - d * 0.03 + ex * 0.055 + nz * 0.0205, a1 - d * 0.03 + ex * -0.055 + nz * 0.0205]
    ring_loop(bm, [bm.verts.new(v) for v in q], SU)

    for x, w, h in ((-0.625, 0.09, 0.15), (-0.465, 0.085, 0.20), (-0.32, 0.06, 0.22)):
        pedal(bm, x, w, h)

    gz = glass_probe()
    secs = []
    for k in range(13):
        y = -0.56 + k * 0.08
        z = min(gz(-0.075, y), gz(0.0, y), gz(0.075, y))
        secs.append([(-0.06, y, z - 0.034), (0.06, y, z - 0.034), (0.075, y, z - 0.014), (-0.075, y, z - 0.014)])
    loft(bm, secs, mi=lambda k, i: SU, caps=(SU, SU))
    for y0, y1 in ((0.30, 0.42), (-0.63, -0.53)):
        secs = []
        for k in range(13):
            x = -0.46 + k * 0.92 / 12
            za = gz(x, y0)
            zb = gz(x, y1)
            secs.append([(x, y0 + 0.01, za - 0.036), (x, y1 - 0.01, zb - 0.036), (x, y1, zb - 0.014), (x, y0, za - 0.014)])
        loft(bm, secs, mi=lambda k, i: SU, caps=(SU, SU))
    zh = gz(0.0, 0.40)
    prism(bm, [(0.37, zh - 0.02), (0.40, zh - 0.02), (0.385, 1.125), (0.36, 1.125)], "x", -0.02, 0.02, mi=GB)
    prism(bm, [(0.345, 1.085), (0.375, 1.085), (0.375, 1.13), (0.345, 1.13)], "x", -0.095, 0.095, mi=GB)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj("interior", bm, ["carbon", "trim_black", "leather_white", "seat_grey", "cabin_suede", "aluminium", "gloss_black", "ambient_red"], angle=30)


def door_probe(sx):
    tag = "l" if sx < 0 else "r"
    dg = bpy.context.evaluated_depsgraph_get()
    vs, ps = [], []
    for n in ("door_" + tag, "glass_door_" + tag):
        o = bpy.data.objects.get(n)
        if not o or o.type != "MESH":
            continue
        e = o.evaluated_get(dg)
        m = e.to_mesh()
        k = len(vs)
        vs += [o.matrix_world @ v.co for v in m.vertices]
        ps += [tuple(i + k for i in p.vertices) for p in m.polygons]
        e.to_mesh_clear()
    t = BVHTree.FromPolygons(vs, ps) if ps else None

    def dx(y, z):
        if t:
            h = t.ray_cast(Vector((sx * 0.5, y, z)), Vector((sx, 0, 0)), 1.0)
            if h[0] is not None:
                return abs(h[0].x)
        return 0.975
    return dx


CARD = [
    (-0.29, 0.47, 0.77, None, 1.0),
    (-0.21, 0.37, 0.785, (0.445, 0.600), 1.0),
    (-0.10, 0.36, 0.785, (0.435, 0.605), 1.0),
    (0.20, 0.36, 0.78, (0.435, 0.605), 1.0),
    (0.42, 0.345, 0.765, (0.455, 0.585), 0.8),
    (0.58, 0.34, 0.735, (0.49, 0.545), 0.45),
    (0.68, 0.35, 0.715, None, 0.35),
    (0.745, 0.42, 0.67, None, 0.3),
]


def card_prof(zb, zt, pk):
    za0 = zt - 0.115
    za1 = zt - 0.035
    if pk is None:
        m = (za0 + zb) / 2 - 0.02
        pk = (m - 0.002, m + 0.002)
    p0, p1 = pk
    return [(zb, 0.0), (zb, 0.016), (p0 - 0.012, 0.022), (p0, 0.026), (p0 + 0.006, 0.010), (p1 - 0.006, 0.010),
            (p1, 0.029), (p1 + 0.009, 0.031), (p1 + 0.016, 0.036), (za0, 0.040), (za0 + 0.028, 0.062), (za1, 0.058), (zt, 0.024), (zt, 0.0)]


def build_door_card(name, sx):
    bm = bmesh.new()
    dx = door_probe(sx)
    secs = []
    for y, zb, zt, pk, ds in CARD:
        xb = dx(y, zb) - 0.008
        xt = dx(y, zt) - 0.008
        xm = dx(y, (zb + zt) / 2) - 0.008
        sec = []
        for z, dep in card_prof(zb, zt, pk):
            f = (z - zb) / (zt - zb)
            xback = min(xb + (xt - xb) * f, xm if 0.2 < f < 0.8 else 9.0)
            sec.append((sx * (xback - dep * ds), y, z))
        secs.append(sec)
    mats = [0, 0, 0, 1, 1, 1, 2, 0, 0, 0, 0, 0, 0, 0]
    loft(bm, secs, mi=lambda k, i: mats[i], caps=(0, 0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, ["cabin_grey", "trim_black", "ambient_red"], angle=30)


def build_cabin():
    wipe(["interior", "steering_wheel", "screen", "seat_l", "seat_r", "dash", "door_card_l", "door_card_r"])
    build_tub()
    build_seat("seat_l", SEAT_X[0])
    build_seat("seat_r", SEAT_X[1])
    build_dash()
    build_yoke()
    build_screen()
    build_door_card("door_card_l", -1)
    build_door_card("door_card_r", 1)
    return EYE
