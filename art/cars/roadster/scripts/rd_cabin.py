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
BULK_Z = 0.80
DX = -0.42
SEAT_X = (-0.42, 0.42)
SEAT_Y = -0.42
SEAT_Z = 0.31
RECLINE = 20.0
CUSH = 9.0
HUB = (DX, 0.19, 0.71)
COL = 8.0                       # the column runs close to level, and the yoke stands close to upright on it
SCR_C = (0.0, 0.405, 0.695)
SCR_W = 0.372
SCR_H = 0.232
SCR_TILT = 14.0
DASH_R = 0.47
DASH_TOP = 0.772
DASH_X = 0.905
# the steering column: the housing runs from the back of the yoke into a slight cut-out in the dash
# top. The cut-out is a trapezoid in plan, narrowing as it goes into the dash.
COL_R = 0.060                   # the drum behind the hub, and the cylinder that runs into the dash
NOTCH_W2 = 0.135                # the slot's width at its inner end, where it barely clears the column
NOTCH_FO, NOTCH_FI = 0.034, 0.080   # how far each wall flares out by the dash edge: door side, centre side
NOTCH_D = 0.165                 # how far the slot reaches into the dash
NOTCH_RC, NOTCH_RF = 0.035, 0.025   # radius of its inner corners, and of the fillets where it meets the dash edge
NOTCH_BZ = 0.015                # width of the carbon lip round it
EYE = (DX, -0.4974, 0.9932)
HOOP_Y = -0.63
PART_T = 0.004                  # thickness of the glass partition and of the fixed roof ahead of it
CANOPY_SIDE = 0.035             # the fixed roof runs this far past the trunk lid's side edges, into the cant rails
HEAD_Y = 0.335
A_SLIM_Y = 0.44
DP_W, DP_D, DP_BACK = 0.108, 0.064, 0.034
# the camera housing at the top of the windscreen: where its rear end sits ahead of the header's centre line, its
# length along the glass, its depth at the rear, its half width at the rear and at the front, the plate's half
# width and half height, how far the plate sits toward the driver and how it is turned and tipped (degrees)
CAM_Y, CAM_L, CAM_T, CAM_W0, CAM_W1 = 0.080, 0.44, 0.135, 0.080, 0.120
CAM_PW, CAM_PH, CAM_OFF, CAM_YAW, CAM_TILT = 0.105, 0.029, -0.022, 8.0, 7.0

CABIN = ["interior", "steering_wheel", "screen", "seat_l", "seat_r", "dash", "door_card_l", "door_card_r"]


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


def strip(bm, secs, mi=0):
    rings = [[bm.verts.new(Vector(p)) for p in s] for s in secs]
    n = len(secs[0])
    for k in range(len(rings) - 1):
        for i in range(n - 1):
            f = bm.faces.new((rings[k][i], rings[k][i + 1], rings[k + 1][i + 1], rings[k + 1][i]))
            f.material_index = mi(k, i) if callable(mi) else mi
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


def quad(bm, pts, mi=0):
    return ring_loop(bm, [bm.verts.new(Vector(p)) for p in pts], mi)


def bevel(bm, off=0.006, segs=2, ang=25.0, profile=0.6):
    bm.normal_update()
    es = [e for e in bm.edges if len(e.link_faces) == 2 and e.calc_face_angle(0.0) > math.radians(ang)]
    if es:
        bmesh.ops.bevel(bm, geom=es, offset=off, segments=segs, profile=profile, affect="EDGES", material=-1, clamp_overlap=True)
    return bm


def merge(dst, src):
    me = bpy.data.meshes.new("_cab_merge")
    src.to_mesh(me)
    src.free()
    dst.from_mesh(me)
    bpy.data.meshes.remove(me)


def part(dst, fn, off=0.006, segs=2, ang=25.0):
    bm = bmesh.new()
    fn(bm)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.00005)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if off:
        bevel(bm, off, segs, ang)
    merge(dst, bm)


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


def soft(dst, fn, levels=1):
    bm = bmesh.new()
    fn(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    merge(dst, subsurf(bm, levels))


def clamp_floor(bm, z=FLOOR + 0.002):
    for v in bm.verts:
        if v.co.z < z:
            v.co.z = z


class Probe:
    SHELL = ("body", "glass", "door_l", "door_r", "glass_door_l", "glass_door_r", "trunk", "glass_trunk", "body_under", "drive_unit")

    def __init__(self):
        dg = bpy.context.evaluated_depsgraph_get()
        vs, ps, self.kind = [], [], []
        gv, gp, ep = [], [], []
        for n in self.SHELL:
            o = bpy.data.objects.get(n)
            if not o or o.type != "MESH":
                continue
            e = o.evaluated_get(dg)
            m = e.to_mesh()
            k = len(vs)
            w = [o.matrix_world @ v.co for v in m.vertices]
            vs += w
            for p in m.polygons:
                g = bool(m.materials) and m.materials[p.material_index].name.startswith("glass")
                ps.append(tuple(i + k for i in p.vertices))
                self.kind.append("G" if g else "B")
                if g:
                    gp.append(tuple(i + k for i in p.vertices))
                if n not in ("body_under", "drive_unit"):
                    ep.append(tuple(i + k for i in p.vertices))
            e.to_mesh_clear()
        self.all = BVHTree.FromPolygons(vs, ps) if ps else None
        self.glass = BVHTree.FromPolygons(vs, gp) if gp else None
        self.ext = BVHTree.FromPolygons(vs, ep) if ep else None

    def tuck(self, bm, clear=0.007, zmin=0.62):
        """Pull any vertex that sits on or outside the outer skin back inside it."""
        if not self.ext:
            return 0
        n = 0
        for v in bm.verts:
            if v.co.z < zmin:
                continue
            loc, nor, idx, dist = self.ext.find_nearest(v.co, 0.16)
            if loc is None:
                continue
            out = loc - Vector((0.0, v.co.y, 0.70))
            if out.length < 1e-6:
                continue
            out.normalize()
            d = (v.co - loc).dot(out)
            if d > -clear:
                v.co -= out * (d + clear)
                n += 1
        return n

    def cast(self, o, d, dist=3.0):
        if not self.all:
            return None, None, None
        h = self.all.ray_cast(Vector(o), Vector(d).normalized(), dist)
        if h[0] is None:
            return None, None, None
        return h[0], h[1], self.kind[h[2]]

    def gz(self, x, y):
        if self.glass:
            h = self.glass.ray_cast(Vector((x, y, 0.80)), Vector((0, 0, 1)), 1.0)
            if h[0] is not None:
                return h[0].z
        return 1.20 - 0.35 * max(0.0, y - 0.25) ** 1.2 - 0.04 * x * x

    def gn(self, x, y):
        if self.glass:
            h = self.glass.ray_cast(Vector((x, y, 0.80)), Vector((0, 0, 1)), 1.0)
            if h[0] is not None:
                n = h[1].normalized()
                return -n if n.z > 0 else n
        return Vector((0, 0, -1))

    def side(self, sx, y, z):
        p, n, k = self.cast((sx * 0.45, y, z), (sx, 0, 0), 1.2)
        return abs(p.x) if p is not None else 0.975

    def rail(self, y, z0=0.80):
        o = Vector((0.0, y, z0))
        hits = []
        for k in range(0, 172):
            a = math.radians(88.0 - 0.5 * k)
            p, n, kind = self.cast(o, (math.cos(a), 0.0, math.sin(a)))
            hits.append((p, n, kind))
        i = 0
        while i < len(hits) and hits[i][2] != "G":
            i += 1
        while i < len(hits) and hits[i][2] == "G":
            i += 1
        if i >= len(hits) or hits[i][0] is None:
            return None
        a = i
        while i < len(hits) and hits[i][2] == "B" and hits[i][0] is not None and (hits[i][0] - hits[a][0]).length < 0.13:
            i += 1
        b = max(a, i - 1)
        pa, pb = hits[a][0], hits[b][0]
        mid = hits[(a + b) // 2]
        c = (pa + pb) / 2
        n = mid[1].normalized()
        if n.dot(Vector((0.0, y, 0.75)) - c) < 0:
            n = -n
        return c, n, (pa - pb).length


def frames(pts, nrm):
    out = []
    n = len(pts)
    for k in range(n):
        t = (Vector(pts[min(k + 1, n - 1)]) - Vector(pts[max(k - 1, 0)])).normalized()
        nn = Vector(nrm[k]) - t * Vector(nrm[k]).dot(t)
        nn.normalize()
        out.append((Vector(pts[k]), t, nn, t.cross(nn).normalized()))
    return out


def beam_prof(w, d, embed=0.012, r=None):
    r = r if r is not None else min(w, d) * 0.32
    h = w / 2
    return [(-h, -embed), (-h, d - r), (-h + r * 0.3, d - r * 0.3), (-h + r, d), (h - r, d), (h - r * 0.3, d - r * 0.3), (h, d - r), (h, -embed)]


def beam_round(w, d, embed=0.012, n=10, e=0.62):
    """A soft pressing: flat-ish face, fully rounded shoulders, no hard edge anywhere."""
    h = w / 2
    out = [(-h, -embed)]
    for k in range(n + 1):
        a = math.pi * k / n
        ca, sa = math.cos(a), math.sin(a)
        out.append((-h * math.copysign(abs(ca) ** e, ca), d * sa ** e))
    out.append((h, -embed))
    return out


def refine(vals):
    """Doubles the samples along a path with a four-point curve, so a beam bends instead of kinking."""
    n = len(vals)
    out = []
    for k in range(n - 1):
        a, b = vals[max(k - 1, 0)], vals[min(k + 2, n - 1)]
        out.append(vals[k])
        out.append((vals[k] * 9 + vals[k + 1] * 9 - a - b) / 16)
    out.append(vals[-1])
    return out


def beam(bm, pts, nrm, w, d, mi=0, embed=-0.004, r=None, caps=(None, None), mi_fn=None, rnd=False):
    fr = frames(pts, nrm)
    secs = []
    for k, (p, t, n, u) in enumerate(fr):
        wk = w[k] if isinstance(w, (list, tuple)) else w
        dk = d[k] if isinstance(d, (list, tuple)) else d
        secs.append([p + u * a + n * b for a, b in (beam_round(wk, dk, embed) if rnd else beam_prof(wk, dk, embed, r))])
    return loft(bm, secs, mi=mi_fn or (lambda k, i: mi), caps=caps)


def resample(pts, n):
    pts = [Vector(p) for p in pts]
    L = [0.0]
    for a, b in zip(pts, pts[1:]):
        L.append(L[-1] + (b - a).length)
    out = []
    for k in range(n):
        s = L[-1] * k / (n - 1)
        i = max(j for j in range(len(L)) if L[j] <= s + 1e-9)
        i = min(i, len(pts) - 2)
        f = (s - L[i]) / max(L[i + 1] - L[i], 1e-9)
        out.append(pts[i].lerp(pts[i + 1], f))
    return out


def smooth_path(pts, it=2):
    pts = [Vector(p) for p in pts]
    for _ in range(it):
        q = [pts[0]]
        for a, b in zip(pts, pts[1:]):
            q += [a.lerp(b, 0.25), a.lerp(b, 0.75)]
        q.append(pts[-1])
        pts = q
    return pts


def round_rect(hw, hh, r, n=5):
    out = []
    for cx, cz, a0 in ((hw - r, hh - r, 0), (-hw + r, hh - r, 90), (-hw + r, -hh + r, 180), (hw - r, -hh + r, 270)):
        for k in range(n + 1):
            a = math.radians(a0 + 90 * k / n)
            out.append((cx + r * math.cos(a), cz + r * math.sin(a)))
    return out


def slab(bm, c, ux, uz, nrm, hw, hh, r, thick, mi_face=0, mi_edge=1, lip=0.0, n=5):
    c, ux, uz, nrm = Vector(c), Vector(ux), Vector(uz), Vector(nrm)
    out = round_rect(hw, hh, r, n)
    f0 = [c + ux * u + uz * v for u, v in out]
    secs = [f0]
    if lip:
        secs.append([p + nrm * lip + (p - c).normalized() * lip for p in f0])
    secs.append([p - nrm * thick for p in (secs[-1] if lip else f0)])
    rings = loft(bm, secs[::-1], mi=lambda k, i: mi_edge, caps=(mi_edge, None))
    f = bm.faces.new(rings[-1])
    f.material_index = mi_face
    return f


def tube(bm, pts, r, segs=10, mi=0, caps=True):
    pts = [Vector(p) for p in pts]
    n = len(pts)
    rings = []
    up0 = None
    for k, p in enumerate(pts):
        t = (pts[min(k + 1, n - 1)] - pts[max(k - 1, 0)]).normalized()
        if up0 is None:
            up0 = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
        u = t.cross(up0).normalized()
        v = t.cross(u).normalized()
        up0 = u.cross(t).normalized()
        rk = r[k] if isinstance(r, (list, tuple)) else r
        rings.append([bm.verts.new(p + rk * (math.cos(2 * math.pi * i / segs) * u + math.sin(2 * math.pi * i / segs) * v)) for i in range(segs)])
    for k in range(n - 1):
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i])).material_index = mi
    if caps:
        bm.faces.new(rings[0][::-1]).material_index = mi
        bm.faces.new(rings[-1]).material_index = mi
    return rings


def fillet(pts, rad, n=6):
    pts = [Vector(p) for p in pts]
    out = [pts[0]]
    for a, b, c in zip(pts, pts[1:], pts[2:]):
        d0, d1 = (a - b), (c - b)
        r = min(rad, d0.length * 0.45, d1.length * 0.45)
        p0, p1 = b + d0.normalized() * r, b + d1.normalized() * r
        for k in range(n + 1):
            t = k / n
            out.append(p0.lerp(b, t).lerp(b.lerp(p1, t), t))
    out.append(pts[-1])
    return out


# ---------------------------------------------------------------- seats

# One-piece carbon bucket: a hard shell with a proud rim, and pads set inside it. Each row is
# (distance up the back, half width, how far the side wings come forward, shell depth behind the pad).
BACK = [
    (-0.12, 0.240, 0.085, 0.095),
    (-0.02, 0.250, 0.115, 0.095),
    (0.09, 0.252, 0.140, 0.092),
    (0.20, 0.244, 0.142, 0.088),
    (0.30, 0.240, 0.128, 0.082),
    (0.38, 0.250, 0.112, 0.076),
    (0.45, 0.268, 0.098, 0.070),
    (0.51, 0.276, 0.082, 0.066),
    (0.555, 0.262, 0.060, 0.062),
    (0.595, 0.205, 0.036, 0.060),
    (0.635, 0.152, 0.022, 0.058),
    (0.72, 0.143, 0.014, 0.056),
    (0.79, 0.130, 0.008, 0.054),
    (0.835, 0.116, 0.005, 0.050),
    (0.858, 0.100, 0.004, 0.044),
]

CUSHION = [
    (-0.06, 0.240, 0.060, 0.085),
    (0.04, 0.250, 0.085, 0.090),
    (0.18, 0.256, 0.100, 0.098),
    (0.32, 0.260, 0.100, 0.106),
    (0.43, 0.260, 0.085, 0.114),
    (0.50, 0.254, 0.055, 0.120),
    (0.535, 0.240, 0.018, 0.118),
]


def seat_prof(w, b, d):
    wl = min(0.135, w * 0.56)
    half = [(0.0, 0.0), (wl * 0.5, 0.0), (wl, 0.002), (wl + 0.014, min(0.012 + b * 0.05, b * 0.7)), (w * 0.80, b * 0.80),
            (w * 0.895, b), (w * 0.950, b * 0.96), (w * 0.962, b * 0.96 + 0.007), (w, b * 0.96 + 0.005), (w + 0.004, b * 0.30),
            (w - 0.008, -d * 0.70), (w * 0.60, -d), (0.0, -d * 1.04)]
    return half + [(-x, t) for (x, t) in reversed(half[1:-1])]


SEAT_N = 24


def seat_mat(i, grey, cushion=False):
    e = i if i < SEAT_N // 2 else SEAT_N - 1 - i
    if e in (0, 1):
        return 0
    if e in (2, 3, 4, 5):
        return 2 if (grey or cushion) else 1
    return 5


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
    inb = -1.0 if xs > 0 else 1.0

    def lum(s):
        return 0.022 * math.exp(-((s - 0.2) / 0.14) ** 2)

    def bp(s, x, t):
        return p0 + ex * x + ub * s + nb * (t + lum(s))

    # hard edges: the pad meets the shell at 6, the shell's rim is 7 and 8; the centre lane has a seam at 2
    hard = [6, 7, 8, SEAT_N - 6, SEAT_N - 7, SEAT_N - 8]
    seam = [2, 3, SEAT_N - 2, SEAT_N - 3]
    secs = [[bp(s, x, t) for x, t in seat_prof(w, b, d)] for (s, w, b, d) in BACK]
    # the top closes in a low crown, so the shell's rim rolls over the pad instead of ending in a cut
    top = secs[-1]
    ct = sum(top, Vector()) / len(top)
    secs.append([ct + (q - ct) * 0.72 + ub * 0.010 for q in top])
    secs.append([ct + (q - ct) * 0.34 + ub * 0.014 for q in top])
    rings = loft(bm, secs, mi=lambda k, i: seat_mat(i, BACK[min(k, len(BACK) - 1)][0] < 0.42) if k < len(BACK) - 1 else 5, caps=(5, 5))
    crease_rings(bm, rings[:len(BACK)], hard, 1.0)
    crease_ring(bm, rings[0], 1.0)
    crease_ring(bm, rings[len(BACK) - 1], 0.6)
    crease_rings(bm, rings, seam, 0.75)
    crease_rings(bm, rings, [10, SEAT_N - 10], 0.5)

    secs = [[p0 + ex * x + uc * c + nc * t for x, t in seat_prof(w, b, d)] for (c, w, b, d) in CUSHION]
    rings = loft(bm, secs, mi=lambda k, i: seat_mat(i, True, True), caps=(5, 5))
    crease_rings(bm, rings, hard, 1.0, caps=0.9)
    crease_rings(bm, rings, seam, 0.75)

    # head pad: a faceted leather pad standing off the shell, wide at the shoulders
    hp = [(0.0, 0.626), (0.066, 0.622), (0.104, 0.640), (0.112, 0.704), (0.092, 0.790), (0.052, 0.822), (0.0, 0.826)]
    hp = hp + [(-x, s_) for x, s_ in reversed(hp[1:-1])]
    cs = sum(q[1] for q in hp) / len(hp)
    lv = [(1.0, 0.004), (1.0, 0.034), (0.90, 0.050), (0.62, 0.054)]
    rings = loft(bm, [[bp(cs + (s_ - cs) * k, x * k, t + 0.010 * max(0.0, 0.72 - s_)) for x, s_ in hp] for k, t in lv], mi=lambda k, i: 1, caps=(None, 1))
    crease_ring(bm, rings[1], 0.7)
    crease_ring(bm, rings[2], 0.55)
    for i in range(len(hp)):
        cl = bm.edges.layers.float.get("crease_edge")
        for ra, rb in zip(rings, rings[1:]):
            e = bm.edges.get((ra[i], rb[i]))
            if e and cl:
                e[cl] = 0.5

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm = subsurf(bm, 2)

    def badge(b):
        rr = round_rect(0.074, 0.030, 0.012, 3)
        c = bp(0.578, 0.0, 0.0085)
        f0 = [c + ex * u * (1.0 + 0.18 * (v + 0.03) / 0.06) + ub * v for u, v in rr]
        loft(b, [[p - nb * 0.016 for p in f0], f0], mi=lambda k, i: 3, caps=(None, 3))
        q = [bp(.569, -.061, .010), bp(.569, .061, .010), bp(.587, .061, .010), bp(.587, -.061, .010)]
        quad(b, q[::-1], 4)
    part(bm, badge, 0.0, 1)

    # The outer webbing retracts beside the unoccupied bucket. The latch
    # and its red release stay on a short stalk against the tunnel.
    def belt(b):
        x = xs - inb*.302
        top = Vector((x, HOOP_Y+.038, .985))
        guide = Vector((x, -.505, .818))
        hip = Vector((x, -.398, .470))
        anchor = Vector((x, SEAT_Y-.05, FLOOR+.07))
        path = smooth_path([top, guide, hip, anchor], 2)
        fr = frames(path, [Vector((0, 1, 0)) for _ in path])
        secs = [[p+u*du+n*dn for du,dn in ((.024,.0015),(.024,-.0015),(-.024,-.0015),(-.024,.0015))]
                for p,t,n,u in fr]
        loft(b, secs, mi=lambda k, i: 3, caps=(3,3))
        for i in (0, 3):
            tube(b, [row[i] for row in secs], .001, 4, 7)
        slab(b, top, ex, (0,0,1), (0,1,0), .037,.018,.008,.026, 3, 3, n=3)
        slab(b, top+Vector((0,.002,0)), ex, (0,0,1), (0,1,0), .026,.004,.002,.009, 6, 3, n=2)
        bk = p0+ex*inb*.264+uc*.131+nc*.114
        tube(b, [bk, Vector((bk.x, SEAT_Y-.02, FLOOR+.035))], .011, 8, 3)
        slab(b, bk, ex, uc, nc, .017,.029,.007,.064, 3, 3, n=3)
        slab(b, bk+nc*.001+ex*inb*.006, ex, uc, nc, .008,.023,.003,.008, 8, 3, n=2)
        slab(b, bk+nc*.001-ex*inb*.009, ex, uc, nc, .003,.018,.002,.008, 6, 3, n=2)
    part(bm, belt, 0.0, 1)

    # Twin seams trace the change from perforated leather to suede.
    for sx in (-1, 1):
        for line in ([bp(s, sx*(min(.135, .56*w)-.005), .002)
                      for s,w,b,d in BACK[2:10]],
                     [p0+ex*(sx*.13)+uc*c+nc*.002 for c,w,b,d in CUSHION[1:-1]]):
            seam_path = resample(smooth_path(line, 2), 53)
            tube(bm, seam_path, .00105, 5, 7)
            for a,b in zip(seam_path, seam_path[1:]):
                v = ex*(sx*.003)
                tube(bm, [a+v,a.lerp(b,.69)+v], .00055, 4, 7, caps=False)

    clamp_floor(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, ["seat_white", "leather_white", "seat_grey", "trim_black", "seat_script", "carbon", "aluminium", "thread", "release"], angle=40)


# ---------------------------------------------------------------- dash


def dash_front(ax):
    return 1.592 if ax <= 0.50 else 1.592 - (ax - 0.50) * (1.592 - 1.375) / 0.36


def dash_sec(x):
    ax = abs(x)
    yf = dash_front(ax)
    zt = DASH_TOP
    e0 = DASH_R + 0.012
    s = [
        (e0, zt), (DASH_R - 0.008, zt - 0.010), (DASH_R - 0.012, zt - 0.030), (DASH_R + 0.006, zt - 0.046),
        (DASH_R + 0.040, zt - 0.050), (DASH_R + 0.040, zt - 0.074), (DASH_R - 0.004, zt - 0.080), (DASH_R - 0.008, zt - 0.118),
        (DASH_R + 0.030, zt - 0.176), (DASH_R + 0.085, zt - 0.200), (DASH_R + 0.20, zt - 0.212), (1.02, zt - 0.215),
        (yf, zt - 0.16), (yf, zt - 0.008), (1.05, zt - 0.002), (e0 + max(notch_lip(x), 0.002), zt),
    ]
    nd = notch_depth(x)
    if nd > 0.0:
        # the slot: a carbon lip, a wall straight down, and a floor that follows the column just under it
        ye = e0 + nd
        yw = max(ye - 0.006, e0 - 0.002)
        zw = max(col_axis(yw).z - COL_R - 0.008, zt - 0.206)
        z0 = col_axis(DASH_R).z - COL_R - 0.008
        cutp = [
            (ye, zt), (ye - 0.004, zt - 0.002), (ye - 0.006, zt - 0.012), (yw, zt - 0.080),
            (yw, zw + 0.004), (max(yw - 0.006, e0 - 0.004), zw), (DASH_R + 0.004, z0), (DASH_R - 0.006, z0 - 0.006),
        ]
        f = notch_blend(x)
        for k, (cy, cz) in enumerate(cutp):
            s[k] = (s[k][0] + (cy - s[k][0]) * f, s[k][1] + (min(cz, s[k][1]) - s[k][1]) * f)
    return s


def col_axis(y):
    """The point on the column's centre line at a given y."""
    a = math.radians(COL)
    return Vector(HUB) + Vector((0, 1, -math.tan(a))) * (y - HUB[1])


def notch_depth(x):
    """How far the slot for the column reaches into the dash at x.

    A trapezoid that narrows as it goes in, and lopsided: the door-side wall runs nearly straight fore and aft
    and the centre-side wall flares. The inner corners are round and each wall sweeps out into the dash edge."""
    a = abs(x - DX)
    fl = NOTCH_FO if x < DX else NOTCH_FI
    sl = NOTCH_D / fl
    h = math.hypot(sl, 1.0)
    a1 = NOTCH_W2 / 2 + fl
    ac = a1 - (NOTCH_D - NOTCH_RC + NOTCH_RC * h) / sl
    at = ac + NOTCH_RC * sl / h
    af = a1 + NOTCH_RF * (h - 1.0) / sl
    aw = af - NOTCH_RF * sl / h
    if a <= ac:
        return NOTCH_D
    if a <= at:
        return NOTCH_D - NOTCH_RC + math.sqrt(max(NOTCH_RC ** 2 - (a - ac) ** 2, 0.0))
    if a <= aw:
        return sl * (a1 - a)
    if a < af:
        return NOTCH_RF - math.sqrt(max(NOTCH_RF ** 2 - (a - af) ** 2, 0.0))
    return 0.0


def notch_span():
    """The slot's two ends along the dash edge."""
    out = []
    for fl, sg in ((NOTCH_FO, -1), (NOTCH_FI, 1)):
        sl = NOTCH_D / fl
        out.append(DX + sg * (NOTCH_W2 / 2 + fl + NOTCH_RF * (math.hypot(sl, 1.0) - 1.0) / sl))
    return out


def notch_blend(x):
    f = min(1.0, notch_depth(x) / 0.016)
    return f * f * (3 - 2 * f)


def notch_lip(x):
    """How far forward of the dash edge the outside of the slot's carbon lip is at x: the slot grown by the lip's width."""
    best = 0.0
    for k in range(-12, 13):
        t = NOTCH_BZ * k / 12
        nd = notch_depth(x + t)
        if nd > 0.0:
            best = max(best, nd + math.sqrt(max(NOTCH_BZ ** 2 - t * t, 0.0)))
    return best


D_SU, D_CA, D_TB, D_GB, D_AL, D_SC, D_GR, D_THREAD, D_LED = range(9)


def build_dash(pr):
    bm = bmesh.new()

    def body(b):
        n0, n1 = notch_span()
        n0, n1 = n0 - NOTCH_BZ - 0.012, n1 + NOTCH_BZ + 0.012
        nx = [n0 + (n1 - n0) * k / 96 for k in range(97)]
        xs = [-DASH_X, -0.80] + nx + [-0.08, 0.08, 0.80, DASH_X]
        idx = [D_SU, D_SU, D_SU, D_SU, D_GB, D_GB, D_CA, D_CA, D_CA, D_TB, D_TB, D_TB, D_TB, D_SU, D_SU, D_SU]

        def mi(k, i):
            x0, x1 = xs[k], xs[k + 1]
            if i in (15, 0, 1) and max(notch_lip(x0), notch_lip(x1)) > 0.004:
                return D_CA
            if 2 <= i <= 6 and min(notch_blend(x0), notch_blend(x1)) > 0.5:
                return D_TB
            return idx[i]
        loft(b, [[(x, y, z) for y, z in dash_sec(x)] for x in xs], mi=mi, caps=(D_SU, D_SU))
    part(bm, body, 0.005, 2, 30)

    def column(b):
        p0 = col_axis(HUB[1] + 0.05 * math.cos(math.radians(COL)))
        d = (col_axis(p0.y + 1.0) - p0).normalized()
        u = Vector((1, 0, 0))
        up = u.cross(d).normalized()
        R = COL_R

        def ring(t, r, n=28, rot=0.0):
            c = p0 + d * t
            return [c + (u * math.cos(rot + 2 * math.pi * i / n) + up * math.sin(rot + 2 * math.pi * i / n)) * r for i in range(n)]

        def turn(prof, mats=None, n=28, rot=0.0):
            loft(b, [ring(t, r, n, rot) for t, r in prof], mi=lambda k, i: (mats or {}).get(k, D_TB), caps=(None, None))

        def box(t0, t1, x0, x1, h0, h1, m):
            loft(b, [[p0 + d * t + u * x + up * h for x, h in ((x0, h0), (x1, h0), (x1, h1), (x0, h1))] for t in (t0, t1)], mi=lambda k, i: m, caps=(m, m))

        # the plain round drum the hub's back steps onto, with its one seam
        turn([(0.000, 0.0005), (0.000, R), (0.046, R), (0.047, R - 0.0025), (0.050, R - 0.0025), (0.051, R), (0.076, R), (0.076, 0.0005)], {3: D_GB})
        # the stretch Tesla leaves bare: a core, angular plates round it, a slotted body on top
        turn([(0.070, 0.036), (0.180, 0.036)])
        turn([(0.084, 0.0005), (0.084, 0.046), (0.090, 0.053), (0.150, 0.053), (0.158, 0.044), (0.158, 0.0005)], n=8, rot=math.pi / 8)
        for k in range(6):
            t = 0.096 + k * 0.009
            box(t, t + 0.0045, -0.017, 0.017, 0.047, 0.0535, D_GB)
        for sx in (-1, 1):
            box(0.100, 0.142, sx * 0.047, sx * 0.058, -0.012, 0.012, D_TB)
        # the cylinder that goes into the slot, with a seam ring where it starts and a small bracket on top
        turn([(0.166, 0.0005), (0.166, R + 0.003), (0.176, R + 0.003), (0.178, R), (0.47, R), (0.47, 0.0005)], {1: D_GB})
        box(0.296, 0.316, -0.010, 0.010, R - 0.003, R + 0.004, D_AL)
        # the carbon blade under it, running down to the dash's lower edge
        loft(b, [[p0 + d * t + u * x + up * h for x, h in ((-w, hb), (w, hb), (w, hb - 0.006), (-w, hb - 0.006))]
                 for t, w, hb in ((0.060, 0.040, -0.062), (0.160, 0.052, -0.068), (0.262, 0.060, -0.071))], mi=lambda k, i: D_CA, caps=(D_CA, D_CA))
    part(bm, column, 0.0015, 1, 35)

    def vents(b):
        n0, n1 = notch_span()
        for x0, x1 in ((-DASH_X + 0.03, n0 - 0.045), (0.21, DASH_X - 0.03)):
            z0 = DASH_TOP - 0.071
            for k in range(3):
                z = z0 + 0.006 + k * 0.0065
                quad(b, [(x0, DASH_R + 0.012, z), (x1, DASH_R + 0.012, z), (x1, DASH_R + 0.038, z + 0.003), (x0, DASH_R + 0.038, z + 0.003)], D_TB)
            quad(b, [(x0, DASH_R - 0.0045, DASH_TOP - 0.0795), (x1, DASH_R - 0.0045, DASH_TOP - 0.0795), (x1, DASH_R - 0.0045, DASH_TOP - 0.083), (x0, DASH_R - 0.0045, DASH_TOP - 0.083)], D_AL)
    part(bm, vents, 0.0, 1)

    def cowl(b):
        secs = []
        for k in range(25):
            x = -0.86 + k * 1.72 / 24
            yf = dash_front(abs(x))
            z = min(pr.gz(x, yf - 0.012) - 0.004, DASH_TOP + 0.05)
            secs.append([(x, yf - 0.085, DASH_TOP - 0.003), (x, yf - 0.03, DASH_TOP + 0.004), (x, yf + 0.004, max(z, DASH_TOP - 0.002)), (x, yf + 0.012, DASH_TOP - 0.03)])
        strip(b, secs, D_TB)
        for sx in (-1, 1):
            c = Vector((sx * 0.60, 1.30, DASH_TOP + 0.0015))
            for j in range(7):
                y = 1.22 + j * 0.022
                quad(b, [(c.x - 0.11, y, c.z), (c.x + 0.11, y, c.z), (c.x + 0.11, y + 0.010, c.z), (c.x - 0.11, y + 0.010, c.z)], D_GB)
    part(bm, cowl, 0.0, 1)

    # The dash rolls up into the dark glass at its nose. The readouts sit
    # under this return in a single black ribbon, above a carbon shelf.
    def brow(b):
        sections = []
        for j in range(41):
            x = (j-20)*.042
            a = abs(x)
            y = 1.243 - .34 * a**4
            z = DASH_TOP + .070 - .048*(a/.86)**6
            sections.append([(x,y-.25,.767), (x,y-.202,.776), (x,y-.166,.783),
                             (x,y-.151,.782), (x,y,.781), (x,y+.011,z-.012),
                             (x,y-.008,z-.005), (x,y-.009,z), (x,y+.015,z+.003),
                             (x,y+.147,.773), (x,y+.147,.760)])
        mats = [D_SU, D_SU, D_TB, D_CA, D_SC, D_TB, D_TB, D_SU, D_SU, D_TB, D_TB]
        loft(b, sections, mi=lambda k, i: mats[i], caps=(D_TB, D_TB))
    part(bm, brow, .0018, 2)

    def piping(b):
        # Narrow stitched seam follows the column cut-out. Keep the dark welt
        # continuous and leave visible breaks between the lighter stitches.
        path = [Vector((x, .505 + notch_lip(x), .772)) for x in
                [-.859, -.57] + [DX - .144 + i*.003 for i in range(110)] + [.86]]
        tube(b, path, .0016, 6, D_TB)
        curve = resample(path, 226)
        for a, c in zip(curve, curve[1:]):
            d = Vector((0, .004, .00025))
            tube(b, [a + d, a.lerp(c, .66) + d], .00059, 4, D_THREAD, caps=False)
        for x0, x1 in ((-.856, -.572), (-.225, .853)):
            # Shielded light pipe inside the air slot, with a slim metal return.
            box(b, (x0, .485, .704), (x1, .489, .7058), D_LED)
            box(b, (x0, .471, .695), (x1, .483, .697), D_AL)
    part(bm, piping, 0.0)

    def knee(b):
        for sx in (-1, 1):
            xo, xi = sx * (DASH_X - 0.012), sx * 0.16
            poly = [(DASH_R + 0.075, DASH_TOP - 0.205), (DASH_R + 0.05, DASH_TOP - 0.215), (0.80, DASH_TOP - 0.33), (1.02, DASH_TOP - 0.36), (1.02, DASH_TOP - 0.21)]
            prism(b, poly, "x", min(xo, xi), max(xo, xi), mi=D_CA)
    part(bm, knee, 0.008, 2)

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj("dash", bm, ["cabin_suede", "carbon", "trim_black", "gloss_black", "aluminium", "screen", "cabin_grey", "thread", "light_guide"], angle=32)


def build_screen():
    bm = bmesh.new()
    c = Vector(SCR_C)
    t = math.radians(SCR_TILT)
    ux = Vector((1, 0, 0))
    uz = Vector((0, math.sin(t), math.cos(t)))
    nrm = Vector((0, -math.cos(t), math.sin(t)))

    def panel(b):
        f = slab(b, c, ux, uz, nrm, SCR_W / 2 + 0.006, SCR_H / 2 + 0.006, 0.012, 0.011, 1, 1, n=4)
        rr = round_rect(SCR_W / 2, SCR_H / 2, 0.008, 3)
        vs = [b.verts.new(c + ux * u + uz * v + nrm * 0.0006) for u, v in rr]
        fc = b.faces.new(vs)
        fc.material_index = 0
        uv = b.loops.layers.uv.verify()
        for l in fc.loops:
            q = l.vert.co - c
            l[uv].uv = (0.5 + q.dot(ux) / SCR_W, 1 - (0.5 - q.dot(uz) / SCR_H) * 640/768)
        m0 = c - nrm * 0.011 - uz * 0.03
        neck = [(-0.055, -0.050), (0.055, -0.050), (0.040, 0.045), (-0.040, 0.045)]
        loft(b, [[m0 + ux * u + uz * v for u, v in neck], [m0 + ux * u * 0.8 + uz * v + Vector((0, 0.075, -0.02)) for u, v in neck]], mi=lambda k, i: 2, caps=(None, 2))
    part(bm, panel, 0.0, 1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for fc in bm.faces:
        if fc.material_index == 0 and fc.normal.dot(nrm) < 0:
            fc.normal_flip()
    # The last 128 rows of the same display texture feed the two remote
    # instruments at the foot of the glass. They use the same draw call.
    uv = bm.loops.layers.uv.verify()
    for i, x in enumerate((DX, 0.0)):
        pts = [(x + u*.099, 1.231 + v*.008, .808 + v*.025) for u,v in
               ((-1,-1), (1,-1), (1,1), (-1,1))]
        f = quad(bm, pts, 0)
        for l, (u,v) in zip(f.loops, ((0,0), (1,0), (1,1), (0,1))):
            l[uv].uv = ((i+u)*.5, v*128/768)
    return new_obj("screen", bm, ["screen_ui", "gloss_black", "trim_black"], angle=40)


# ---------------------------------------------------------------- yoke


Y_LS, Y_DK, Y_AL, Y_GB, Y_CH, Y_MET, Y_MARK, Y_LED, Y_SU, Y_TRIM = range(10)
RIM_SEC = [(1, 0.15), (0.80, -0.70), (0.25, -1), (-0.19, -0.97), (-0.34, -1), (-0.46, -0.98),
           (-0.56, -0.85), (-1.06, -0.52), (-1.12, 0.15), (-0.72, 0.83), (0, 1), (0.75, 0.80)]
RIM_MAT = [Y_LS, Y_LS, Y_LS, Y_DK, Y_AL, Y_MET, Y_SU, Y_SU, Y_SU, Y_SU, Y_LS, Y_LS]


def build_yoke():
    bm = bmesh.new()
    # Each grip is open at the inboard ends. The two pairs of alloy bridges
    # carry the load into the hub, leaving the sight line above the hub clear.
    for sx in (-1, 1):
        path = [(0.098, .088), (.102, .090), (.120, .095), (.137, .098), (.155, .095),
                (.169, .083), (.176, .064), (.178, .036), (.178, .012), (.176, -.016),
                (.171, -.046), (.166, -.068), (.157, -.088), (.145, -.097), (.130, -.101),
                (.112, -.101), (.100, -.100), (.096, -.099)]
        secs = []
        for k, (x, z) in enumerate(path):
            xa, za = path[max(0, k-1)]
            xb, zb = path[min(k+1, len(path)-1)]
            length = math.hypot(xb-xa, zb-za)
            ox, oz = (za-zb)/length, (xb-xa)/length
            g = min(1.0, max(0.0, (x - .12)/.045))
            taper = 0.75 if k in (0, len(path)-1) else 1.0
            w, d = (.010 + .009*g)*taper, (.013 + .011*g)*taper
            # Widen the thumb rest towards the control pods.
            thumb = .008 * math.exp(-((z-.023)/.024)**2)
            row = []
            for u, v in RIM_SEC:
                r = u*w + min(0, u)*thumb
                row.append((sx*(x+ox*r), v*d - .004*g, z+oz*r))
            secs.append(row)
        rings = loft(bm, secs, mi=lambda k, i: RIM_MAT[i], caps=(Y_DK, Y_DK))
        crease_rings(bm, rings, [3, 4, 5, 6], 1.0, caps=.7)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm = subsurf(bm, 2)

    def pad(b):
        sh = [(0, .080), (.043, .080), (.052, .076), (.083, .039), (.090, .021),
              (.089, -.001), (.069, -.058), (.055, -.080), (.035, -.087), (0, -.088)]
        sh += [(-x, z) for x, z in sh[-2:0:-1]]
        # Two concentric, rounded hexagons with a shadow gap around the airbag cover.
        lv = [(.038, .78), (.026, .94), (-.018, 1), (-.036, .97), (-.050, .905),
              (-.053, .855), (-.051, .848), (-.050, .834), (-.053, .828),
              (-.0545, .80), (-.055, .56), (-.055, .25)]
        rings = loft(b, [[(x*k, y, z*k) for x, z in sh] for y, k in lv],
                     mi=lambda k, i: Y_GB if 5 <= k <= 7 else Y_DK, caps=(Y_DK, Y_DK))
        for i in (5, 6, 7, 8):
            crease_ring(b, rings[i], .78)
    soft(bm, pad, 1)

    def bridges(b):
        for sx in (-1, 1):
            for high in (True, False):
                z = 1 if high else -1
                for sy in (-1, 1):
                    rows = []
                    for x, h, thick in ((.042, .058, .013), (.086, .071, .011), (.116, .080, .009), (.15, .086, .008)):
                        cz = h if high else -.01-h
                        mid = .001 + sy*thick
                        rows.append([(sx*x, mid+u, cz+v*z) for u,v in
                                     ((-.005,-.006), (.005,-.006), (.005,.006), (-.005,.006))])
                    loft(b, rows, mi=lambda k, i: Y_MET if i != 2 else Y_CH, caps=(Y_MET, Y_MET))
            # Thin chamfered wing, recessed gloss thumb controls, stacked switch pair.
            rows = []
            for x, z, h in ((.058, .016, .035), (.105, .013, .031), (.143, .007, .027), (.166, .005, .025)):
                rows.append([(sx*x, d, z+h*v) for d, v in
                             ((-.020, .76), (-.015, 1), (.008, .96), (.016, .68),
                              (.016, -.78), (-.004, -1), (-.020, -.85))])
            loft(b, rows, mi=lambda k, i: Y_MET if i in (0, 1, 5) else Y_DK, caps=(Y_DK, Y_DK))
            for x, z, hw, hh, y, mi in ((.109, .013, .029, .019, -.022, Y_GB),
                                       (.147, .024, .012, .011, -.023, Y_DK),
                                       (.147, 0, .012, .011, -.023, Y_DK)):
                slab(b, (sx*x, y, z), (1,0,0), (0,0,1), (0,-1,0), hw, hh, .003, .007, mi, Y_GB, n=2)
            # Bronze rockers behind each control wing. The longer lower tab
            # curves back toward the driver's fingers.
            for sg in (-1, 1):
                rows = []
                for off, x, y, w in ((0, .096, .030, .016), (.026, .108, .030, .017),
                                     (.042, .116, .026, .017), (.052, .118, .019, .015)):
                    rows.append([(sx*(x+u), y+v, .010+sg*off)
                                 for u,v in ((-w,-.002), (w,-.002), (w,.002), (-w,.002))])
                loft(b, rows, mi=lambda k,i: Y_CH, caps=(Y_CH,Y_CH))
    part(bm, bridges, .0011, 2)

    for sx in (-1, 1):
        for sg in (-1, 1):
            pts = [(.093, .013+sg*.014), (.103, .013+sg*.013), (.105, .013+sg*.008)]
            tube(bm, [(sx*x, -.023, z) for x, z in pts], .0009, 5, Y_LED)
        for j in range(3):
            z = .008 + j*.005
            box(bm, (sx*.098-.004, -.023, z-.001), (sx*.098+.004, -.022, z+.001), Y_LED)

    def crest(b):
        # Shallow, blind-stamped capsule as on the real pad. No chrome badge.
        outline = [(0,.018),(.013,.018),(.017,.016),(.023,.008),(.023,.005),
                   (.009,-.018),(.006,-.019),(0,-.019)]
        outline += [(-x,z) for x,z in outline[-2:0:-1]]
        rows = [[(x*k, y, z*k) for x,z in outline] for k,y in
                ((1.03,-.054), (1,-.0556), (.96,-.0559), (.92,-.0556))]
        loft(b, rows, mi=lambda k,i: Y_TRIM if k == 1 else Y_DK, caps=(Y_DK,Y_DK))
        outline = [(-.005,.008),(-.003,.011),(.003,.011),(.005,.008),
                   (.003,-.008),(.001,-.011),(-.001,-.011),(-.003,-.008)]
        prism(b, outline, "y", -.0565, -.055, Y_TRIM, side=[Y_TRIM]*len(outline))
        for i in range(-2,3):
            x = i*.0029
            box(b, (x-.00042,-.0563,-.015), (x+.00042,-.055,-.012+abs(i)*.0008), Y_TRIM)
    part(bm, crest, .0003, 1)

    def controls(b):
        lathe(b, [(.022,.052),(.062,.048),(.068,.045),(.068,.001)], 32, "y", mat_index=Y_DK)
        for sx in (-1, 1):
            centre = (sx*.120, -.020, .013)
            prof = [(-.009, .007),(-.008,.010),(-.0065,.010)]
            for j in range(8):
                x = -.0064 + .0016*j
                prof.extend([(x,.0089), (x+.0006,.010), (x+.0013,.010)])
            prof += [(.0065,.010),(.008,.010),(.009,.007)]
            rings = lathe(b, prof, 16, "x", centre, Y_TRIM, cap=True)
            for i in (1, len(rings)-2):
                for f in rings[i][0].link_faces:
                    f.material_index = Y_GB

            def icon(points):
                tube(b, [(sx*.147+u*.001, -.0233, v*.001) for u, v in points], .00052, 4, Y_MARK)

            if sx < 0:
                icon([(-1,20),(-1,28),(-4,28),(-6,26),(-6,22),(-4,20),(-1,20)])
                for z in (21,24,27):
                    icon([(1,z),(5,z+1)])
                icon([(-6,3),(0,5),(6,3),(3,-4),(-3,-4),(-6,3)])
                icon([(0,-4),(3,2)])
            else:
                icon([(-2,24),(-2,28),(0,29),(2,28),(2,24),(0,23),(-2,24)])
                icon([(-4,25),(-4,23),(0,21),(4,23),(4,25)])
                icon([(0,21),(0,19)])
                icon([(-5,2),(0,2),(3,5),(2,0),(3,-5),(0,-2),(-5,-2),(-5,2)])
                icon([(5,2),(6,0),(5,-2)])
    controls(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj("steering_wheel", bm, ["yoke_suede", "yoke_hide", "aluminium", "gloss_black", "titanium",
                                      "satin", "mark", "light_guide", "cabin_suede", "trim_black"], angle=38)
    o.location = HUB
    o.rotation_euler = (math.radians(-COL), 0, 0)
    o["lock_to_lock_deg"] = 180.0
    return o


# ---------------------------------------------------------------- tub, console, structure

C, TB, LW, GR, SU, AL, GB, RD, HL, PS, GD, GUIDE, TINT = range(13)
TUB_MATS = ["carbon", "trim_black", "leather_white", "seat_grey", "cabin_suede", "aluminium", "gloss_black", "ambient_red", "headliner", "pillar_suede", "glass_dark", "mark", "sunshade"]


def pedal(b, x, w, h, lean=28.0, y0=0.855):
    t = math.radians(lean)
    base = Vector((x, y0, FLOOR + 0.03))
    up = Vector((0, -math.sin(t), math.cos(t)))
    nrm = Vector((0, -math.cos(t), -math.sin(t)))
    ex = Vector((1, 0, 0))
    slab(b, base + up * h / 2, ex, up, nrm, w / 2, h / 2, 0.012, 0.012, AL, AL, n=3)
    nr = max(3, int(w / 0.018))
    for r in range(nr):
        u = -w / 2 + 0.012 + r * (w - 0.024) / max(nr - 1, 1)
        q = [base + ex * (u + a) + up * v + nrm * 0.0006 for a, v in ((-0.004, 0.02), (0.004, 0.02), (0.004, h - 0.02), (-0.004, h - 0.02))]
        loft(b, [q, [p + nrm * 0.004 for p in q]], mi=lambda k, i: TB, caps=(None, TB))
    tube(b, [base + up * h * 0.5 - nrm * 0.012, base + up * h * 0.7 + Vector((0, 0.10, 0.02)), base + Vector((0, 0.16, h))], 0.008, 6, TB)


def build_tub(pr):
    bm = bmesh.new()

    def floor(b):
        box(b, (-0.955, STEP_Y, FLOOR - 0.02), (0.955, 1.0, FLOOR), C)
        prism(b, [(-0.83, FLOOR - 0.02), (STEP_Y, FLOOR - 0.02), (STEP_Y, STEP_Z), (-0.83, STEP_Z)], "x", -0.955, 0.955, mi=C)
        prism(b, [(-0.86, STEP_Z - 0.01), (BULK_Y, STEP_Z - 0.01), (BULK_Y + 0.012, 0.56), (BULK_Y - 0.035, BULK_Z), (-0.90, BULK_Z)], "x", -0.955, 0.955, mi=C)
        for sx in (-1, 1):
            prism(b, [(sx * 0.872, FLOOR - 0.01), (sx * 0.968, FLOOR - 0.01), (sx * 0.968, 0.292), (sx * 0.945, 0.335), (sx * 0.895, 0.335), (sx * 0.872, 0.30)][::sx], "y", STEP_Y, 1.0, mi=C)
            prism(b, [(sx * 0.80, FLOOR - 0.01), (sx * 0.968, FLOOR - 0.01), (sx * 0.968, 0.70), (sx * 0.86, 0.70)][::sx], "y", 0.99, 1.02, mi=TB)
            prism(b, [(sx * 0.905, STEP_Z - 0.01), (sx * 0.968, STEP_Z - 0.01), (sx * 0.968, BULK_Z - 0.02), (sx * 0.905, BULK_Z - 0.02)][::sx], "y", BULK_Y - 0.02, STEP_Y + 0.14, mi=C)
            quad(b, [(sx * 0.14, 0.02, FLOOR + 0.0012), (sx * 0.86, 0.02, FLOOR + 0.0012), (sx * 0.86, 0.94, FLOOR + 0.0012), (sx * 0.14, 0.94, FLOOR + 0.0012)][::sx], SU)
    part(bm, floor, 0.007, 2)

    def toe(b):
        secs = []
        for i in range(33):
            x = -0.96 + 1.92 * i / 32
            row = []
            for k in range(12):
                z = FLOOR - 0.02 + (0.64 - FLOOR + 0.02) * k / 11
                y = 0.93 + (z - FLOOR) * 0.60
                p, n, kind = pr.cast((x, 0.50, max(z, FLOOR + 0.01)), (0, 1, 0), 1.2)
                if p is not None:
                    y = min(y, p.y - 0.02)
                row.append((x, max(y, 0.80), z))
            secs.append(row)
        strip(b, secs, TB)
    part(bm, toe, 0.0, 1)

    def kick(b):
        # a kick panel at the hinge pillar, between the door card's front end and the toe board: the front
        # thruster's fairing comes through the body side here, as far in as 0.955
        for sx in (-1, 1):
            prism(b, [(sx * 0.925, FLOOR - 0.01), (sx * 0.968, FLOOR - 0.01), (sx * 0.968, 0.60), (sx * 0.940, 0.60), (sx * 0.925, 0.57)][::sx], "y", 0.884, 0.992, mi=TB)
    part(bm, kick, 0.004, 1)

    def tunnel(b):
        secs = []
        for y, zt, w in ((BULK_Y + 0.02, 0.455, 0.13), (STEP_Y, 0.455, 0.13), (0.22, 0.455, 0.13), (0.42, 0.52, 0.125), (0.60, 0.585, 0.12), (1.00, 0.60, 0.12)):
            zb = FLOOR - 0.01
            secs.append([(-w - 0.012, y, zb), (w + 0.012, y, zb), (w, y, zt - 0.03), (w - 0.03, y, zt), (-w + 0.03, y, zt), (-w, y, zt - 0.03)])
        loft(b, secs, mi=lambda k, i: C, caps=(C, C))
    part(bm, tunnel, 0.006, 2)

    def armrest(b):
        w = 0.119
        st = [(-0.78, 0.48, 0.60), (-0.70, 0.455, 0.92), (-0.56, 0.452, 1.0), (-0.20, 0.452, 1.0), (0.02, 0.452, 1.0), (0.16, 0.452, 0.97), (0.26, 0.452, 0.88)]
        zt = [0.555, 0.578, 0.585, 0.585, 0.578, 0.548, 0.500]
        secs = []
        for (y, zb, k), z in zip(st, zt):
            ww = w * k
            secs.append([(-ww, y, zb), (ww, y, zb), (ww + 0.004, y, z - 0.035), (ww - 0.012, y, z - 0.004), (ww - 0.045, y, z), (-ww + 0.045, y, z), (-ww + 0.012, y, z - 0.004), (-ww - 0.004, y, z - 0.035)])
        rings = loft(b, secs, mi=lambda k, i: GR if i == 4 and 1 <= k <= 3 else LW, caps=(LW, LW))
        crease_rings(b, rings, [0, 1], 1.0, caps=0.7)
        crease_rings(b, rings, [4, 5], 0.55)
    soft(bm, armrest, 2)

    def tray(b):
        c = Vector((0.0, 0.215, 0.5225))
        dy = Vector((0, 0.10, -0.048)).normalized()
        ex = Vector((1, 0, 0))
        nr = ex.cross(dy)
        if nr.z < 0:
            nr = -nr
        rr = round_rect(0.082, 0.062, 0.020, 4)
        outer = [c + ex * u + dy * v + nr * 0.004 for u, v in rr]
        inner = [c + ex * u * 0.90 + dy * v * 0.88 + nr * 0.004 for u, v in rr]
        base = [c + ex * u * 0.88 + dy * v * 0.86 - nr * 0.010 for u, v in rr]
        skirt = [c + ex * u * 1.02 + dy * v * 1.02 - nr * 0.012 for u, v in rr]
        loft(b, [skirt, outer, inner, base], mi=lambda k, i: AL if k < 2 else GB, caps=(None, None))
        b.faces.new([b.verts.new(p) for p in base]).material_index = SU
    part(bm, tray, 0.0, 1)

    def stack(b):
        a0 = Vector((0.0, 0.305, 0.498))
        a1 = Vector((0.0, 0.452, 0.585))
        d = (a1 - a0).normalized()
        ex = Vector((1, 0, 0))
        nz = ex.cross(d)
        if nz.z < 0:
            nz = -nz
        # Recessed charging pad inside the floating console. Each step in
        # the rolled perimeter catches a different part of the environment.
        c = (a0+a1)*.5
        steps = [(.084,.091,.020,-.028), (.084,.091,.020,.016), (.081,.088,.018,.020),
                 (.077,.084,.016,.023), (.070,.077,.013,.023), (.068,.075,.012,.022),
                 (.066,.073,.011,.020), (.065,.072,.010,.016)]
        rows = [[c+ex*u+d*v+nz*t for u,v in round_rect(w,h,r,5)] for w,h,r,t in steps]
        loft(b, rows, mi=lambda k,i: [TB,GB,AL,GB,AL,TB,TB][k], caps=(TB,SU))
        bolt = [(.002,.014),(-.007,-.001),(.001,0),(-.002,-.014),(.007,.001),(-.001,0),(.002,.014)]
        tube(b, [c+ex*u+d*v+nz*.017 for u,v in bolt], .00075, 5, AL)
        prism(b, [(-0.075, 0.585), (0.075, 0.585), (0.055, 0.70), (-0.055, 0.70)], "y", 0.452, 0.62, mi=TB)
    part(bm, stack, 0.0, 1)

    def bin_(b):
        rr = round_rect(0.085, 0.060, 0.022, 4)
        c = Vector((0.0, -0.715, 0.586))
        outer = [c + Vector((u, v, 0)) for u, v in rr]
        inner = [c + Vector((u * 0.9, v * 0.86, 0)) for u, v in rr]
        base = [c + Vector((u * 0.86, v * 0.82, -0.07)) for u, v in rr]
        loft(b, [[p + Vector((0, 0, -0.008)) for p in outer], outer, inner, base], mi=lambda k, i: AL if k < 2 else TB, caps=(None, TB))
    part(bm, bin_, 0.0, 1)

    def pedals(b):
        pedal(b, -0.655, 0.085, 0.24, 24.0, 0.885)
        pedal(b, -0.455, 0.105, 0.115, 30.0)
        pedal(b, -0.305, 0.058, 0.185, 30.0)
    part(bm, pedals, 0.0, 1)

    def door_seam(sx):
        """The leading edge of the door glass, bottom to top: (point on the glass, inward normal)."""
        o = bpy.data.objects.get("glass_door_l")
        if o is None:
            return []
        vs = [o.matrix_world @ v.co for v in o.data.vertices]
        vs = [Vector((-v.x if sx > 0 else v.x, v.y, v.z)) for v in vs]
        tree = BVHTree.FromPolygons(vs, [tuple(p.vertices) for p in o.data.polygons])
        out = []
        for k in range(20):
            z = 0.80 + 0.025 * k

            def hit(y):
                return tree.ray_cast(Vector((sx * 0.3, y, z)), Vector((sx, 0, 0)), 1.2)

            ys = [y for y in (-0.3 + 0.02 * j for j in range(80)) if hit(y)[0] is not None]
            if not ys:
                continue
            a, c = max(ys), max(ys) + 0.02
            for _ in range(8):
                m = (a + c) / 2
                a, c = (m, c) if hit(m)[0] is not None else (a, m)
            h = hit(a - 0.004)
            if h[0] is None:
                continue
            n = h[1].normalized()
            out.append((h[0], -n if n.x * sx > 0 else n))
        return out

    def door_pillar(b, rails):
        """The thick pillar at the leading edge of the door glass, fixed to the body.

        On the real car the front quarter glass has a pillar each side: this one behind it, and the
        slim diagonal one at the windscreen edge ahead of it. It follows the door seam up from the
        belt line and runs into the cant rail like the branch of a Y.
        """
        for sx in (-1, 1):
            seam = [(h, n) for h, n in door_seam(sx) if h.z < 1.105]
            if len(seam) < 6 or sx not in rails:
                continue
            rp, rn, rd = rails[sx]
            pts, nr, ws, dp = [], [], [], []
            for k, (h, n) in enumerate(seam):
                t = (seam[min(k + 1, len(seam) - 1)][0] - seam[max(k - 1, 0)][0]).normalized()
                u = t.cross(n).normalized()
                u = -u if u.y > 0 else u
                pts.append(h + u * DP_BACK)
                nr.append(n)
                ws.append(DP_W + 0.035 * max(0.0, 1 - k / 3.0) ** 2)
                dp.append(DP_D)
            t = (pts[0] - pts[1]).normalized()
            for d in (0.035, 0.07):
                pts.insert(0, pts[0] + t * 0.035)
                nr.insert(0, nr[0])
                ws.insert(0, ws[0] + 0.012)
                dp.insert(0, DP_D)
            for j, y in enumerate((0.33, 0.27, 0.21, 0.15)):
                k = next((i for i in range(len(rp) - 1) if rp[i].y >= y > rp[i + 1].y), None)
                if k is None:
                    continue
                f = (rp[k].y - y) / (rp[k].y - rp[k + 1].y)
                pts.append(rp[k].lerp(rp[k + 1], f))
                nr.append(rn[k].lerp(rn[k + 1], f).normalized())
                ws.append(DP_W - 0.012 * (j + 1))
                dp.append(rd[k] + (rd[k + 1] - rd[k]) * f - 0.006 - 0.004 * j)
            for _ in range(2):
                pts = [pts[0]] + [(pts[k - 1] + pts[k] * 2 + pts[k + 1]) / 4 for k in range(1, len(pts) - 1)] + [pts[-1]]
                nr = [nr[0]] + [(nr[k - 1] + nr[k] * 2 + nr[k + 1]).normalized() for k in range(1, len(nr) - 1)] + [nr[-1]]
            beam(b, refine(pts), [n.normalized() for n in refine(nr)], refine(ws), refine(dp), mi=PS, embed=0.0, caps=(PS, PS), rnd=True)

    def header(b, rails):
        """The windscreen header and its two corner pieces, as one skin.

        Each end flares fore and aft in a fillet and runs onto the cant rail along the
        rail's own centreline, level with its crown, so the two read as one pressing.
        """
        HW, HD, EMB, LF, LR, RUN, NT = 0.085, 0.068, 0.004, 0.21, 0.23, 0.24, 14
        prof = beam_round(2.0, 1.0, 0.0, n=20)[1:-1]

        def ring(base, nrm, d):
            return [base(a) + nrm(a) * (EMB + d(a) * max(bb, 0.0)) for a, bb in prof]

        def corner(sx):
            pts, nr, dp = rails[sx]
            L = [0.0]
            for p, q in zip(pts, pts[1:]):
                L.append(L[-1] + (q - p).length)

            def samp(vals, s):
                s = min(max(s, 0.0), L[-1] - 1e-6)
                i = max(k for k in range(len(L) - 1) if L[k] <= s)
                return vals[i] + (vals[i + 1] - vals[i]) * ((s - L[i]) / max(L[i + 1] - L[i], 1e-9))

            def s_at(y):
                for k in range(len(pts) - 1):
                    if pts[k].y >= y > pts[k + 1].y:
                        return L[k] + (L[k + 1] - L[k]) * (pts[k].y - y) / (pts[k].y - pts[k + 1].y)
                return L[-1] / 2

            sj = s_at(HEAD_Y)
            J = samp(pts, sj)
            xa = abs(J.x) - RUN
            A = Vector((sx * xa, HEAD_Y, pr.gz(sx * xa, HEAD_Y)))
            nA = pr.gn(sx * xa, HEAD_Y)
            nA = Vector((0.0, nA.y, nA.z)).normalized()
            uf = Vector((1, 0, 0)).cross(nA).normalized()
            if uf.y < 0:
                uf = -uf

            def rail_s(v):
                return sj - v * (LF if v > 0 else LR)

            def bez(p0, p1, p2, t):
                return p0 * (1 - t) ** 2 + p1 * 2 * t * (1 - t) + p2 * t * t

            f0, b0 = A + uf * HW, A - uf * HW
            f1, b1 = samp(pts, s_at(HEAD_Y + HW)), samp(pts, s_at(HEAD_Y - HW))
            f2, b2 = samp(pts, rail_s(1.0)), samp(pts, rail_s(-1.0))
            out = []
            for k in range(NT + 1):
                t = k / NT
                e = t * t * (3 - 2 * t)
                ef, eb = bez(f0, f1, f2, t), bez(b0, b1, b2, t)

                def base(a, t=t, ef=ef, eb=eb):
                    w = (a + 1) / 2
                    lin = (A + uf * (a * HW)) * (1 - t) + samp(pts, rail_s(a)) * t
                    cor = (b0 * (1 - w) + f0 * w) * (1 - t) + (b2 * (1 - w) + f2 * w) * t
                    return lin + eb * (1 - w) + ef * w - cor

                def nrm(a, e=e):
                    return (nA * (1 - e) + samp(nr, rail_s(a)) * e).normalized()

                out.append(ring(base, nrm, lambda a, e=e: HD + (samp(dp, rail_s(a)) - EMB - 0.0015 - HD) * e))
            return xa, out

        xl, left = corner(-1)
        xr, right = corner(1)
        mid = []
        for k in range(1, 28):
            x = -xl + (xl + xr) * k / 28
            n = pr.gn(x, HEAD_Y)
            n = Vector((0.0, n.y, n.z)).normalized()
            u = Vector((1, 0, 0)).cross(n).normalized()
            u = -u if u.y < 0 else u
            c = Vector((x, HEAD_Y, pr.gz(x, HEAD_Y)))
            mid.append(ring(lambda a, c=c, u=u: c + u * (a * HW), lambda a, n=n: n, lambda a: HD))
        loft(b, left[::-1] + mid + right, mi=lambda k, i: PS, caps=(None, None))

    def structure(b):
        rails = {}
        for sx in (-1, 1):
            pts, nr, ws = [], [], []
            for y in (1.20, 1.14, 1.07, 1.0, 0.86, 0.72, 0.58, 0.46, 0.36, 0.26, 0.12, -0.04, -0.20, -0.36, -0.50, -0.62, -0.72, -0.82):
                r = pr.rail(y)
                if r is None:
                    continue
                c, n, wd = r
                pts.append(Vector((sx * c.x, c.y, c.z)))
                nr.append(Vector((sx * n.x, n.y, n.z)))
                ws.append(min(max(wd + 0.03, 0.085), 0.125))
            if len(pts) > 3:
                for _ in range(2):
                    pts = [pts[0]] + [(pts[k - 1] + pts[k] * 2 + pts[k + 1]) / 4 for k in range(1, len(pts) - 1)] + [pts[-1]]
                    nr = [nr[0]] + [(nr[k - 1] + nr[k] * 2 + nr[k + 1]).normalized() for k in range(1, len(nr) - 1)] + [nr[-1]]
                    ws = [ws[0]] + [(ws[k - 1] + ws[k] * 2 + ws[k + 1]) / 4 for k in range(1, len(ws) - 1)] + [ws[-1]]
                # the foot turns down and inboard and ends under the dash top, inside the skin
                t = (pts[0] - pts[1]).normalized()
                p0 = pts[0]
                p1, p2 = p0 + t * 0.10, p0 + t * 0.13 + Vector((-sx * 0.03, 0.0, -0.10))
                for k in range(1, 5):
                    f = k / 4
                    pts.insert(0, p0 * (1 - f) ** 2 + p1 * 2 * f * (1 - f) + p2 * f * f)
                    nr.insert(0, nr[0])
                    ws.insert(0, ws[0])
                pts, nr, ws = refine(pts), [n.normalized() for n in refine(nr)], refine(ws)
                dp = [0.07 + 0.015 * min(1.0, max(0.0, (p.y - 0.30) / 0.12)) for p in pts]
                # ahead of the door pillar this is the slim diagonal pillar between the quarter glass and
                # the windscreen; behind it, the cant rail
                for k, p in enumerate(pts):
                    f = min(1.0, max(0.0, (p.y - A_SLIM_Y) / 0.22))
                    f = f * f * (3 - 2 * f)
                    ws[k] += (max(ws[k] - 0.026, 0.064) - ws[k]) * f
                    dp[k] += (0.050 - dp[k]) * f
                beam(b, pts, nr, ws, dp, mi=PS, caps=(PS, PS), rnd=True)
                rails[sx] = (pts, nr, dp)
        header(b, rails)
        door_pillar(b, rails)
        ys = [HEAD_Y - 0.02 - k * (HEAD_Y - 0.02 - HOOP_Y) / 12 for k in range(13)]
        # Three upholstered roof pads with a recessed reading light in each
        # side channel. Sample the roof at every station to follow the crown.
        for x, width, depth in ((0, .258, .047), (-.218, .163, .037), (.218, .163, .037)):
            pts = [Vector((x, y, pr.gz(x, y))) for y in ys]
            nr = [pr.gn(x, y) for y in ys]
            beam(b, pts, nr, width, depth, mi=HL, caps=(HL, HL), rnd=True)
        for sx in (-1, 1):
            x = sx*.218
            pts = [Vector((x, y, pr.gz(x, y))) for y in (.204, .12, .03, -.065)]
            ns = [pr.gn(x, p.y) for p in pts]
            beam(b, [p+n*.031 for p,n in zip(pts,ns)], ns, .039, .011, mi=GB, caps=(GB,GB), rnd=True)
            beam(b, [p+n*.040 for p,n in zip(pts,ns)][1:3], ns[1:3], .009, .003, mi=GUIDE, caps=(GUIDE,GUIDE))
        hoop = []
        for k in range(15):
            x = -0.56 + k * 1.12 / 14
            hoop.append((Vector((x, HOOP_Y, pr.gz(x, HOOP_Y))), pr.gn(x, HOOP_Y)))
        beam(b, refine([p for p, n in hoop]), [n.normalized() for n in refine([n for p, n in hoop])], 0.14, 0.07, mi=HL, caps=(None, None), rnd=True)
        # B-pillar trim: one clean pressing from the cant rail down to the sill, never twisting
        for sx in (-1, 1):
            pts = []
            top = pr.rail(HOOP_Y + 0.10)
            if top is not None:
                pts.append(Vector((sx * (top[0].x - 0.012), top[0].y, top[0].z - 0.012)))
            for z in (1.00, 0.94, 0.88, 0.80, 0.70, 0.58, 0.46, 0.335):
                f = min(1.0, max(0.0, (z - 0.84) / 0.22))
                y = HOOP_Y + 0.17 - 0.075 * f * f * (3 - 2 * f)
                p, n, kd = pr.cast((sx * 0.30, y, z), (sx, 0, 0), 1.2)
                if p is None:
                    continue
                pts.append(Vector((sx * (abs(p.x) - 0.030), y, z)))
            if len(pts) > 3:
                for _ in range(3):
                    pts = [pts[0]] + [(pts[k - 1] + pts[k] * 2 + pts[k + 1]) / 4 for k in range(1, len(pts) - 1)] + [pts[-1]]
                nr = []
                for k in range(len(pts)):
                    t = (pts[min(k + 1, len(pts) - 1)] - pts[max(k - 1, 0)]).normalized()
                    n = Vector((-sx, 0, 0))
                    n = (n - t * n.dot(t)).normalized()
                    nr.append(n)
                beam(b, refine(pts), [n.normalized() for n in refine(nr)], 0.16, 0.050, mi=PS, embed=0.0, caps=(PS, PS), rnd=True)
    part(bm, structure, 0.0, 1)

    def skylight(b):
        # Follow the inside of the twin glass panels with a single inward face.
        # The cockpit camera hides the exterior glass (including its dark coating).
        for sx in (-1, 1):
            rows = []
            for i in range(21):
                y = -.635 + .985*i/20
                row = []
                for j in range(12):
                    x = sx*(.19 + .42*j/11)
                    row.append((x, y, pr.gz(x, y) - .011))
                rows.append(row)
            strip(b, rows, TINT)
    part(bm, skylight, 0.0)

    def housing(b):
        """The driver-assist camera housing at the top of the windscreen. There is no rear-view mirror.

        A gloss wedge lies under the glass ahead of the header, deep at the back and running out to a chisel edge
        forward, with bevelled sides. A flat dark plate hangs on its cut-off rear end, turned a little toward the
        driver, and one neck carries it to the roof spine (reference/CABIN.md).
        """
        y0 = HEAD_Y + CAM_Y
        zg = lambda x, y: pr.gz(x, y) - 0.005
        secs = []
        for k in range(15):
            t = k / 14
            y = y0 + CAM_L * t
            th = max(CAM_T * (1 - t) ** 0.8, 0.0015)
            f = min(1.0, t / 0.8)
            hw = CAM_W0 + (CAM_W1 - CAM_W0) * f * f * (3 - 2 * f)
            hb = max(hw - 0.55 * th, hw * 0.45)
            zt = min(zg(-hw, y), zg(hw, y), zg(0.0, y))
            secs.append([(-hw, y, zt), (hw, y, zt), (hw, y, zt - th * 0.25), (hb, y, zt - th), (-hb, y, zt - th), (-hw, y, zt - th * 0.25)])
        loft(b, secs, mi=lambda k, i: GB, caps=(GB, GB))
        zu = secs[0][3][2]
        # the plate
        yw, tl = math.radians(CAM_YAW), math.radians(CAM_TILT)
        nrm = Vector((-math.sin(yw) * math.cos(tl), -math.cos(yw) * math.cos(tl), -math.sin(tl)))
        ux = Vector((math.cos(yw), -math.sin(yw), 0.0))
        uz = nrm.cross(ux).normalized()
        uz = -uz if uz.z < 0 else uz
        c = Vector((CAM_OFF, y0 - 0.020, zu + CAM_PH + 0.004))
        slab(b, c, ux, uz, nrm, CAM_PW, CAM_PH, 0.007, 0.020, GB, AL, lip=0.0, n=4)
        # the neck: a wide stub out of the roof spine, narrowing to the plate
        zr = pr.gz(0.0, HEAD_Y) - 0.040
        zh = c.z + CAM_PH * 0.5
        zn = max(zr - 0.050, zh + 0.012)
        prism(b, [(-0.044, zr), (0.044, zr), (0.044, zn + 0.020), (0.022, zn), (0.022 + CAM_OFF * 0.5, zh), (-0.022 + CAM_OFF * 0.5, zh), (-0.022, zn), (-0.044, zn + 0.020)], "y", y0 - 0.055, y0 - 0.012, mi=TB)
    part(bm, housing, 0.003, 2)

    def bulkhead(b):
        for sx in (-1, 1):
            quad(b, [(sx * 0.16, BULK_Y + 0.0135, 0.36), (sx * 0.86, BULK_Y + 0.0135, 0.36), (sx * 0.86, BULK_Y - 0.030, BULK_Z - 0.03), (sx * 0.16, BULK_Y - 0.030, BULK_Z - 0.03)][::-sx], SU)
        prism(b, [(BULK_Y - 0.030, BULK_Z - 0.004), (BULK_Y - 0.105, BULK_Z - 0.004), (BULK_Y - 0.105, BULK_Z + 0.016), (BULK_Y - 0.030, BULK_Z + 0.016)], "x", -0.94, 0.94, mi=SU)
    part(bm, bulkhead, 0.006, 2)

    def partition(b):
        # a pane with two faces and an edge: the game draws one side of a face, and a single sheet facing the
        # cabin is not there at all when seen from the open trunk
        y = BULK_Y - 0.07
        fans = []
        for yy in (y, y - PART_T):
            O = Vector((0.0, yy, BULK_Z))
            vs = []
            for k in range(103):
                th = math.radians(-12 + 204 * k / 102)
                d = Vector((math.cos(th), 0.0, math.sin(th)))
                p, n, kind = pr.cast(O, d, 2.0)
                t = ((p - O).length - 0.022) if p is not None else 1.0
                vs.append(b.verts.new(O + d * t))
            vc = b.verts.new(O)
            for v0, v1 in zip(vs, vs[1:]):
                b.faces.new((vc, v0, v1)).material_index = GD
            fans.append([vc] + vs + [vc])
        for k in range(len(fans[0]) - 1):
            b.faces.new((fans[0][k], fans[0][k + 1], fans[1][k + 1], fans[1][k])).material_index = GD
    part(bm, partition, 0.0, 1)

    def canopy(b):
        """A fixed inner roof from the top of the partition forward into the hoop, under the trunk lid's glass.

        The lid reaches 31 cm forward of the partition, over the seats' heads. Without this, lifting the lid opens
        the cabin: you look down past the tank at the seats. It hugs the lid 22 mm down, like the partition's edge,
        and runs sideways into the cant rails. Dark glass on top, headliner underneath."""
        lid_v, lid_p = [], []
        for n in ("trunk", "glass_trunk"):
            o = bpy.data.objects.get(n)
            if o and o.type == "MESH":
                k = len(lid_v)
                lid_v += [o.matrix_world @ v.co for v in o.data.vertices]
                lid_p += [tuple(i + k for i in pl.vertices) for pl in o.data.polygons]
        if not lid_p:
            return
        lid = BVHTree.FromPolygons(lid_v, lid_p)
        y0, y1 = BULK_Y - 0.07 - PART_T - 0.004, HOOP_Y - 0.015
        ny, nx = 8, 22
        top, bot = [], []
        for j in range(ny + 1):
            O = Vector((0.0, y0 + (y1 - y0) * j / ny, BULK_Z))
            on = []
            for k in range(141):
                th = math.radians(20 + k)
                d = Vector((math.cos(th), 0.0, math.sin(th)))
                p, n, kind = pr.cast(O, d, 2.0)
                h = lid.ray_cast(O, d, 2.0)
                if p is not None and h[0] is not None and (h[0] - p).length < 0.002:
                    on.append((th, (p - O).length))
            if not on:
                return
            a0, a1 = on[0][0] - CANOPY_SIDE / on[0][1], on[-1][0] + CANOPY_SIDE / on[-1][1]
            rt, rb = [], []
            for i in range(nx + 1):
                th = a0 + (a1 - a0) * i / nx
                d = Vector((math.cos(th), 0.0, math.sin(th)))
                p, n, kind = pr.cast(O, d, 2.0)
                t = (p - O).length if p is not None else 0.5
                rt.append(b.verts.new(O + d * (t - 0.022)))
                rb.append(b.verts.new(O + d * (t - 0.022 - PART_T)))
            top.append(rt)
            bot.append(rb)
        for j in range(ny):
            for i in range(nx):
                b.faces.new((top[j][i], top[j][i + 1], top[j + 1][i + 1], top[j + 1][i])).material_index = GD
                b.faces.new((bot[j][i], bot[j + 1][i], bot[j + 1][i + 1], bot[j][i + 1])).material_index = HL
        ring = [(j, 0) for j in range(ny)] + [(ny, i) for i in range(nx)] + [(j, nx) for j in range(ny, 0, -1)] + [(0, i) for i in range(nx, 0, -1)]
        for (j0, i0), (j1, i1) in zip(ring, ring[1:] + ring[:1]):
            b.faces.new((top[j0][i0], top[j1][i1], bot[j1][i1], bot[j0][i0])).material_index = GD
    part(bm, canopy, 0.0, 1)

    def sides(b):
        for sx in (-1, 1):
            for y0, y1, ny, zlo in ((BULK_Y - 0.06, -0.340, 12, STEP_Z - 0.03), (0.862, 1.44, 12, FLOOR - 0.012)):
                xs, oks = [], []
                for j in range(ny + 1):
                    y = y0 + (y1 - y0) * j / ny
                    rx, ro = [], []
                    for i in range(25):
                        z = zlo + (1.17 - zlo) * i / 24
                        p, n, kind = pr.cast((sx * 0.30, y, z), (sx, 0, 0), 1.5)
                        x = (abs(p.x) - 0.030) if p is not None else 0.95
                        # the footwell's panel stays inboard of the front thruster's fairing, which reaches in to 0.955
                        rx.append(min(max(x, 0.62), 0.96 if y0 < 0 else 0.944))
                        # past the pillar foot the dash top closes the side; above it the rays only find the scuttle
                        ro.append(kind == "B" and x > 0.625 and z < 1.12 and not (y > 1.12 and z > DASH_TOP - 0.006))
                    xs.append(rx)
                    oks.append(ro)
                # a trim panel is a smooth pressing: iron out the dents the shell behind it has, only ever inward
                for _ in range(6):
                    nx = [r[:] for r in xs]
                    for j in range(ny + 1):
                        for i in range(25):
                            nb = [xs[jj][ii] for jj, ii in ((j - 1, i), (j + 1, i), (j, i - 1), (j, i + 1)) if 0 <= jj <= ny and 0 <= ii < 25]
                            nx[j][i] = min(xs[j][i], sum(nb) / len(nb) + 0.002)
                    xs = nx
                grid = []
                for j in range(ny + 1):
                    y = y0 + (y1 - y0) * j / ny
                    grid.append([(b.verts.new((sx * xs[j][i], y, zlo + (1.17 - zlo) * i / 24)), oks[j][i]) for i in range(25)])
                for j in range(ny):
                    for i in range(24):
                        q = (grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i])
                        if sum(1 for v, ok in q if ok) >= 3:
                            b.faces.new([v for v, ok in q]).material_index = PS
        for v in [v for v in b.verts if not v.link_faces]:
            b.verts.remove(v)
    part(bm, sides, 0.0, 1)

    def trunk(b):
        import rd_interior as RI
        rc, rr = Vector(RI.REAR_C), RI.REAR_R
        secs = []
        for j in range(23):
            y = BULK_Y - 0.05 - j * 0.05
            O = Vector((0.0, y, 0.86))
            zf = 0.40 if y > rc.y - rr - 0.02 else 0.47
            half = []
            for k in range(61):
                th = math.radians(3.0 * k)
                d = Vector((math.sin(th), 0.0, -math.cos(th)))
                p, n, kind = pr.cast(O, d, 2.0)
                if kind == "G" and k > 20 and abs(n.normalized().z) > 0.55:
                    break
                q = (O + d * ((p - O).length - 0.026)) if p is not None else (O + d * 3.0)
                if q.z < 0.70 and q.x > 0.56:
                    q = O + d * (0.56 / d.x)
                if q.z < zf:
                    q = O + d * ((zf - O.z) / d.z)
                half.append(q)
            half = resample(half, 34)
            secs.append([Vector((-q.x, q.y, q.z)) for q in half[::-1]] + half[1:])
        rings = strip(b, secs, C)
        b.faces.new(rings[-1]).material_index = C
        u0, w0 = (rr + 0.022) * math.cos(math.radians(195)), (rr + 0.022) * math.sin(math.radians(195))
        cov = []
        for k in range(9):
            th = math.radians(195 + 72 * k / 8)
            cov.append([(-0.66, rc.y + (rr + 0.022) * math.cos(th), rc.z + (rr + 0.022) * math.sin(th)), (0.66, rc.y + (rr + 0.022) * math.cos(th), rc.z + (rr + 0.022) * math.sin(th))])
        strip(b, cov, C)
        quad(b, [(-0.66, rc.y + u0, rc.z + w0), (0.66, rc.y + u0, rc.z + w0), (0.66, rc.y + u0 - 0.035, 0.47), (-0.66, rc.y + u0 - 0.035, 0.47)], C)
        quad(b, [(-0.10, -1.80, 0.4712), (0.10, -1.80, 0.4712), (0.10, -1.83, 0.4712), (-0.10, -1.83, 0.4712)], TB)
    part(bm, trunk, 0.0, 1)

    pr.tuck(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # recalculation guesses at open sheets: the side panels, the trunk liner and the partition came out facing the
    # shell, which the game does not draw
    face_toward(bm, cabin_side, tol=0.15, open_only=True)
    for f in bm.faces:
        if f.material_index == TINT and f.normal.z > 0:
            f.normal_flip()
    return new_obj("interior", bm, TUB_MATS, angle=35)


# ---------------------------------------------------------------- facing, and the glass surrounds


def cabin_side(c):
    """The way a trim surface at c has to face to be seen: into the cabin, or into the trunk behind the bulkhead."""
    if c.y < BULK_Y - 0.10:
        return Vector((0.0, c.y, 0.80)) - c
    return Vector((0.0, min(max(c.y, -0.45), 0.45), 0.75)) - c


def face_toward(bm, want, tol=0.0, open_only=False):
    """Turn each connected piece of a mesh to face the way want(centre) points.

    The game draws one side of every face, so a trim sheet that faces away from the driver is simply not there, and
    Blender's own normal recalculation cannot know which side of an open sheet is the cabin. With open_only, closed
    solids are left as they are; tol is how far (0..1) a piece must face the wrong way before it is turned.
    """
    bm.normal_update()
    left = set(bm.faces)
    while left:
        f0 = left.pop()
        isle, stack = [f0], [f0]
        while stack:
            f = stack.pop()
            for e in f.edges:
                for g in e.link_faces:
                    if g in left:
                        left.discard(g)
                        isle.append(g)
                        stack.append(g)
        if open_only and not any(len(e.link_faces) == 1 for f in isle for e in f.edges):
            continue
        area = sum(f.calc_area() for f in isle)
        score = 0.0
        for f in isle:
            w = Vector(want(f.calc_center_median()))
            if w.length > 1e-9:
                score += f.calc_area() * f.normal.dot(w.normalized())
        if score < -tol * area:
            bmesh.ops.reverse_faces(bm, faces=isle)
    bm.normal_update()


def glass_surround(name, win=0.030, wout=0.060, inset=0.006, wide=None, skirt=None):
    """A dark band round the edge of every pane in a glass object, just inside the glass: the printed border of a real car's glass.

    From the cabin it hides the painted edge of the body's opening, which otherwise shows as a bright line round every
    window. Returns quads that face into the car. wide(point, outward) may return a broader inner width for some edges."""
    o = bpy.data.objects.get(name)
    if not o or o.type != "MESH":
        return []
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bm.transform(o.matrix_world)
    bm.normal_update()
    tree = BVHTree.FromBMesh(bm)
    nxt = {}
    for e in bm.edges:
        if len(e.link_faces) == 1:
            for v in e.verts:
                nxt.setdefault(v, []).append(e)
    quads, seen = [], set()
    for e0 in [e for e in bm.edges if len(e.link_faces) == 1]:
        if e0 in seen:
            continue
        loop, edges, v, e = [], [], e0.verts[0], e0
        while e not in seen:
            seen.add(e)
            loop.append(v)
            edges.append(e)
            v = e.other_vert(v)
            e = next((x for x in nxt[v] if x not in seen), e)
        n = len(loop)
        if n < 8:
            continue
        P = [x.co.copy() for x in loop]
        N, T = [], []
        for i in range(n):
            nin = loop[i].normal.copy()
            if nin.dot(Vector((0.0, min(max(P[i].y, -1.4), 0.6), 0.70)) - P[i]) < 0:
                nin = -nin
            t = (P[(i + 1) % n] - P[i - 1]).cross(nin)
            if t.length < 1e-9:
                t = Vector((0, 0, 1))
            t.normalize()
            if t.dot(edges[i].link_faces[0].calc_center_median() - P[i]) > 0:
                t = -t
            N.append(nin)
            T.append(t)
        for _ in range(2):
            T = [(T[i - 1] + T[i] * 2 + T[(i + 1) % n]).normalized() for i in range(n)]
            N = [(N[i - 1] + N[i] * 2 + N[(i + 1) % n]).normalized() for i in range(n)]
        ws = [(wide(P[i], T[i]) if wide else None) or win for i in range(n)]
        for _ in range(6):
            ws = [max(win, (ws[i - 1] + ws[i] * 2 + ws[(i + 1) % n]) / 4) for i in range(n)]
        wo = [(skirt(P[i], T[i]) if skirt else None) or wout for i in range(n)]
        for _ in range(6):
            wo = [max(wout, (wo[i - 1] + wo[i] * 2 + wo[(i + 1) % n]) / 4) for i in range(n)]
        rows = []
        for i in range(n):
            wi = ws[i]
            cabin = Vector((0.0, min(max(P[i].y, -1.4), 0.6), 0.45))
            row = []
            def stand(q):
                # off the glass along its own normal there, not the edge's: the two differ where a pane turns under
                near = tree.find_nearest(q, 0.03)
                nl = near[1].normalized() if near[1] is not None else N[i]
                return q + (nl if nl.dot(cabin - q) > 0 else -nl) * inset

            if wi > win * 1.3:
                # a deep band: walk up the glass in short steps, each laid on the surface where it stands. A straight
                # step falls short wherever the pane turns under at its edge, as the windscreen does along its foot
                q, walk = P[i].copy(), []
                for step in range(6):
                    near = tree.find_nearest(q, 0.05)
                    nl = near[1].normalized() if near[1] is not None else N[i]
                    d = -T[i] - nl * (-T[i]).dot(nl)
                    if d.length < 0.2:
                        d = (cabin - q) - nl * (cabin - q).dot(nl)
                    hit = tree.find_nearest(q + d.normalized() * wi / 6, 0.05)
                    q = hit[0] if hit[0] is not None else q + d.normalized() * wi / 6
                    walk.append(stand(q))
                row = [walk[5], walk[3], walk[1]]
            else:
                for k in (1.0, 0.66, 0.33):
                    tg = P[i] - T[i] * wi * k
                    hit = tree.find_nearest(tg, 0.06)
                    row.append(stand(hit[0] if hit[0] is not None else tg))
            # past the pane's edge the band stays close under the shell: leaning it into the car opens a gap behind it
            row += [P[i] + N[i] * inset, P[i] + T[i] * wo[i] + N[i] * (inset + 0.004)]
            rows.append(row)
        for i in range(n):
            a, c = rows[i], rows[(i + 1) % n]
            for k in range(4):
                q = [a[k], a[k + 1], c[k + 1], c[k]]
                nq = (q[2] - q[0]).cross(q[3] - q[1])
                mid = (q[0] + q[1] + q[2] + q[3]) / 4
                if nq.dot(Vector((0.0, min(max(mid.y, -1.4), 0.6), 0.45)) - mid) < 0:
                    q.reverse()
                quads.append(q)
    bm.free()
    return quads


def add_quads(o, quads, mat):
    """Add loose quads to an object's mesh in one of its materials."""
    if not o or not quads:
        return
    names = [m.name for m in o.data.materials]
    if mat not in names:
        o.data.materials.append(bpy.data.materials.get(mat) or globals()["mat"](mat))
        names.append(mat)
    bm = bmesh.new()
    bm.from_mesh(o.data)
    inv = o.matrix_world.inverted()
    made = {}

    def vert(p):
        k = (round(p.x, 5), round(p.y, 5), round(p.z, 5))
        if k not in made:
            made[k] = bm.verts.new(inv @ p)
        return made[k]

    for q in quads:
        vs = [vert(p) for p in q]
        if len(set(vs)) == len(vs) and bm.faces.get(vs) is None:
            bm.faces.new(vs).material_index = names.index(mat)
    bm.to_mesh(o.data)
    bm.free()


def glass_surrounds():
    """Dark surrounds for the fixed glass (windscreen, quarter lights, roof panes) and the trunk lid's glass."""
    def base(pt, out):
        # the foot of the windscreen: a deep band, as on any car, hiding the scuttle ahead of the dash
        return 0.125 if pt.y > 1.30 and pt.z < 0.84 else None

    def foot(pt, out):
        # along the foot of the quarter lights and the windscreen's ends the band hangs down behind the dash's ends
        return 0.11 if pt.y > 0.80 and pt.z < 0.90 else None
    add_quads(bpy.data.objects.get("interior"), glass_surround("glass", wide=base, skirt=foot), "trim_black")
    add_quads(bpy.data.objects.get("trunk"), glass_surround("glass_trunk"), "trim_black")


# ---------------------------------------------------------------- door cards


def door_probe(sx):
    tag = "l" if sx < 0 else "r"
    dg = bpy.context.evaluated_depsgraph_get()
    vs, ps = [], []
    nd = 0
    for n in ("door_" + tag, "glass_door_" + tag):
        o = bpy.data.objects.get(n)
        if not o or o.type != "MESH":
            continue
        e = o.evaluated_get(dg)
        m = e.to_mesh()
        k = len(vs)
        vs += [o.matrix_world @ v.co for v in m.vertices]
        ps += [tuple(i + k for i in p.vertices) for p in m.polygons]
        if n.startswith("door_"):
            nd = len(ps)
        e.to_mesh_clear()
    t = BVHTree.FromPolygons(vs, ps) if ps else None

    def dx(y, z, kind=False):
        if t:
            h = t.ray_cast(Vector((sx * 0.5, y, z)), Vector((sx, 0, 0)), 1.0)
            if h[0] is not None:
                return (abs(h[0].x), h[2] < nd) if kind else abs(h[0].x)
        return (0.975, False) if kind else 0.975
    return dx


CARD = [
    (-0.362, 0.285, 0.855, 0.25),
    (-0.29, 0.285, 0.86, 0.8),
    (-0.18, 0.285, 0.865, 1.0),
    (0.00, 0.285, 0.865, 1.0),
    (0.20, 0.285, 0.86, 1.0),
    (0.40, 0.285, 0.845, 0.95),
    (0.56, 0.285, 0.825, 0.75),
    (0.68, 0.285, 0.80, 0.5),
    (0.745, 0.285, 0.76, 0.35),
    (0.880, 0.285, 0.74, 0.2),
]

K_GR, K_TB, K_RD, K_CA, K_LW, K_GB, K_SU, K_GL = range(8)

# The door card's trim, drawn on the door's inner face in (y, z), front is +y. Measured off Tesla's interior
# animation (reference/DOOR.md): the card is about 0.30 tall from the light pad's lower ledge to the glass line,
# and 2.8 times that long from the dash to the B-pillar.
CARD_Y0 = -0.42
POCKET_Z = (0.584, 0.719)       # the dark pocket's bottom and top edges, straight and parallel
# the pocket's outline, corners as (y, z, radius): a soft bend at the top front, a raked front, a tight nose low down
POCKET = [(CARD_Y0, POCKET_Z[0], 0.0), (CARD_Y0, POCKET_Z[1], 0.0), (0.180, POCKET_Z[1], 0.045), (0.312, POCKET_Z[0], 0.014)]
# The light grey pad round the pocket, as points its outer edge is drawn through, from the rear along the top,
# round the front and back along the bottom. Above the pocket it is a band that thins toward the rear; ahead of
# the pocket it is a wide soft chevron with a raked front edge and a rounded tip; below, a ledge that stops by
# the seat back.
PAD = [
    (CARD_Y0, 0.7250), (-0.250, 0.7255), (-0.110, 0.7290), (-0.020, 0.7370), (0.060, 0.7460), (0.130, 0.7520), (0.200, 0.7540),
    (0.250, 0.7500), (0.283, 0.7350), (0.306, 0.7080), (0.334, 0.6680), (0.360, 0.6280), (0.378, 0.6000), (0.384, 0.5830),
    (0.375, 0.5690), (0.352, 0.5610), (0.300, 0.5575), (0.150, 0.5570), (0.000, 0.5580), (-0.150, 0.5600), (-0.188, 0.5670),
    (-0.205, POCKET_Z[0]),
]
STRIP_Z = (0.764, 0.824)        # the carbon strip under the glass-line roll
CARD_D0, CARD_D1, CARD_D2 = 0.024, 0.034, 0.040     # how far each stands off the door: the dark card and pocket floor, the dark band above the pocket, the carbon
BAND_Y = (0.12, 0.27)           # the dark band above the pocket fades into the card between these, under the pad
PAD_H = (0.006, 0.20, 0.013)    # the pad's crown stands this far off the card: a base, a share of its width, and a cap
PAD_ROLL = 0.018                # how far in from its outer edge the pad starts to roll over
PAD_SINK = 0.0015               # the pad's outer edge is sunk this far into the card, so there is no gap under it
PAD_OVER = 0.003                # where the pad lies on the dark band, its crown stands at least this far over the band
# The light. A thin line at the pocket's lip and a bloom spreading out over the pad from it.
GLOW_LINE = (0.45, 0.0020)      # the line's share of the brightness at the lip, and how fast it dies away from the lip
GLOW_BLOOM = (0.016, 0.011, 0.034)    # the bloom's reach above the pocket, below it and ahead of it
GLOW_GAMMA = 2.2
GLOW_RED = (1.0, 0.004, 0.035)
PAD_GREY = (0.36, 0.36, 0.37)
PAD_LIT = (0.05, 0.003, 0.006)  # what the grey turns to under the lip's light, so the line stays red in daylight


def round_poly(pts, n=8):
    """A closed outline [(y, z, radius)] as a dense list of points, each corner rounded to its radius."""
    out = []
    m = len(pts)
    for i in range(m):
        q, a, c = Vector(pts[i][:2]), Vector(pts[i - 1][:2]), Vector(pts[(i + 1) % m][:2])
        r = pts[i][2]
        da, dc = a - q, c - q
        la, lc = da.length, dc.length
        da.normalize()
        dc.normalize()
        ang = da.angle(dc)
        if r <= 0 or ang > math.pi - 1e-3:
            out.append(q)
            continue
        t = min(r / math.tan(ang / 2), la * 0.45, lc * 0.45)
        rr = t * math.tan(ang / 2)
        cen = q + (da + dc).normalized() * (rr / math.sin(ang / 2))
        p0, p1 = q + da * t, q + dc * t
        a0 = math.atan2(p0.y - cen.y, p0.x - cen.x)
        dl = (math.atan2(p1.y - cen.y, p1.x - cen.x) - a0 + math.pi) % (2 * math.pi) - math.pi
        out += [cen + Vector((math.cos(a0 + dl * k / n), math.sin(a0 + dl * k / n))) * rr for k in range(n + 1)]
    return out


def catmull(pts, n=12):
    """A smooth open curve through the points [(y, z)]. Centripetal, so it does not overshoot at a tight turn."""
    P = [Vector(p[:2]) for p in pts]
    P = [P[0] * 2 - P[1]] + P + [P[-1] * 2 - P[-2]]
    out = []
    for i in range(1, len(P) - 2):
        p0, p1, p2, p3 = P[i - 1:i + 3]
        t1 = max((p1 - p0).length, 1e-9) ** 0.5
        t2 = t1 + max((p2 - p1).length, 1e-9) ** 0.5
        t3 = t2 + max((p3 - p2).length, 1e-9) ** 0.5
        for k in range(n):
            t = t1 + (t2 - t1) * k / n
            a1 = p0 * ((t1 - t) / t1) + p1 * (t / t1)
            a2 = p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
            a3 = p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
            b1 = a1 * ((t2 - t) / t2) + a2 * (t / t2)
            b2 = a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
            out.append(b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1)))
    out.append(P[-2].copy())
    return out


def ray_hit(p, d, line):
    """How far from p along d (both 2D) the open polyline is first met, or 0 if it is missed."""
    best = 0.0
    for a, c in zip(line, line[1:]):
        e = c - a
        den = d.x * e.y - d.y * e.x
        if abs(den) < 1e-12:
            continue
        ap = a - p
        t = (ap.x * e.y - ap.y * e.x) / den
        u = (ap.x * d.y - ap.y * d.x) / den
        if t > 1e-7 and -1e-6 <= u <= 1 + 1e-6 and (best == 0.0 or t < best):
            best = t
    return best


def pocket_path():
    """The pocket's lit lip as a run of points, from the rear along the top, down the raked front and back along the bottom.

    The points are close together where the pad's outline turns: down the front, round the nose, and at the end of the ledge."""
    pts = round_poly(POCKET, 40)
    pts = pts[1:] + [pts[0]]
    pts[0], pts[-1] = Vector((CARD[0][0], pts[0].y)), Vector((CARD[0][0], pts[-1].y))
    zmid = sum(POCKET_Z) / 2
    out = []
    for a, c in zip(pts, pts[1:]):
        ln = (c - a).length
        level = abs(c.y - a.y) < 1e-6
        t = 0.0
        while t < ln - 1e-4:
            q = a + (c - a) * (t / ln)
            out.append(q)
            if not level:
                t += 0.006
            elif q.y < zmid and -0.245 < q.x < -0.150:
                t += 0.004
            else:
                t += 0.014
    out.append(pts[-1])
    return out


def glow_textures():
    """The door light's two ramps, read by the same v: full light at v = 0, none by v = 1.

    door_glow.png is the light itself and door_pad.png the pad's own colour under it, which goes from grey to a dark red
    toward the lip. Each vertex of the pad picks its place on the ramps by how much light reaches it."""
    import os
    import numpy as np
    td = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + "/textures/"
    if os.path.exists(td + "door_glow.png") and os.path.exists(td + "door_pad.png"):
        return
    W, H = 8, 256
    v = ((np.arange(H) + 0.5) / H)[:, None, None]
    f = np.clip(1.0 - (v - 0.02) / 0.96, 0.0, 1.0) ** GLOW_GAMMA
    glow = f * np.array(GLOW_RED, dtype=np.float32)
    k = (1.0 - f) ** 1.5
    pad = k * np.array(PAD_GREY, dtype=np.float32) + (1.0 - k) * np.array(PAD_LIT, dtype=np.float32)
    for nm, lin in (("door_glow.png", glow), ("door_pad.png", pad)):
        px = np.ones((H, W, 4), dtype=np.float32)
        px[..., :3] = np.where(lin <= 0.0031308, lin * 12.92, 1.055 * np.maximum(lin, 1e-9) ** (1 / 2.4) - 0.055)   # the file holds sRGB
        im = bpy.data.images.new("_glow_tmp", W, H, alpha=False)
        im.pixels.foreach_set(px.ravel())
        im.filepath_raw = td + nm
        im.file_format = "PNG"
        im.save()
        bpy.data.images.remove(im)


def card_at(y):
    """The card's bottom, top and depth factor at y, eased between the rows of CARD."""
    def raw(yy):
        yy = min(max(yy, CARD[0][0]), CARD[-1][0])
        for a, c in zip(CARD, CARD[1:]):
            if yy <= c[0]:
                t = (yy - a[0]) / (c[0] - a[0])
                return [a[i] + (c[i] - a[i]) * t for i in (1, 2, 3)]
        return list(CARD[-1][1:])
    acc = [0.0, 0.0, 0.0]
    for d, w in ((-0.04, 1), (-0.02, 2), (0.0, 2), (0.02, 2), (0.04, 1)):
        acc = [u + v * w / 8 for u, v in zip(acc, raw(y + d))]
    return acc


DOOR_EDGE_IN = 0.005            # the card stops this far inside the door's own outline
DOOR_SHUT_SINK = 0.003          # the shut face runs this far into the door's panel, so no slot is left along the join


def door_outline(sx):
    """The straight runs of the door's outline seen from the side, as (point, outward normal) pairs in (y, z).

    The door is a leaning four-sided panel with a kink at the front of the belt line. Its top edge, under the glass,
    is left out: the liner deals with that."""
    from mathutils.geometry import convex_hull_2d
    o = bpy.data.objects.get("door_" + ("l" if sx < 0 else "r"))
    if not o or o.type != "MESH":
        return []
    pts = [(o.matrix_world @ v.co).yz for v in o.data.vertices]
    hull = [pts[i] for i in convex_hull_2d(pts)]
    # drop the corners that only round off a straight run
    k = 0
    while k < len(hull) and len(hull) > 3:
        a, q, c = hull[k - 1], hull[k], hull[(k + 1) % len(hull)]
        d = (c - a).normalized()
        if abs((q - a).x * d.y - (q - a).y * d.x) < 0.002:
            hull.pop(k)
            k = max(k - 1, 0)
        else:
            k += 1
    cen = sum(hull, Vector((0.0, 0.0))) / len(hull)
    out = []
    for a, c in zip(hull, hull[1:] + hull[:1]):
        d = c - a
        if d.length < 0.06:
            continue
        n = Vector((d.y, -d.x)).normalized()
        if n.dot(a - cen) < 0:
            n = -n
        if n.y < 0.8:
            out.append((a, n))
    return out


def door_fit(bm, sx):
    """Make the card and the liner one solid with the door. Returns what is left over, for the body.

    The card was a loose sheet standing 1 to 6 cm off the door and reaching up to 11 cm past the door's front and
    rear edges. With the door up, the slot between the two showed daylight, and from outside the overhang was not
    there at all, because the game draws one side of each face.

    Now the card is cut off just inside the door's outline, and every free edge of the card and of the liner gets
    a shut face: a strip from that edge straight back into the door's panel, facing out of the solid. The pieces
    cut off stay on the body as jamb trim (the caller adds them to interior), so the closed cabin looks as before."""
    jamb = None
    for a, n in door_outline(sx):
        co = Vector((0.0, a.x, a.y)) - Vector((0.0, n.x, n.y)) * DOOR_EDGE_IN
        no = Vector((0.0, n.x, n.y))
        geom = list(bm.verts) + list(bm.edges) + list(bm.faces)
        bmesh.ops.bisect_plane(bm, geom=geom, dist=0.00005, plane_co=co, plane_no=no, clear_inner=False, clear_outer=False)
        off = [f for f in bm.faces if (f.calc_center_median() - co).dot(no) > 0 and f.material_index != K_GL]
        if not off:
            continue
        bm.faces.index_update()
        cut = bm.copy()
        cut.faces.ensure_lookup_table()
        idx = {f.index for f in off}
        bmesh.ops.delete(cut, geom=[f for f in cut.faces if f.index not in idx], context="FACES")
        bmesh.ops.delete(bm, geom=off, context="FACES")
        if jamb is None:
            jamb = cut
        else:
            merge(jamb, cut)
    o = bpy.data.objects.get("door_" + ("l" if sx < 0 else "r"))
    if o and o.type == "MESH":
        db = bmesh.new()
        db.from_mesh(o.data)
        db.transform(o.matrix_world)
        tree = BVHTree.FromBMesh(db)
        bm.normal_update()
        made = {}

        def sunk(v):
            if v not in made:
                loc, nor, _, dist = tree.find_nearest(v.co)
                d = (loc - v.co).normalized() if dist > 1e-5 else -nor
                made[v] = bm.verts.new(loc + d * DOOR_SHUT_SINK)
            return made[v]

        for e in [e for e in bm.edges if len(e.link_faces) == 1 and e.link_faces[0].material_index != K_GL]:
            l = e.link_loops[0]
            a, c = l.link_loop_next.vert, l.vert
            try:
                bm.faces.new((a, c, sunk(c), sunk(a))).material_index = K_TB
            except ValueError:
                pass
        db.free()
        bm.normal_update()
    return jamb


def add_trim(o, src, mats):
    """Add the faces of a bmesh to an object's mesh, keeping each face's material by name."""
    if not o or src is None:
        return
    names = [m.name for m in o.data.materials]
    bm = bmesh.new()
    bm.from_mesh(o.data)
    inv = o.matrix_world.inverted()
    uv = bm.loops.layers.uv.verify()
    vs = {v: bm.verts.new(inv @ v.co) for v in src.verts}
    for f in src.faces:
        mn = mats[f.material_index]
        if mn not in names:
            o.data.materials.append(bpy.data.materials.get(mn) or mat(mn))
            names.append(mn)
        g = bm.faces.new([vs[v] for v in f.verts])
        g.material_index = names.index(mn)
        g.smooth = True
        ax = max(range(3), key=lambda i: abs(f.normal[i]))
        i, j = [(1, 2), (0, 2), (0, 1)][ax]
        for lp in g.loops:
            lp[uv].uv = (lp.vert.co[i] * UV_TILES, lp.vert.co[j] * UV_TILES)
    bm.to_mesh(o.data)
    bm.free()
    src.free()


def build_door_card(name, sx, pr=None):
    bm = bmesh.new()
    dx = door_probe(sx)
    glow_textures()
    zB, zT = POCKET_Z
    zmid = (zB + zT) / 2

    def ease(t):
        t = min(1.0, max(0.0, t))
        return t * t * (3 - 2 * t)

    # The door's inner face leans in toward the glass, and the card stands off its innermost point. That point is
    # read finely and smoothed along the door: read coarsely it jumps by millimetres from one station to the next,
    # and every jump is a crease down the card.
    sy0 = CARD[0][0] - 0.02
    sk = []
    for i in range(int(round((CARD[-1][0] + 0.02 - sy0) / 0.01)) + 1):
        zb, zt, _ = card_at(sy0 + 0.01 * i)
        sk.append(min(dx(sy0 + 0.01 * i, zb + (zt - zb) * j / 200) for j in range(201)))
    for _ in range(3):
        sk = [sk[0]] + [(sk[i - 1] + sk[i] * 2 + sk[i + 1]) / 4 for i in range(1, len(sk) - 1)] + [sk[-1]]

    def at(y, z, dep):
        """The point of the card at (y, z) that stands dep off the door."""
        t = min(max((y - sy0) / 0.01, 0.0), len(sk) - 1.001)
        i = int(t)
        xm = sk[i] + (sk[i + 1] - sk[i]) * (t - i)
        return (sx * (min(dx(y, z), xm + 0.05) - 0.006 - dep * card_at(y)[2]), y, z)

    def band(y, z):
        """How far the dark band above the pocket stands off the card at (y, z). It rises at the pocket's top edge."""
        return (CARD_D1 - CARD_D0) * (1.0 - ease((y - BAND_Y[0]) / (BAND_Y[1] - BAND_Y[0]))) * min(1.0, max(0.0, (z - zT - 0.001) / 0.004))

    def v_of(i):
        return 1.0 - min(1.0, max(i, 1e-6)) ** (1.0 / GLOW_GAMMA)

    def section(y):
        """One cut through the dark card at y, bottom to top: (z, depth, material of the band above)."""
        zb, zt, k = card_at(y)
        cb, ct = STRIP_Z
        z0 = zb + 0.10
        d1 = CARD_D0 + band(y, zT + 0.02)
        pts = [(zb, 0.004, K_CA), (zb + 0.03, 0.020, K_CA), (zb + 0.07, 0.022, K_SU)]
        pts += [(z0 + (zT + 0.001 - z0) * i / 9, CARD_D0, K_SU) for i in range(10)]
        pts += [(zT + 0.005, d1, K_SU), (0.742, d1, K_SU), (cb - 0.004, d1, K_SU), (cb, CARD_D2, K_CA), (ct, CARD_D2, K_SU),
                (ct + 0.004, 0.037, K_SU), (zt - 0.006, 0.034, K_SU), (zt, 0.004, K_SU)]
        # nothing may stand above the card's own top edge, which drops toward the front
        out, zlast = [], zb
        for i, (z, d, m) in enumerate(pts):
            z = max(min(z, zt - 0.008) if i < len(pts) - 2 else z, zlast)
            zlast = z
            out.append((z, d, m))
        return out

    def lamp(p, level):
        """The light at a point of the pocket's lip: how bright it is there and how far its bloom reaches.

        It runs round the pocket as a C: along the top edge (fading toward the rear), round the bend and down the
        raked front, where it blooms widest, round the nose and back along the bottom edge, dimmer."""
        if not level:
            return 1.0, GLOW_BLOOM[2]
        if p.y > zmid:
            front = ease((p.x - 0.02) / 0.14)
            br, reach = 1.0 - 0.65 * ease((-0.03 - p.x) / 0.27), GLOW_BLOOM[0]
        else:
            front = ease((p.x - 0.17) / 0.11)
            br, reach = 0.55 - 0.15 * ease((0.0 - p.x) / 0.20), GLOW_BLOOM[1]
        return br + (1.0 - br) * front, reach + (GLOW_BLOOM[2] - reach) * front

    def card(b):
        gl = b.verts.layers.float.new("glow")
        # the dark card under everything
        ys = [CARD[0][0] + 0.01 * i for i in range(int(round((0.45 - CARD[0][0]) / 0.01)) + 1)]
        ys += [0.45 + (CARD[-1][0] - 0.45) * i / 20 for i in range(1, 21)]
        rings, mats = [], None
        for y in ys:
            sec = section(y)
            mats = [m for _, _, m in sec]
            ring = []
            for z, dep, _ in sec:
                v = b.verts.new(at(y, z, dep))
                v[gl] = 1.0
                ring.append(v)
            rings.append(ring)
        for k in range(len(rings) - 1):
            for i in range(len(mats) - 1):
                q = (rings[k][i], rings[k][i + 1], rings[k + 1][i + 1], rings[k + 1][i])
                if (q[0].co - q[1].co).length < 1e-6 and (q[3].co - q[2].co).length < 1e-6:
                    continue
                b.faces.new(q).material_index = mats[i]

        # the pad: a strip laid round the pocket's lip, each station a row of points from the lip out to the pad's edge
        path = pocket_path()
        outer = catmull(PAD, 16)
        n = len(path)
        rows, wide = [], []
        for i, p in enumerate(path):
            t = (path[min(i + 1, n - 1)] - path[max(i - 1, 0)]).normalized()
            out = Vector((-t.y, t.x))
            w = ray_hit(p, out, outer)
            level = abs(t.y) < 1e-3
            br, reach = lamp(p, level)
            wide.append(w)
            if w < 1e-5:
                rows.append(None)
                continue
            thin = min(1.0, w / 0.005)
            hp = min(PAD_H[2], PAD_H[0] + PAD_H[1] * w) * thin
            r = min(PAD_ROLL, 0.45 * w)
            ds = [min(a, w * f) for a, f in zip((0.0, 0.0015, 0.0035, 0.007, 0.012, 0.020), (0.0, 0.04, 0.10, 0.18, 0.28, 0.40))]
            m0, m1 = ds[-1], w - r
            ds += [m0 + (m1 - m0) / 3, m0 + (m1 - m0) * 2 / 3] + [w - r * f for f in (1.0, 0.62, 0.32, 0.12, 0.0)]
            row = []
            # the lip's inner wall, down to the pocket's floor: this is the lit line seen from below and ahead
            q = p - out * 0.0025
            v = b.verts.new(at(q.x, q.y, CARD_D0 - 0.0012))
            v[gl] = v_of(max(br, 0.8))
            row.append(v)
            for d in ds:
                u = d / w
                crown = 0.70 + 0.30 * math.sin(min(u / 0.45, 1.0) * math.pi / 2) - 0.12 * max(0.0, (u - 0.45) / 0.55) ** 2
                roll = math.sqrt(max(0.0, 1.0 - ((d - (w - r)) / r) ** 2)) if d > w - r else 1.0
                q = p + out * d
                # where the pad lies on the dark band it stands on the band instead, a little proud, and rolls into it
                on = band(q.x, q.y)
                h = on + (max(hp - on, PAD_OVER * thin) + PAD_SINK) * crown * roll - PAD_SINK
                v = b.verts.new(at(q.x, q.y, CARD_D0 + h))
                line = max(br, 0.8) * GLOW_LINE[0] * math.exp(-d / GLOW_LINE[1])
                v[gl] = v_of(line + br * (1.0 - GLOW_LINE[0]) * math.exp(-(d / reach) ** 2))
                row.append(v)
            rows.append(row)
        for i in range(n - 1):
            a, c = rows[i], rows[i + 1]
            if a is None or c is None or max(wide[i], wide[i + 1]) < 0.0006:
                continue
            for j in range(len(a) - 1):
                b.faces.new((a[j], a[j + 1], c[j + 1], c[j])).material_index = K_GL
    part(bm, card, 0.0, 1)

    def frame(b):
        # liner on the door's inner skin from the card up to the glass: its top edge is found exactly, so it is a clean line
        cols = []
        for j in range(73):
            y = -0.500 + 1.46 * j / 72
            if not dx(y, 0.80, True)[1]:
                cols.append(None)
                continue
            z0, z1 = 0.80, None
            for k in range(1, 38):
                z = 0.80 + 0.01 * k
                if not dx(y, z, True)[1]:
                    z1 = z
                    break
                z0 = z
            if z1 is not None:
                for _ in range(7):
                    zm = (z0 + z1) / 2
                    if dx(y, zm, True)[1]:
                        z0 = zm
                    else:
                        z1 = zm
            cols.append((y, z0 - 0.003))
        run = []
        for c in cols + [None]:
            if c is not None:
                run.append(c)
                continue
            if len(run) > 1:
                zt = [z for y, z in run]
                for _ in range(2):
                    zt = [zt[0]] + [min(zt[k], (zt[k - 1] + zt[k] * 2 + zt[k + 1]) / 4) for k in range(1, len(zt) - 1)] + [zt[-1]]
                secs = []
                for (y, _), z1 in zip(run, zt):
                    if z1 < 0.815:
                        continue
                    secs.append([(sx * (dx(y, 0.80 + (z1 - 0.80) * i / 5) - 0.036), y, 0.80 + (z1 - 0.80) * i / 5) for i in range(6)])
                    # and a cap from the liner's top out to the glass, over the door's painted top lip
                    secs[-1].append((sx * (dx(y, z1 + 0.014) - 0.002), y, z1 + 0.014))
                if len(secs) > 1:
                    strip(b, secs, K_TB)
            run = []
    part(bm, frame, 0.0, 1)
    face_toward(bm, lambda c: Vector((-sx, 0.0, 0.0)))
    if pr:
        pr.tuck(bm, clear=0.004)
    mats = ["cabin_grey", "trim_black", "ambient_red", "carbon", "leather_white", "gloss_black", "cabin_suede", "door_glow"]
    jamb = door_fit(bm, sx)
    if jamb is not None:
        jamb.normal_update()
        add_trim(bpy.data.objects.get("interior"), jamb, mats)
    o = new_obj(name, bm, mats, angle=35)
    # the pad reads its light and its own colour off the two ramps: v says how much light reaches each point
    me = o.data
    ga = me.attributes.get("glow")
    if ga is not None and me.uv_layers.active is not None:
        uv = me.uv_layers.active.data
        for p in me.polygons:
            if p.material_index == K_GL:
                for li in p.loop_indices:
                    uv[li].uv = (0.5, 0.02 + 0.96 * ga.data[me.loops[li].vertex_index].value)
        me.attributes.remove(ga)
    return o


def build_cabin():
    wipe(CABIN)
    pr = Probe()
    build_tub(pr)
    build_seat("seat_l", SEAT_X[0])
    build_seat("seat_r", SEAT_X[1])
    build_dash(pr)
    build_yoke()
    build_screen()
    build_door_card("door_card_l", -1, pr)
    build_door_card("door_card_r", 1, pr)
    glass_surrounds()
    return EYE
