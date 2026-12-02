import bpy
import sys
import math
from collections import defaultdict
from mathutils import Vector

TOL = 0.003
MIN_AREA = 0.0004


def clip(poly, a, b):
    out = []
    n = len(poly)
    for i in range(n):
        p, q = poly[i], poly[(i + 1) % n]
        sp = (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])
        sq = (b[0] - a[0]) * (q[1] - a[1]) - (b[1] - a[1]) * (q[0] - a[0])
        if sp >= 0:
            out.append(p)
        if (sp >= 0) != (sq >= 0):
            t = sp / (sp - sq)
            out.append((p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t))
    return out


def area(poly):
    s = 0.0
    for i in range(len(poly)):
        p, q = poly[i], poly[(i + 1) % len(poly)]
        s += p[0] * q[1] - q[0] * p[1]
    return s * 0.5


def overlap(pa, pb):
    if area(pb) < 0:
        pb = list(reversed(pb))
    if area(pa) < 0:
        pa = list(reversed(pa))
    out = pa
    for i in range(len(pb)):
        out = clip(out, pb[i], pb[(i + 1) % len(pb)])
        if len(out) < 3:
            return 0.0
    return abs(area(out))


def check(ob):
    me = ob.data
    two_sided = [bool(m.get("two_sided")) if m else False for m in me.materials] or [False]
    faces = []
    buckets = defaultdict(list)
    for p in me.polygons:
        n = Vector(p.normal)
        if n.length < 0.5 or p.area < MIN_AREA:
            continue
        pts = [me.vertices[i].co.copy() for i in p.vertices]
        d = n.dot(pts[0])
        faces.append((n, d, pts, p.material_index, p.index))
        key = (round(n.x * 50), round(n.y * 50), round(n.z * 50))
        buckets[key].append(len(faces) - 1)
    hits = []
    seen = set()
    for key, idx in buckets.items():
        cand = list(idx)
        for dk in ((1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)):
            cand += buckets.get((key[0] + dk[0], key[1] + dk[1], key[2] + dk[2]), [])
        opp = buckets.get((-key[0], -key[1], -key[2]), [])
        idx_sorted = sorted(cand, key=lambda i: faces[i][1])
        for a in idx:
            na, da, pa, ma, ia = faces[a]
            ref = Vector((0, 0, 1)) if abs(na.z) < 0.9 else Vector((1, 0, 0))
            t1 = ref.cross(na).normalized()
            t2 = na.cross(t1)
            pa2 = [(p.dot(t1), p.dot(t2)) for p in pa]
            xa0, xa1 = min(p[0] for p in pa2), max(p[0] for p in pa2)
            ya0, ya1 = min(p[1] for p in pa2), max(p[1] for p in pa2)
            for b in idx_sorted:
                if b == a or (min(a, b), max(a, b)) in seen:
                    continue
                nb, db, pb, mb_, ib = faces[b]
                if abs(db - da) > TOL or na.dot(nb) < 0.9995:
                    continue
                if max(abs(na.dot(q) - da) for q in pb) > TOL:
                    continue
                pb2 = [(p.dot(t1), p.dot(t2)) for p in pb]
                if min(p[0] for p in pb2) >= xa1 or max(p[0] for p in pb2) <= xa0 or min(p[1] for p in pb2) >= ya1 or max(p[1] for p in pb2) <= ya0:
                    continue
                ov = overlap(pa2, pb2)
                if ov > MIN_AREA:
                    seen.add((min(a, b), max(a, b)))
                    c = sum(pa, Vector()) / len(pa)
                    hits.append((ov, "same", tuple(round(v, 2) for v in c), tuple(round(v, 2) for v in na), ma, mb_))
            if two_sided[min(ma, len(two_sided) - 1)]:
                for b in opp:
                    nb, db, pb, mb_, ib = faces[b]
                    if abs(db + da) > TOL or (min(a, b), max(a, b)) in seen:
                        continue
                    pb2 = [(p.dot(t1), p.dot(t2)) for p in pb]
                    ov = overlap(pa2, pb2)
                    if ov > MIN_AREA:
                        seen.add((min(a, b), max(a, b)))
                        c = sum(pa, Vector()) / len(pa)
                        hits.append((ov, "back", tuple(round(v, 2) for v in c), tuple(round(v, 2) for v in na), ma, mb_))
    return hits


def main():
    only = [a for a in sys.argv[sys.argv.index("--") + 1:]] if "--" in sys.argv else []
    total = 0
    for ob in sorted(bpy.data.objects, key=lambda o: o.name):
        if ob.type != "MESH" or "_lod" not in ob.name:
            continue
        if only and not any(ob.name.startswith(o) for o in only):
            continue
        hits = check(ob)
        if hits:
            hits.sort(reverse=True)
            tot = sum(h[0] for h in hits)
            total += len(hits)
            print("COPLANAR %s: %d overlapping pairs, %.3f m2" % (ob.name, len(hits), tot))
            for h in hits[:int(__import__("os").environ.get("COPLANAR_MAX", "12"))]:
                print("   %.4f m2 %s at %s normal %s mats %d/%d" % h)
        else:
            print("CLEAN %s" % ob.name)
    print("TOTAL %d" % total)


main()
