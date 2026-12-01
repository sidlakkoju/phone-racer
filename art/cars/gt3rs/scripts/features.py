import bpy, bmesh, math
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
import common
from common import *


def to3(axis, a, b, e):
    if axis == "X":
        return (e, a, b)
    if axis == "Z":
        return (a, b, e)
    return (a, e, b)


def proj(axis, co):
    if axis == "X":
        return (co[1], co[2]), co[0]
    if axis == "Z":
        return (co[0], co[1]), co[2]
    return (co[0], co[2]), co[1]


def crspline(points, closed=True, n=8):
    pts = [np.array(p, float) for p in points]
    m = len(pts)
    out = []
    segs = m if closed else m - 1
    for i in range(segs):
        p1 = pts[i]
        p2 = pts[(i + 1) % m]
        if closed:
            p0 = pts[(i - 1) % m]
            p3 = pts[(i + 2) % m]
        else:
            p0 = pts[i - 1] if i > 0 else p1 - (p2 - p1)
            p3 = pts[i + 2] if i + 2 < m else p2 + (p2 - p1)
        if np.allclose(p1, p2):
            continue
        for k in range(n):
            t = k / n
            t2 = t * t
            t3 = t2 * t
            q = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
            out.append((float(q[0]), float(q[1])))
    if not closed:
        out.append((float(pts[-1][0]), float(pts[-1][1])))
    return dedupe(out)


def dedupe(pts, eps=1e-5):
    out = []
    for p in pts:
        if not out or math.hypot(p[0] - out[-1][0], p[1] - out[-1][1]) > eps:
            out.append(p)
    if len(out) > 2 and math.hypot(out[0][0] - out[-1][0], out[0][1] - out[-1][1]) <= eps:
        out.pop()
    return out


def rounded(points, radius, seg=5, closed=True):
    pts = [np.array(p[:2], float) for p in points]
    rad = [p[2] if len(p) > 2 else radius for p in points]
    m = len(pts)
    out = []
    for i in range(m):
        p = pts[i]
        if not closed and (i == 0 or i == m - 1):
            out.append(tuple(p))
            continue
        a = pts[(i - 1) % m]
        b = pts[(i + 1) % m]
        da = a - p
        db = b - p
        la = np.linalg.norm(da)
        lb = np.linalg.norm(db)
        da /= la
        db /= lb
        r = rad[i]
        cosang = float(np.clip(np.dot(da, db), -1, 1))
        ang = math.acos(cosang)
        if r <= 0 or ang > math.pi - 1e-3:
            out.append(tuple(p))
            continue
        t = min(r / math.tan(ang / 2), la * 0.45, lb * 0.45)
        r2 = t * math.tan(ang / 2)
        s = p + da * t
        e = p + db * t
        bis = da + db
        bis /= np.linalg.norm(bis)
        c = p + bis * (r2 / math.sin(ang / 2))
        a0 = math.atan2(s[1] - c[1], s[0] - c[0])
        a1 = math.atan2(e[1] - c[1], e[0] - c[0])
        d = a1 - a0
        while d > math.pi:
            d -= 2 * math.pi
        while d < -math.pi:
            d += 2 * math.pi
        for k in range(seg + 1):
            aa = a0 + d * k / seg
            out.append((c[0] + r2 * math.cos(aa), c[1] + r2 * math.sin(aa)))
    return dedupe(out)


def circle(c, r, n=48, a0=0.0, a1=2 * math.pi):
    full = abs(a1 - a0 - 2 * math.pi) < 1e-6
    k = n if full else n + 1
    return [(c[0] + r * math.cos(a0 + (a1 - a0) * i / n), c[1] + r * math.sin(a0 + (a1 - a0) * i / n)) for i in range(k)]


def superellipse(c, a, b, e=2.4, n=40, rot=0.0):
    out = []
    for i in range(n):
        t = 2 * math.pi * i / n
        ct, st = math.cos(t), math.sin(t)
        x = a * math.copysign(abs(ct) ** (2 / e), ct)
        y = b * math.copysign(abs(st) ** (2 / e), st)
        out.append((c[0] + x * math.cos(rot) - y * math.sin(rot), c[1] + x * math.sin(rot) + y * math.cos(rot)))
    return out


def offset(pts, d, closed=True):
    m = len(pts)
    out = []
    for i in range(m):
        p = np.array(pts[i])
        if closed:
            a = np.array(pts[(i - 1) % m])
            b = np.array(pts[(i + 1) % m])
        else:
            a = np.array(pts[i - 1]) if i > 0 else None
            b = np.array(pts[i + 1]) if i < m - 1 else None
        ns = []
        if a is not None:
            t = p - a
            t /= (np.linalg.norm(t) or 1)
            ns.append(np.array([t[1], -t[0]]))
        if b is not None:
            t = b - p
            t /= (np.linalg.norm(t) or 1)
            ns.append(np.array([t[1], -t[0]]))
        nrm = sum(ns)
        ln = np.linalg.norm(nrm)
        if ln < 1e-9:
            nrm = ns[0]
            ln = 1.0
        nrm = nrm / ln
        sc = 1.0
        if len(ns) == 2:
            c = float(np.dot(nrm, ns[0]))
            sc = 1.0 / max(c, 0.5)
        q = p + nrm * d * sc
        out.append((float(q[0]), float(q[1])))
    return out


def area(pts):
    s = 0.0
    for i in range(len(pts)):
        a = pts[i]
        b = pts[(i + 1) % len(pts)]
        s += a[0] * b[1] - b[0] * a[1]
    return 0.5 * s


def inside(pt, poly):
    x, y = pt
    c = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            c = not c
        j = i
    return c


def prism_bm(bm, pts, axis, lo, hi):
    n = len(pts)
    a = [bm.verts.new(to3(axis, p[0], p[1], lo)) for p in pts]
    b = [bm.verts.new(to3(axis, p[0], p[1], hi)) for p in pts]
    bm.faces.new(a)
    bm.faces.new(b)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((a[i], a[j], b[j], b[i]))


def ribbon_bm(bm, pts, axis, lo, hi, width, closed=True):
    L = offset(pts, width / 2, closed)
    R = offset(pts, -width / 2, closed)
    n = len(pts)
    vl0 = [bm.verts.new(to3(axis, p[0], p[1], lo)) for p in L]
    vr0 = [bm.verts.new(to3(axis, p[0], p[1], lo)) for p in R]
    vl1 = [bm.verts.new(to3(axis, p[0], p[1], hi)) for p in L]
    vr1 = [bm.verts.new(to3(axis, p[0], p[1], hi)) for p in R]
    segs = n if closed else n - 1
    for i in range(segs):
        j = (i + 1) % n
        bm.faces.new((vl0[i], vl0[j], vr0[j], vr0[i]))
        bm.faces.new((vl1[i], vl1[j], vr1[j], vr1[i]))
        bm.faces.new((vl0[i], vl0[j], vl1[j], vl1[i]))
        bm.faces.new((vr0[i], vr0[j], vr1[j], vr1[i]))
    if not closed:
        bm.faces.new((vl0[0], vr0[0], vr1[0], vl1[0]))
        bm.faces.new((vl0[-1], vr0[-1], vr1[-1], vl1[-1]))


def cutter_object(build):
    bm = bmesh.new()
    build(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = object_from_bmesh("_cutter", bm, "work")
    bm.free()
    ob.data.materials.append(mat("cut"))
    return ob


def boolean(work, cutter, op="DIFFERENCE"):
    n0 = len(work.data.polygons)
    me = None
    for solver in ("MANIFOLD", "FLOAT", "EXACT"):
        md = work.modifiers.new("b", "BOOLEAN")
        md.operation = op
        md.solver = solver
        md.object = cutter
        me = eval_mesh_copy(work)
        work.modifiers.remove(md)
        if len(me.polygons) > n0 * 0.5 and len(me.polygons) != n0:
            break
        bpy.data.meshes.remove(me)
        me = None
    if me is None:
        remove_object(cutter.name)
        FAILED.append(cutter.name)
        return False
    old = work.data
    work.data = me
    bpy.data.meshes.remove(old)
    remove_object(cutter.name)
    return True


FAILED = []


def cut_hole(work, pts, axis, lo, hi):
    boolean(work, cutter_object(lambda bm: prism_bm(bm, pts, axis, lo, hi)))


def cut_slit(work, pts, axis, lo, hi, width=0.004, closed=True):
    boolean(work, cutter_object(lambda bm: ribbon_bm(bm, pts, axis, lo, hi, width, closed)))


def solid_half(cage, name="body_work", level=2):
    cage.modifiers["subsurf"].levels = level
    me = eval_mesh_copy(cage)
    bm = bmesh.new()
    bm.from_mesh(me)
    bpy.data.meshes.remove(me)
    be = [e for e in bm.edges if e.is_boundary]
    r = bmesh.ops.holes_fill(bm, edges=be, sides=0)
    capfaces = list(r["faces"])
    geom = list(bm.verts) + list(bm.edges) + list(bm.faces)
    r = bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-6, plane_co=(0, 0, 0), plane_no=(-1, 0, 0), clear_outer=True, clear_inner=False)
    cut_edges = [e for e in r["geom_cut"] if isinstance(e, bmesh.types.BMEdge)]
    capfaces = [f for f in capfaces if f.is_valid]
    r = bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
    capfaces += list(r["faces"])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = object_from_bmesh(name, bm, "work")
    ob.data.materials.append(mat("paint"))
    ob.data.materials.append(mat("cap"))
    bm.free()
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.faces.ensure_lookup_table()
    ob.data.materials.append(mat("endcap"))
    for f in bm.faces:
        c = f.calc_center_median()
        if abs(c.x) < 1e-5 and all(abs(v.co.x) < 1e-5 for v in f.verts):
            f.material_index = 1
        elif len(f.verts) > 4:
            f.material_index = 2
    bm.to_mesh(ob.data)
    bm.free()
    shade_smooth(ob)
    return ob


def strip(ob, names=("cut", "cap")):
    names = tuple(names)
    idx = [i for i, m in enumerate(ob.data.materials) if m and m.name in names]
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    dead = [f for f in bm.faces if f.material_index in idx]
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    bm.to_mesh(ob.data)
    bm.free()


def smooth_source(cage, level=3):
    cage.modifiers["subsurf"].levels = level
    me = eval_mesh_copy(cage)
    cage.modifiers["subsurf"].levels = 2
    return me


class NormalSource:
    def __init__(self, me):
        self.me = me
        me.calc_loop_triangles()
        self.verts = [v.co.copy() for v in me.vertices]
        self.normals = [v.normal.copy() for v in me.vertices]
        self.tris = [tuple(t.vertices) for t in me.loop_triangles]
        self.bvh = BVHTree.FromPolygons(self.verts, self.tris)

    def ray(self, origin, direction):
        loc, nrm, idx, dist = self.bvh.ray_cast(Vector(origin), Vector(direction))
        return loc

    def at(self, co):
        loc, nrm, idx, dist = self.bvh.find_nearest(co)
        if loc is None:
            return None, None
        a, b, c = self.tris[idx]
        va, vb, vc = self.verts[a], self.verts[b], self.verts[c]
        v0 = vb - va
        v1 = vc - va
        v2 = loc - va
        d00 = v0.dot(v0); d01 = v0.dot(v1); d11 = v1.dot(v1); d20 = v2.dot(v0); d21 = v2.dot(v1)
        den = d00 * d11 - d01 * d01
        if abs(den) < 1e-18:
            return loc, nrm
        v = (d11 * d20 - d01 * d21) / den
        w = (d00 * d21 - d01 * d20) / den
        u = 1 - v - w
        n = self.normals[a] * u + self.normals[b] * v + self.normals[c] * w
        n.normalize()
        return loc, n


def apply_normals(ob, src, max_dist=0.004):
    me = ob.data
    vn = []
    keep = []
    for v in me.vertices:
        loc, n = src.at(v.co)
        if loc is not None and (loc - v.co).length <= max_dist:
            vn.append(n)
            keep.append(True)
        else:
            vn.append(None)
            keep.append(False)
    normals = []
    for p in me.polygons:
        p.use_smooth = True
        for li in p.loop_indices:
            vi = me.loops[li].vertex_index
            if keep[vi] and all(keep[me.loops[k].vertex_index] for k in p.loop_indices):
                normals.append(vn[vi])
            else:
                normals.append(p.normal.copy())
    me.normals_split_custom_set([tuple(n) for n in normals])


def flange(ob, depth=0.006, src=None):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    be = [e for e in bm.edges if e.is_boundary and not (abs(e.verts[0].co.x) < 1e-5 and abs(e.verts[1].co.x) < 1e-5)]
    r = bmesh.ops.extrude_edge_only(bm, edges=be)
    nv = [g for g in r["geom"] if isinstance(g, bmesh.types.BMVert)]
    bm.normal_update()
    for v in nv:
        n = None
        if src is not None:
            loc, n = src.at(v.co)
        if n is None:
            n = v.normal
        v.co -= n * depth
        if v.co.x < 0:
            v.co.x = 0
    bm.to_mesh(ob.data)
    bm.free()


def path(points, closed=True, n=6, corner_r=0.012):
    pts = [(p[0], p[1]) for p in points]
    corner = [len(p) > 2 for p in points]
    m = len(pts)
    if closed:
        if not any(corner):
            return crspline(pts, True, n)
        k = corner.index(True)
        pts = pts[k:] + pts[:k] + [pts[k]]
        corner = corner[k:] + corner[:k] + [True]
    else:
        corner[0] = True
        corner[-1] = True
    idx = [i for i, c in enumerate(corner) if c]
    out = []
    marks = []
    for a, b in zip(idx[:-1], idx[1:]):
        seg = crspline(pts[a:b + 1], False, n) if b - a > 1 else [pts[a], pts[b]]
        marks.append(len(out))
        out.extend(seg[:-1])
    if not closed:
        out.append(pts[-1])
        return out
    tagged = [(p[0], p[1], corner_r if i in marks else 0.0) for i, p in enumerate(out)]
    return rounded(tagged, 0.0, 4, True)


def poly_dist(pt, poly, closed=True):
    best = 1e9
    n = len(poly)
    px, py = pt
    for i in range(n if closed else n - 1):
        ax, ay = poly[i]
        bx, by = poly[(i + 1) % n]
        dx, dy = bx - ax, by - ay
        l2 = dx * dx + dy * dy
        t = 0.0 if l2 == 0 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / l2))
        d = math.hypot(px - ax - t * dx, py - ay - t * dy)
        if d < best:
            best = d
    return best


def hole_walls(ob, outline, axis, lo, hi, depthfn, mat_index, direction=-1.0, floor=True, tol=0.002):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    edges = []
    for e in bm.edges:
        if not e.is_boundary:
            continue
        ok = True
        for v in e.verts:
            p, ex = proj(axis, v.co)
            if not (lo <= ex <= hi) or poly_dist(p, outline) > tol:
                ok = False
                break
        if ok:
            edges.append(e)
    if not edges:
        bm.free()
        return 0
    r = bmesh.ops.extrude_edge_only(bm, edges=edges)
    nv = [g for g in r["geom"] if isinstance(g, bmesh.types.BMVert)]
    ne = [g for g in r["geom"] if isinstance(g, bmesh.types.BMEdge)]
    nf = [g for g in r["geom"] if isinstance(g, bmesh.types.BMFace)]
    ax = {"X": 0, "Y": 1, "Z": 2}[axis]
    for v in nv:
        p, ex = proj(axis, v.co)
        v.co[ax] += direction * depthfn(p)
    for f in nf:
        f.material_index = mat_index
        f.smooth = False
    if floor:
        r = bmesh.ops.holes_fill(bm, edges=ne, sides=0)
        for f in r["faces"]:
            f.material_index = mat_index
            f.smooth = False
    n = len(edges)
    bm.to_mesh(ob.data)
    bm.free()
    return n
