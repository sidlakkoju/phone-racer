import bpy
import bmesh
import math
import numpy as np
from mathutils import Vector
from rd_common import *
import rd_lines as RL
from rd_details import fan, nozzle, mirror_x, body_bvh, ribbon, patch, thruster_obj, project, cut_side_poly


def front_chain():
    pts = []
    for n in ("C", "L7", "L6", "L5", "L4"):
        pts.append(Vector(RL.line_at(n, 9.0)))
    return pts


def strip(bm, a, b, mi):
    for k in range(len(a) - 1):
        f = bm.faces.new((a[k], a[k + 1], b[k + 1], b[k]))
        f.material_index = mi


def build_front():
    wipe(["body_front", "light_drl", "light_marker", "body_seams", "body_sideseams", "body_marker", "body_slot_front", "light_bar_front"])
    XC = RL.X_CORNER
    ZT = 0.478 + RL.dzf(RL.Y_FRONT)

    def yl(x):
        return RL.Y_FRONT - 0.09 * (min(abs(x), XC) / XC) ** 2

    bm = bmesh.new()
    xa = [XC * k / 10.0 for k in range(-10, 11)]
    xf = sorted(set([round(0.622 * k / 10.0, 4) for k in range(-10, 11)] + [-0.60, -0.50, 0.50, 0.60]))

    def run(xs, dy, z):
        return [bm.verts.new((x, yl(x) + dy, z)) for x in xs]

    def zb(x):
        t = min(max((abs(x) - 0.50) / 0.10, 0.0), 1.0)
        return 0.212 - 0.05 * t

    def runz(xs, dy, dz):
        return [bm.verts.new((x, yl(x) + dy, zb(x) + dz)) for x in xs]

    ZL = ZT - 0.118
    strip(bm, run(xa, -0.006, ZT - 0.022), run(xa, -0.012, ZT - 0.026), 1)
    lp0, lp1, lp2 = (-0.012, -0.026), (-0.020, -0.096), (-0.056, -0.150)
    prev = run(xf, lp0[0], ZT + lp0[1])
    for k in range(1, 9):
        t = k / 8.0
        dy = lp0[0] * (1 - t) ** 2 + lp1[0] * 2 * t * (1 - t) + lp2[0] * t * t
        dz_ = lp0[1] * (1 - t) ** 2 + lp1[1] * 2 * t * (1 - t) + lp2[1] * t * t
        cur = run(xf, dy, ZT + dz_)
        strip(bm, prev, cur, 3)
        prev = cur
    r1 = run(xf, -0.066, ZT - 0.144)
    r2 = run(xf, -0.092, ZT - 0.142)
    f2 = runz(xf, -0.080, 0.006)
    f1 = runz(xf, -0.06, 0.002)
    strip(bm, prev, r1, 3)
    strip(bm, r1, r2, 1)
    strip(bm, r2, f2, 0)
    strip(bm, f2, f1, 1)
    box(bm, (-0.03, yl(0) - 0.092, 0.300), (0.03, yl(0) - 0.074, 0.336), 0)
    for sx in (1, -1):
        q = [(sx * XC, RL.Y_CORNER, ZT), (sx * 0.645, 2.25, 0.296), (sx * 0.642, 2.238, 0.175), (sx * 0.622, 2.235, 0.165), (sx * 0.612, RL.Y_CORNER - 0.012, ZT - 0.01)]
        bm.faces.new([bm.verts.new(v) for v in q]).material_index = 1
        q = [(sx * 0.612, RL.Y_CORNER - 0.012, ZT - 0.01), (sx * 0.622, 2.235, 0.165), (sx * 0.622, 2.0, 0.165), (sx * 0.622, 2.0, ZT - 0.03)]
        bm.faces.new([bm.verts.new(v) for v in q]).material_index = 1
    xc = sorted(set([round(0.64 * k / 14.0, 4) for k in range(-14, 15)] + [-0.60, -0.50, 0.50, 0.60]))
    ci = runz(xc, -0.06, 0.0)
    bt = runz(xc, 0.045, -0.006)
    bb = runz(xc, 0.041, -0.019)
    cu = runz(xc, -0.30, -0.022)
    strip(bm, ci, bt, 1)
    strip(bm, bt, bb, 1)
    strip(bm, bb, cu, 1)
    out = [(0.64, yl(0.64) + 0.045, 0.156), (0.665, 2.262, 0.162), (0.70, 2.225, 0.166), (0.74, 2.18, 0.166), (0.78, 2.13, 0.163), (0.83, 2.065, 0.159), (0.88, 1.995, 0.154), (0.915, 1.92, 0.150), (0.94, 1.85, 0.146), (0.955, 1.79, 0.143)]
    inn = [(0.60, 2.16, 0.158), (0.61, 2.14, 0.161), (0.635, 2.105, 0.164), (0.67, 2.065, 0.164), (0.71, 2.02, 0.161), (0.76, 1.965, 0.157), (0.81, 1.91, 0.152), (0.85, 1.86, 0.148), (0.875, 1.82, 0.145), (0.89, 1.79, 0.142)]
    for sx in (1, -1):
        to = [bm.verts.new((sx * x, y, z)) for x, y, z in out]
        ti = [bm.verts.new((sx * x, y, z)) for x, y, z in inn]
        bo = [bm.verts.new((sx * x, y - 0.004, z - 0.02)) for x, y, z in out]
        bi = [bm.verts.new((sx * x, y, z - 0.02)) for x, y, z in inn]
        strip(bm, to, ti, 1)
        strip(bm, bo, to, 1)
        strip(bm, bi, bo, 1)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0005)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("body_front", bm, ["gloss_black", "trim_black", "paint", "carbon"], angle=30)

    bm = bmesh.new()
    xb = [XC * k / 10.0 for k in range(-10, 11)]
    a_ = [bm.verts.new((x, yl(x) - 0.002, ZT - 0.002)) for x in xb]
    b_ = [bm.verts.new((x, yl(x) - 0.006, ZT - 0.022)) for x in xb]
    strip(bm, a_, b_, 0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("light_bar_front", bm, ["lens"], smooth=False)
    for n in ("body_front", "light_bar_front"):
        bpy.data.objects[n].data.transform(Matrix.Translation((0, 0, 0.026)))

    bm = bmesh.new()
    y0, y1, yw = 1.93, 1.612, 1.60
    for q in (
        [(-0.53, y0, 0.585), (0.53, y0, 0.585), (0.50, y1, 0.635), (-0.50, y1, 0.635)],
        [(-0.50, y1, 0.635), (0.50, y1, 0.635), (0.50, yw, 0.705), (-0.50, yw, 0.705)],
    ):
        bm.faces.new([bm.verts.new(v) for v in q]).material_index = 0
    for sx in (1, -1):
        q = [(sx * 0.53, y0, 0.585), (sx * 0.50, y1, 0.635), (sx * 0.50, yw, 0.705), (sx * 0.505, 1.66, 0.70), (sx * 0.52, 1.812, 0.685), (sx * 0.53, y0, 0.625)]
        bm.faces.new([bm.verts.new(v) for v in q]).material_index = 0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("body_front_duct", bm, ["trim_black"], smooth=False)

    build_repeater()


WING_PIVOT, WING_DEG, WING_RAISE = (0.0, -2.06, 0.95), -9.0, 0.165


def build_headlights():
    from rd_split import empty, parent
    from mathutils import Matrix
    wipe(["light_head", "headlight_bucket", "headlight_hinge"])
    sec = RL.section(RL.S_HL)
    lb = bmesh.new()
    kb = bmesh.new()
    for sx, tag in ((-1, "l"), (1, "r")):
        cov = bpy.data.objects.get("headlight_cover_" + tag)
        if cov is None:
            continue
        A = Vector((sx * float(sec[6][0]), float(sec[6][1]), float(sec[6][2])))
        B = Vector((sx * float(sec[5][0]), float(sec[5][1]), float(sec[5][2])))
        ws = [cov.matrix_world @ v.co for v in cov.data.vertices]
        C = max(ws, key=lambda q: q.y)
        bm = bmesh.new()
        bm.from_mesh(cov.data)
        bm.normal_update()
        kill = [f for f in bm.faces if f.material_index != 0 or f.normal.z < 0.3]
        bmesh.ops.delete(bm, geom=kill, context="FACES")
        bm.normal_update()
        up = sum((f.normal for f in bm.faces), Vector()).normalized()
        n0 = len(kb.verts)
        vm = {}
        for v in bm.verts:
            vm[v] = kb.verts.new(v.co - up * 0.10)
        for f in bm.faces:
            kb.faces.new([vm[v] for v in f.verts]).material_index = 0
        bm.free()
        ab = (B - A).normalized()
        down = (C - (A + B) / 2)
        down = (down - ab * down.dot(ab)).normalized()
        L = (B - A).length
        for k in range(12):
            c = A + ab * (L * (0.10 + 0.0727 * k)) + down * 0.014 - up * 0.016
            hx, hy, hz = ab * (L * 0.030), down * 0.006, up * 0.004
            vs = [lb.verts.new(c + sa * hx + sb * hy + sc * hz) for sc in (-1, 1) for sa, sb in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
            for idx in ((0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)):
                lb.faces.new([vs[i] for i in idx])
        h = empty("headlight_hinge_" + tag, C, ab)
        h["open_axis"] = "Y"
        best = None
        for sgn in (1, -1):
            M = h.matrix_world @ Matrix.Rotation(math.radians(14.0 * sgn), 4, "Y") @ h.matrix_world.inverted()
            z = (M @ A).z
            if best is None or z < best[0]:
                best = (z, sgn)
        h["open_deg"] = 14.0 * best[1]
        h["motion"] = "cover drops at its rear edge to reveal the LED row"
        parent(cov, h)
    bmesh.ops.recalc_face_normals(lb, faces=lb.faces)
    bmesh.ops.recalc_face_normals(kb, faces=kb.faces)
    new_obj("light_head", lb, ["light_head"], smooth=False)
    new_obj("headlight_bucket", kb, ["trim_black"], smooth=True)


def build_wing_parts():
    wipe(["wing_well", "wing_strut", "wing_rod", "wing_arm", "wing_knuckle"])
    w = bpy.data.objects.get("wing_main")
    if w is None:
        return
    bm = bmesh.new()
    bm.from_mesh(w.data)
    bm.normal_update()
    # the well follows the wing's top and sides; behind the old tail line only the top of the shelf counts
    kill = [f for f in bm.faces if f.material_index != 0 or not (f.normal.z > 0.35 or (abs(f.normal.x) > 0.75 and f.calc_center_median().y > RL.Y_TAIL + 0.004))]
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    bm.normal_update()
    for v in bm.verts:
        v.co -= v.normal * 0.046
    for f in bm.faces:
        f.material_index = 0
    from mathutils.bvhtree import BVHTree
    wt = BVHTree.FromBMesh(bm)
    pan = [(-2.015, 0.900), (-2.165, 0.900), (-2.185, 0.805), (-2.075, 0.775)]
    cy = sum(q[0] for q in pan) / 4
    cz = sum(q[1] for q in pan) / 4
    for sx in (1, -1):
        for grow, lift, mi in ((1.0, 0.004, 1), (0.86, 0.008, 0)):
            q = [(cy + (y - cy) * grow, cz + (z - cz) * grow) for y, z in pan]
            n = 6
            grid = []
            for i in range(n + 1):
                row = []
                for j in range(n + 1):
                    u, v = i / n, j / n
                    yy = (q[0][0] * (1 - u) + q[1][0] * u) * (1 - v) + (q[3][0] * (1 - u) + q[2][0] * u) * v
                    zz = (q[0][1] * (1 - u) + q[1][1] * u) * (1 - v) + (q[3][1] * (1 - u) + q[2][1] * u) * v
                    h = wt.ray_cast(Vector((sx * 2.0, yy, zz)), Vector((-sx, 0, 0)))
                    row.append(bm.verts.new((h[0].x + sx * lift, yy, zz)) if h[0] is not None else None)
                grid.append(row)
            for i in range(n):
                for j in range(n):
                    c4 = (grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1])
                    if all(c4):
                        f = bm.faces.new(c4)
                        f.normal_update()
                        if f.normal.x * sx < 0:
                            f.normal_flip()
                        f.material_index = mi
    for sx in (1, -1):
        vs = [bm.verts.new(q) for q in ((sx * 0.76, -2.206, 0.750), (sx * 0.872, -2.206, 0.750), (sx * 0.872, -2.206, 0.900), (sx * 0.76, -2.206, 0.900))]
        f = bm.faces.new(vs)
        f.normal_update()
        if f.normal.y > 0:
            f.normal_flip()
        f.material_index = 0

    def well_z(x, y):
        h = wt.ray_cast(Vector((x, y, 2.0)), Vector((0, 0, -1)))
        return h[0].z if h[0] is not None else 0.90

    def raised(q):
        th = math.radians(WING_DEG)
        r = Vector(q) - Vector(WING_PIVOT)
        return Vector(WING_PIVOT) + Vector((r.x, r.y * math.cos(th) - r.z * math.sin(th), r.y * math.sin(th) + r.z * math.cos(th) + WING_RAISE))

    def bar(bm, a, b, x0, x1, h, mi):
        a, b = Vector(a), Vector(b)
        t = (b - a).normalized()
        nrm = Vector((0, -t.z, t.y)) * (h / 2)
        vs = [bm.verts.new((x, q.y + sg * nrm.y, q.z + sg * nrm.z)) for q in (a, b) for x, sg in ((x0, -1), (x1, -1), (x1, 1), (x0, 1))]
        for idx in ((0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)):
            bm.faces.new([vs[i] for i in idx]).material_index = mi

    def pin(bm, c, r, x0, x1, mi, n=12):
        ra = [bm.verts.new((x0, c[0] + r * math.cos(2 * math.pi * k / n), c[1] + r * math.sin(2 * math.pi * k / n))) for k in range(n)]
        rb = [bm.verts.new((x1, c[0] + r * math.cos(2 * math.pi * k / n), c[1] + r * math.sin(2 * math.pi * k / n))) for k in range(n)]
        for k in range(n):
            bm.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k])).material_index = mi
        bm.faces.new(ra[::-1]).material_index = mi
        bm.faces.new(rb).material_index = mi

    xc0, yb, yp = 0.44, -2.215, -1.950
    zb = well_z(xc0, yb) + 0.006
    zp = well_z(xc0, yp) + 0.012 - 0.022
    B0, P0 = Vector((0, yb, zb)), Vector((0, yp, zp))
    L = (P0 - B0).length
    # The wing does not swing. Two telescoping struts each side push it straight up and back along one
    # inclined line, from flush in the tail to the raised position (rake of the old swing arm, kept so
    # the raised wing sits where the photos put it).
    rk = math.radians(WING_RAKE)
    slide = B0 + Vector((0, -math.cos(rk), math.sin(rk))) * L - P0
    travel = slide.length
    d = slide / travel
    T1 = T2 = STRUT_LEN
    L1 = min(T1 - 0.040, travel / 2)
    L2 = travel - L1
    assert T2 >= L2 + 0.030, "the second stage would pull out of the first"
    WING_GEO.update(B=B0, P=P0, L=L, d=d, travel=travel, L1=L1, L2=L2)

    def rod(b, c, t0, t1, r, mi, n=16, cap=True):
        n1 = Vector((1, 0, 0))
        n2 = d.cross(n1)
        ra = [b.verts.new(c + d * t0 + (n1 * math.cos(2 * math.pi * k / n) + n2 * math.sin(2 * math.pi * k / n)) * r) for k in range(n)]
        rb = [b.verts.new(c + d * t1 + (n1 * math.cos(2 * math.pi * k / n) + n2 * math.sin(2 * math.pi * k / n)) * r) for k in range(n)]
        for k in range(n):
            b.faces.new((ra[k], ra[(k + 1) % n], rb[(k + 1) % n], rb[k])).material_index = mi
        if cap:
            b.faces.new(ra[::-1]).material_index = mi
            b.faces.new(rb).material_index = mi

    for sx in (-1, 1):
        # a boot on the well floor where each strut comes out
        c = Vector((sx * xc0, yb, zb))
        rod(bm, c, -0.030, 0.006, 0.026, 1)
        rod(bm, c, 0.006, 0.012, 0.022, 1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("wing_well", bm, ["carbon", "gloss_black"], smooth=True)
    for sx, tag in ((-1, "l"), (1, "r")):
        c = Vector((sx * xc0, yb, zb))
        sb = bmesh.new()
        rod(sb, c, -T1, -0.012, 0.0165, 0)
        rod(sb, c, -0.020, -0.004, 0.0195, 1)
        bmesh.ops.recalc_face_normals(sb, faces=sb.faces)
        new_obj("wing_strut_" + tag, sb, ["metal_dark", "aluminium"], smooth=True, angle=40)
        rb_ = bmesh.new()
        rod(rb_, c, -T2, 0.0, 0.0105, 1)
        rod(rb_, c, -0.016, 0.004, 0.0150, 0)
        bmesh.ops.recalc_face_normals(rb_, faces=rb_.faces)
        new_obj("wing_rod_" + tag, rb_, ["metal_dark", "aluminium"], smooth=True, angle=40)
    for sx, tag in ((-1, "l"), (1, "r")):
        xc = sx * xc0
        zu = zp + 0.022
        kb = bmesh.new()
        box(kb, (xc - 0.042, yp - 0.060, zu - 0.005), (xc + 0.042, yp + 0.060, zu + 0.001), 0)
        for off in (-0.026, 0.020):
            x0, x1 = xc + off, xc + off + 0.006
            bar(kb, (0, yp - 0.050, zu - 0.003), (0, yp, zp), x0, x1, 0.014, 0)
            bar(kb, (0, yp + 0.050, zu - 0.003), (0, yp, zp), x0, x1, 0.014, 0)
        pin(kb, (yp, zp), 0.010, xc - 0.032, xc + 0.032, 1)
        bmesh.ops.recalc_face_normals(kb, faces=kb.faces)
        new_obj("wing_knuckle_" + tag, kb, ["metal_dark", "aluminium"], smooth=True, angle=40)
        B, P = Vector((xc, yb, zb)), Vector((xc, yp, zp))
        t = (P - B).normalized()
        up = Vector((0, -t.z, t.y))
        ab = bmesh.new()
        prof = [(0.0, -0.016, 0.016), (0.10, -0.020, 0.020), (0.55, -0.013, 0.024), (0.90, -0.010, 0.016), (1.0, -0.010, 0.012)]
        for off in (-0.018, 0.010):
            ra = []
            for f, lo, hi in prof:
                q = B.lerp(P, f)
                ra.append([ab.verts.new((xc + off + dx_, q.y + up.y * h, q.z + up.z * h)) for dx_, h in ((0, lo), (0.008, lo), (0.008, hi), (0, hi))])
            for k in range(len(ra) - 1):
                for i in range(4):
                    j = (i + 1) % 4
                    ab.faces.new((ra[k][i], ra[k][j], ra[k + 1][j], ra[k + 1][i])).material_index = 0
            ab.faces.new(ra[0][::-1]).material_index = 0
            ab.faces.new(ra[-1]).material_index = 0
        for f in (0.22, 0.48, 0.74):
            q = B.lerp(P, f)
            bar(ab, (0, q.y - 0.007 * t.y, q.z - 0.007 * t.z), (0, q.y + 0.007 * t.y, q.z + 0.007 * t.z), xc - 0.012, xc + 0.012, 0.016, 0)
        c0, c1, c2 = B.lerp(P, 0.10) + up * 0.004, B.lerp(P, 0.56) + up * 0.004, B.lerp(P, 0.90) + up * 0.002
        for (qa, qb, rr, mi) in ((c0, c1, 0.0105, 0), (c1, c2, 0.0055, 1)):
            tt = (qb - qa).normalized()
            n1 = Vector((1, 0, 0))
            n2 = tt.cross(n1)
            ra = [ab.verts.new(qa + (n1 * math.cos(2 * math.pi * k / 10) + n2 * math.sin(2 * math.pi * k / 10)) * rr) for k in range(10)]
            rb = [ab.verts.new(qb + (n1 * math.cos(2 * math.pi * k / 10) + n2 * math.sin(2 * math.pi * k / 10)) * rr) for k in range(10)]
            for k in range(10):
                ab.faces.new((ra[k], ra[(k + 1) % 10], rb[(k + 1) % 10], rb[k])).material_index = mi
            ab.faces.new(ra[::-1]).material_index = mi
            ab.faces.new(rb).material_index = mi
        pin(ab, (B.y, B.z), 0.012, xc - 0.028, xc + 0.028, 1)
        pin(ab, (P.y, P.z), 0.0085, xc - 0.026, xc + 0.026, 1)
        bmesh.ops.recalc_face_normals(ab, faces=ab.faces)
        new_obj("wing_arm_" + tag, ab, ["metal_dark", "aluminium"], smooth=True, angle=40)


WING_GEO = {}
WING_RAKE = 58.0
# Length of each telescoping stage. Stowed, both lie under the well floor behind the trunk liner, which
# leaves 0.29 along the slide line.
STRUT_LEN = 0.265
WING_PITCH = {"open": -12.0, "low_drag": 0.0, "air_brake": -72.0}


def build_repeater():
    import rd_body2
    tree, tb = body_bvh()
    RP = [(1.038, 0.6475), (0.806, 0.678), (0.806, 0.636), (0.996, 0.636)]
    D = 0.034

    def xo(sx, y, z):
        zc = max(z, 0.652)
        h, _ = project(tree, (sx * 1.2, y, zc), (-sx, 0, 0))
        return (h.x if h is not None and h.x * sx > 0.5 else sx * 1.0) + sx * 0.12 * (zc - z)

    hb = bmesh.new()
    lb = bmesh.new()

    def face(bm, pts, want, mi):
        f = bm.faces.new([bm.verts.new(q) for q in pts])
        f.normal_update()
        if f.normal.dot(Vector(want)) < 0:
            f.normal_flip()
        f.material_index = mi
        return f

    for sx in (1, -1):
        o = [Vector((xo(sx, y, z), y, z)) for y, z in RP]
        i = [Vector((q.x - sx * D, q.y, q.z)) for q in o]
        face(hb, [i[0], i[1], i[2], i[3]], (sx, 0, 0), 0)
        face(hb, [o[0], o[1], i[1], i[0]], (0, 0, -1), 0)
        face(hb, [o[1], o[2], i[2], i[1]], (0, 1, 0), 0)
        face(hb, [o[2], o[3], i[3], i[2]], (0, 0, 1), 0)
        face(hb, [o[3], o[0], i[0], i[3]], (0, -1, 0.3), 0)
        xi = i[1].x
        x0, x1 = sorted((xi, xi + sx * 0.016))
        box(hb, (x0, 0.826, 0.644), (x1, 0.868, 0.668), 1)
        xl = xi + sx * 0.0166
        face(hb, [(xl, 0.854, 0.662), (xl, 0.840, 0.662), (xl, 0.840, 0.650), (xl, 0.854, 0.650)], (sx, 0, 0), 2)
        lp = [(1.030, 0.6470, 0.003), (0.895, 0.6640, 0.017), (0.915, 0.6372, 0.017), (0.992, 0.6372, 0.003)]
        lo = [Vector((xo(sx, y, z) - sx * dd, y, z)) for y, z, dd in lp]
        li = [Vector((xo(sx, y, z) - sx * D, y, z)) for y, z, dd in lp]
        face(lb, lo, (sx, 0, 0), 0)
        face(lb, [lo[1], lo[2], li[2], li[1]], (0, -1, 0), 0)
        face(lb, [lo[0], lo[1], li[1], li[0]], (0, 0, 1), 0)
        face(lb, [lo[2], lo[3], li[3], li[2]], (0, 0, -1), 0)
    tb.free()
    body = bpy.data.objects["body"]
    for sx in (1, -1):
        cut_side_poly(body, sx, RP)
    rd_body2.apply_normals(body)
    new_obj("light_marker", lb, ["light_marker", "light_tail"], smooth=False)
    new_obj("body_marker", hb, ["glass_dark", "trim_black", "silver_dark"], smooth=False)


def side_patch(bm, tree, sx, poly, d, lift=0.003, mat_index=0, n=4):
    a, b, c, e = [Vector(p) for p in poly]
    grid = []
    for i in range(n + 1):
        row = []
        for j in range(n + 1):
            p = a.lerp(b, i / n).lerp(e.lerp(c, i / n), j / n)
            zc = max(p.z, 0.652)
            h, nrm = project(tree, (p.x, p.y, zc), d)
            if h is None or h.x * sx < 0.5:
                row.append(None)
                continue
            row.append(bm.verts.new((h.x + sx * (0.12 * (zc - p.z) + lift), p.y, p.z)))
        grid.append(row)
    for i in range(n):
        for j in range(n):
            q = (grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1])
            if all(q):
                bm.faces.new(q).material_index = mat_index


def wp(sx, y, z):
    return (sx * 1.2, RL.warp_y(1.0, y), RL.warp_z(1.0, z))


def yc(x, y0=-2.30, bow=0.085):
    return y0 + bow * min(abs(x) / 0.95, 1.0) ** 2


def band(bm, xs, z0, z1, dy0, dy1, mi):
    a = [bm.verts.new((x, yc(x) + dy0, z0)) for x in xs]
    b = [bm.verts.new((x, yc(x) + dy1, z1)) for x in xs]
    strip(bm, a, b, mi)
    return a, b


def build_rear():
    wipe(["body_rear", "light_tail", "light_brake", "branding_plate", "thruster_rear", "bumper_rear", "fan_"])
    xs = [-0.93, -0.8, -0.6, -0.4, -0.2, 0.0, 0.2, 0.4, 0.6, 0.8, 0.93]
    deck = [Vector(RL.line_at(n, -9.0)) for n in ("L4", "L5", "L7", "C")]
    bm = bmesh.new()
    top = []
    for x in xs:
        zt = float(np.interp(abs(x), [p.x for p in deck][::-1], [p.z for p in deck][::-1]))
        top.append(bm.verts.new((x, RL.Y_REAR - 0.002, zt - 0.002)))
    lip = [bm.verts.new((x, yc(x) + 0.015, 0.885)) for x in xs]
    strip(bm, top, lip, 0)
    lip2 = [bm.verts.new((x, yc(x) + 0.035, 0.872)) for x in xs]
    strip(bm, lip, lip2, 0)
    a, b = band(bm, xs, 0.790, 0.575, 0.03, 0.02, 0)
    edge = [bm.verts.new((x, yc(x) + 0.045, 0.795)) for x in xs]
    strip(bm, edge, a, 0)
    und = [bm.verts.new((x, yc(x) + 0.09, 0.565)) for x in xs]
    strip(bm, b, und, 0)
    for s in (0, -1):
        q = [top[s], lip[s], lip2[s], edge[s], a[s], b[s], bm.verts.new((xs[s] * 1.0, RL.Y_REAR, 0.70))]
        bm.faces.new(q).material_index = 0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("bumper_rear", bm, ["paint"], angle=30)

    bm = bmesh.new()
    xl = [-0.91, -0.6, -0.3, 0.0, 0.3, 0.6, 0.91]
    a = [bm.verts.new((x, yc(x) + 0.04, 0.872)) for x in xl]
    b = [bm.verts.new((x, yc(x) + 0.05, 0.795)) for x in xl]
    strip(bm, a, b, 1)
    r0 = [bm.verts.new((x, yc(x) + 0.038, 0.847)) for x in xl]
    r1 = [bm.verts.new((x, yc(x) + 0.040, 0.829)) for x in xl]
    strip(bm, r0, r1, 0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("light_tail", bm, ["light_tail", "trim_black"], smooth=False)

    y0 = -2.30
    bm = bmesh.new()
    box(bm, (-0.66, y0 + 0.14, 0.14), (0.66, y0 + 0.18, 0.575), 1)
    box(bm, (-0.64, y0 + 0.0, 0.535), (0.64, y0 + 0.16, 0.56), 0)
    box(bm, (-0.62, y0 + 0.01, 0.405), (0.62, y0 + 0.16, 0.42), 0)
    box(bm, (-0.64, y0 - 0.01, 0.13), (0.64, y0 + 0.16, 0.15), 0)
    for x in (-0.31, 0.0, 0.31):
        box(bm, (x - 0.006, y0 + 0.005, 0.15), (x + 0.006, y0 + 0.16, 0.405), 0)
    for sx in (-1, 1):
        box(bm, (sx * 0.635 - 0.012, y0 - 0.01, 0.13), (sx * 0.635 + 0.012, y0 + 0.16, 0.56), 0)
        x0, x1 = sx * 0.66, sx * 0.995
        pts = [(x0, y0 + 0.02, 0.33), (x0, y0 + 0.02, 0.565), (x1, RL.Y_REAR + 0.01, 0.70), (x1, RL.Y_REAR + 0.01, 0.42)]
        vs = [bm.verts.new(p) for p in pts]
        bm.faces.new(vs).material_index = 0
        inner = [bm.verts.new(p) for p in ((x0, y0 + 0.02, 0.33), (x0, y0 + 0.02, 0.565), (x0, y0 + 0.30, 0.565), (x0, y0 + 0.30, 0.33))]
        bm.faces.new(inner).material_index = 0
        sidew = [bm.verts.new(p) for p in ((x1, RL.Y_REAR + 0.01, 0.42), (x1, RL.Y_REAR + 0.01, 0.70), (x1, RA - RR - 0.03, 0.62), (x1, RA - RR - 0.03, 0.42))]
        bm.faces.new(sidew).material_index = 0
        lowf = [bm.verts.new(p) for p in ((x0, y0 + 0.02, 0.33), (x1, RL.Y_REAR + 0.01, 0.42), (x1, RA - RR - 0.03, 0.42), (x0, RA - RR - 0.03, 0.33))]
        bm.faces.new(lowf).material_index = 0
    fl = [bm.verts.new(p) for p in ((-0.66, RA - 0.2, 0.125), (0.66, RA - 0.2, 0.125), (0.66, y0, 0.135), (-0.66, y0, 0.135))]
    bm.faces.new(fl).material_index = 0
    for x in (-0.48, -0.17, 0.17, 0.48):
        fan(bm, (x, y0 + 0.10, 0.285), 0.108, part="duct")
    for x in (-0.245, 0.0, 0.245, -0.50, 0.50):
        lathe(bm, [(y0 + 0.05, 0.022), (y0 + 0.14, 0.026), (y0 + 0.14, 0.015), (y0 + 0.05, 0.013)], segs=12, axis="y", center=(x, 0, 0.487), mat_index=1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("body_rear", bm, ["carbon", "trim_black", "metal_dark"])

    for k, x in enumerate((-0.48, -0.17, 0.17, 0.48)):
        fb = bmesh.new()
        fan(fb, (0, 0, 0), 0.108, part="rotor")
        bmesh.ops.recalc_face_normals(fb, faces=fb.faces)
        fo = new_obj("fan_%d" % (k + 1), fb, ["carbon", "trim_black", "metal_dark"], angle=40)
        fo.location = (x, y0 + 0.10, 0.285)
        fo["spin_axis_blender"] = "Y"
    for k, x in enumerate((-0.37, -0.123, 0.123, 0.37)):
        thruster_obj("thruster_rear_%d" % (k + 1), (x, y0 + 0.03, 0.487), (0, -1, 0), 0.046, 0.12, ["titanium", "trim_black"])

    bm = bmesh.new()
    for sx in (-1, 1):
        v = [bm.verts.new(p) for p in ((sx * 0.70, y0 + 0.022, 0.535), (sx * 0.90, y0 + 0.065, 0.56), (sx * 0.90, y0 + 0.065, 0.575), (sx * 0.70, y0 + 0.022, 0.55))]
        bm.faces.new(v if sx > 0 else v[::-1]).material_index = 0
    new_obj("light_brake", bm, ["light_tail"], smooth=False)

    bm = bmesh.new()
    c = Vector((0, y0 + 0.018, 0.645))
    w, h = 0.155, 0.078
    vs = [bm.verts.new(c + Vector((sx * w, -0.012, sz * h))) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    bm.faces.new(vs).material_index = 0
    vb = [bm.verts.new(c + Vector((sx * (w + 0.008), 0.0, sz * (h + 0.008)))) for sx, sz in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
    for k in range(4):
        bm.faces.new((vb[k], vb[(k + 1) % 4], vs[(k + 1) % 4], vs[k])).material_index = 0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("branding_plate", bm, ["plate"], smooth=False)


def hinges():
    from rd_split import empty, parent
    ob = bpy.data.objects
    for side, sx in (("l", -1), ("r", 1)):
        h = empty("door_hinge_" + side, Vector((sx * 0.86, RL.warp_y(0.86, 0.93), RL.warp_z(0.86, 0.84))), Vector((math.cos(math.radians(14)), 0, -sx * math.sin(math.radians(14)))))
        h["open_axis"] = "Y"
        h["open_deg"] = -66.0
        for n in ("door_" + side, "glass_door_" + side, "door_card_" + side):
            if n in ob:
                parent(ob[n], h)
    h = empty("trunk_hinge", (0, RL.Y_DECK, RL.warp_z(0, 0.955)))
    h["open_axis"] = "X"
    h["open_deg"] = 48.0
    for n in ("trunk", "glass_trunk"):
        if n in ob:
            parent(ob[n], h)
    fh = empty("flap_front_hinge", (0, RL.Y_FLAP_TE, RL.warp_z(0, 0.728)))
    fh["open_axis"] = "X"
    fh["open_deg"] = -12.0
    fh["pivot_edge"] = "trailing"
    fh["moving_edge"] = "leading, drops when open so air passes above and below the flap and over the windshield"
    if "flap_front" in ob:
        parent(ob["flap_front"], fh)
    for side, sx in (("l", -1), ("r", 1)):
        bo = ob.get("bargeboard_" + side)
        if bo is None:
            continue
        ys = [v.co.y for v in bo.data.vertices]
        xs = [abs(v.co.x) for v in bo.data.vertices if v.co.y > max(ys) - 0.02]
        zs = [v.co.z for v in bo.data.vertices]
        bh = empty("bargeboard_hinge_" + side, (sx * max(xs), max(ys), (min(zs) + max(zs)) / 2))
        bh["open_axis"] = "Z"
        bh["open_deg"] = sx * 9.0
        bh["pivot_edge"] = "leading"
        bh["moving_edge"] = "trailing, swings outboard"
        bh["deploys_with"] = "wing_pivot"
        parent(bo, bh)
    build_headlights()
    build_wing_parts()
    g = WING_GEO
    wipe(["wing_arm_hinge"])
    # both slide empties have local -Y along the slide line, so the game's deploy_m + deploy_axis moves them
    s1 = empty("wing_strut_slide", g["B"], -g["d"])
    s1["deploy_m"], s1["deploy_axis"] = g["L1"], "-Y"
    s1["motion"] = "first telescoping stage: slides out of the tail along its local -Y, up and rearward"
    s2 = empty("wing_rod_slide", g["B"], -g["d"])
    s2["deploy_m"], s2["deploy_axis"] = g["L2"], "-Y"
    s2["travel_m"] = g["travel"]
    s2["rise_deg"] = math.degrees(math.asin(g["d"].z))
    s2["motion"] = "second stage, child of wing_strut_slide: slides the same way again and carries the arms and the wing. travel_m is both stages together, rise_deg the slope of the slide line above horizontal"
    w = empty("wing_pivot", g["P"])
    w["open_axis"] = "X"
    w["open_deg"] = WING_PITCH["open"]
    w["low_drag_deg"] = WING_PITCH["low_drag"]
    w["air_brake_deg"] = WING_PITCH["air_brake"]
    w["raise_m"] = 0.0
    w["pitch_open_deg"] = WING_PITCH["open"]
    w["pitch_low_drag_deg"] = WING_PITCH["low_drag"]
    w["pitch_air_brake_deg"] = WING_PITCH["air_brake"]
    w["motion"] = "child of wing_rod_slide, at the front of the arms; the wing's own pitch (negative = leading edge down). It does not move the wing up or back"
    for n in ("wing_main", "wing_knuckle_l", "wing_knuckle_r"):
        if n in ob:
            parent(ob[n], w)
    for n in ("wing_strut_l", "wing_strut_r"):
        if n in ob:
            parent(ob[n], s1)
    parent(s2, s1)
    for n in ("wing_arm_l", "wing_arm_r", "wing_rod_l", "wing_rod_r"):
        if n in ob:
            parent(ob[n], s2)
    parent(w, s2)
