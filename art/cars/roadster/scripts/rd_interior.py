import bpy
import bmesh
import math
from mathutils import Vector, Matrix
from rd_common import *
from rd_details import nozzle, mirror_x, thruster_obj, thruster_bell, thruster_stack, body_bvh, project, cut_port, cut_side_poly
import rd_lines as RL
import rd_cabin as CB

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


TANK_C = (0.475, -0.145, 0.683)
TANK_R, TANK_L, TANK_D = 0.365, 0.56, 0.292
REAR_C = (0.0, -1.27, 0.755)
REAR_R, REAR_L, REAR_D = 0.355, 0.30, 0.30
V_CF, V_BK, V_AL, V_RB = range(4)
VMATS = ["copv", "metal_dark", "aluminium", "trim_black"]
POLE = 0.046


def axp(axis, c, a, u, w):
    return Vector(c) + (Vector((u, a, w)) if axis == "y" else Vector((a, u, w)))


def vessel(bm, c, r, L, depth, axis, segs=56, step=0.005, mi=V_CF, power=2.0):
    rd = r - step
    exponent = 2.0 / power
    t0 = math.asin((POLE / rd) ** (1/exponent))
    half = []
    for k in range(15):
        t = t0 + (math.pi / 2 - t0) * k / 14
        half.append((-L / 2 - depth * max(0, math.cos(t))**exponent, rd * math.sin(t)**exponent))
    barrel = [-L/2 + 0.008, -L/6, L/6, L/2 - 0.008]
    if axis == "y":
        barrel = [-0.272, -0.235, -0.218, -0.19, -0.162, -0.142, 0, 0.142, 0.162, 0.19, 0.218, 0.235, 0.272]
    prof = half + [(a, r) for a in barrel] + [(-a, rr) for a, rr in half[::-1]]
    s = [0.0]
    for (a0, r0), (a1, r1) in zip(prof, prof[1:]):
        s.append(s[-1] + math.hypot(a1 - a0, r1 - r0))
    uv = bm.loops.layers.uv.verify()
    rings = [[bm.verts.new(axp(axis, c, a, rr * math.cos(2 * math.pi * i / segs), rr * math.sin(2 * math.pi * i / segs))) for i in range(segs)] for a, rr in prof]
    for k in range(len(rings) - 1):
        for i in range(segs):
            j = (i + 1) % segs
            f = bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
            f.material_index = mi
            for l, (uu, vv) in zip(f.loops, ((i, k), (i + 1, k), (i + 1, k + 1), (i, k + 1))):
                l[uv].uv = (uu / segs * 6.0, s[vv] * 3.2)
    e = L / 2 + depth * math.cos(t0)**exponent
    for sg in (-1, 1):
        lathe(bm, [(sg * (e - 0.010), POLE + 0.020), (sg * (e + 0.008), POLE + 0.020), (sg * (e + 0.012), POLE + 0.014), (sg * (e + 0.012), POLE - 0.006), (sg * (e + 0.030), POLE - 0.006), (sg * (e + 0.030), 0.0005)], segs=28, axis=axis, center=c, mat_index=V_AL)
        for k in range(8):
            a = 2 * math.pi * k / 8
            q = axp(axis, c, sg * (e + 0.012), (POLE + 0.006) * math.cos(a), (POLE + 0.006) * math.sin(a))
            lathe(bm, [(-0.002, 0.0055), (0.004, 0.0055), (0.004, 0.0005)] if sg > 0 else [(-0.004, 0.0005), (-0.004, 0.0055), (0.002, 0.0055)], segs=6, axis=axis, center=q, mat_index=V_BK)
    return e


def saddle(bm, c, r, a, w, axis, zb, half=50.0, mi=V_BK, n=12):
    secs = []
    for k in range(n + 1):
        th = math.radians(-90 - half + 2 * half * k / n)
        u, z = (r + 0.005) * math.cos(th), (r + 0.005) * math.sin(th)
        secs.append([axp(axis, c, a - w / 2, u, z), axp(axis, c, a + w / 2, u, z), axp(axis, c, a + w / 2 + 0.012, u * 1.04, zb - c[2]), axp(axis, c, a - w / 2 - 0.012, u * 1.04, zb - c[2])])
    CB.loft(bm, secs, mi=lambda k, i: mi, caps=(mi, mi))
    secs = []
    for k in range(n + 1):
        th = math.radians(-90 - half - 2 + 2 * (half + 2) * k / n)
        cs, sn = math.cos(th), math.sin(th)
        secs.append([axp(axis, c, a - w / 2 - 0.006, (r + 0.0005) * cs, (r + 0.0005) * sn), axp(axis, c, a + w / 2 + 0.006, (r + 0.0005) * cs, (r + 0.0005) * sn), axp(axis, c, a + w / 2 + 0.006, (r + 0.0065) * cs, (r + 0.0065) * sn), axp(axis, c, a - w / 2 - 0.006, (r + 0.0065) * cs, (r + 0.0065) * sn)])
    CB.loft(bm, secs, mi=lambda k, i: V_RB, caps=(V_RB, V_RB))


def strap(bm, c, r, a, w, axis, half=50.0, t=0.0035, mi=V_BK, n=30):
    secs = []
    for k in range(n + 1):
        th = math.radians(-90 + half - 4 + (360 - 2 * half + 8) * k / n)
        cs, sn = math.cos(th), math.sin(th)
        secs.append([axp(axis, c, a - w / 2, (r + 0.001) * cs, (r + 0.001) * sn), axp(axis, c, a + w / 2, (r + 0.001) * cs, (r + 0.001) * sn), axp(axis, c, a + w / 2, (r + 0.001 + t) * cs, (r + 0.001 + t) * sn), axp(axis, c, a - w / 2, (r + 0.001 + t) * cs, (r + 0.001 + t) * sn)])
    CB.loft(bm, secs, mi=lambda k, i: mi, caps=(mi, mi))
    th = math.radians(62)
    secs = []
    for dth, rr in ((-5.5, 0.004), (-4.5, 0.016), (4.5, 0.016), (5.5, 0.004)):
        cs, sn = math.cos(th + math.radians(dth)), math.sin(th + math.radians(dth))
        secs.append([axp(axis, c, a - w / 2 - 0.004, (r + rr) * cs, (r + rr) * sn), axp(axis, c, a + w / 2 + 0.004, (r + rr) * cs, (r + rr) * sn), axp(axis, c, a + w / 2 + 0.004, (r + 0.002) * cs, (r + 0.002) * sn), axp(axis, c, a - w / 2 - 0.004, (r + 0.002) * cs, (r + 0.002) * sn)])
    CB.loft(bm, secs, mi=lambda k, i: V_AL, caps=(V_AL, V_AL))


def oriented(bm, fn, origin, direction, side=(1, 0, 0)):
    tmp = bmesh.new()
    fn(tmp)
    z = Vector(direction).normalized()
    x = Vector(side) - z * Vector(side).dot(z)
    x.normalize()
    y = z.cross(x)
    M = Matrix((x, y, z)).transposed().to_4x4()
    M.translation = Vector(origin)
    bmesh.ops.transform(tmp, matrix=M, verts=tmp.verts)
    CB.merge(bm, tmp)


def pipe(bm, pts, r, mi=V_BK, rad=0.06, segs=14, collars=True):
    path = CB.fillet(pts, rad, 6) if len(pts) > 2 else [Vector(p) for p in pts]
    CB.tube(bm, path, r, segs, mi)
    if collars:
        for a, b in ((path[0], path[1]), (path[-1], path[-2])):
            d = (Vector(b) - Vector(a)).normalized()
            oriented(bm, lambda t: lathe(t, [(0.0, 0.0005), (0.0, r + 0.007), (0.018, r + 0.007), (0.022, r + 0.002), (0.022, 0.0005)], segs=12, axis="z", mat_index=V_AL), a, d, (0.3, 0.5, 0.8))


def actuator(t):
    box(t, (-0.030, -0.020, 0.0), (0.030, 0.020, 0.028), V_BK)
    lathe(t, [(0.028, 0.0005), (0.028, 0.036), (0.165, 0.036), (0.172, 0.031), (0.192, 0.031), (0.192, 0.0005)], segs=24, axis="z", mat_index=V_RB)
    lathe(t, [(0.082, 0.0365), (0.082, 0.0385), (0.100, 0.0385), (0.100, 0.0365)], segs=24, axis="z", mat_index=V_AL)
    lathe(t, [(0.192, 0.012), (0.246, 0.012), (0.246, 0.0005)], segs=14, axis="z", mat_index=V_AL)
    box(t, (-0.020, -0.012, 0.240), (0.020, 0.012, 0.268), V_BK)
    for sx in (-1, 1):
        box(t, (sx * 0.047 - 0.003, -0.022, -0.004), (sx * 0.047 + 0.003, 0.022, 0.272), V_BK)
        lathe(t, [(-0.008, 0.0005), (-0.008, 0.007), (0.008, 0.007), (0.008, 0.0005)], segs=10, axis="x", center=(sx * 0.047, 0, 0.254), mat_index=V_AL)
        lathe(t, [(-0.008, 0.0005), (-0.008, 0.007), (0.008, 0.007), (0.008, 0.0005)], segs=10, axis="x", center=(sx * 0.047, 0, 0.012), mat_index=V_AL)
    box(t, (-0.050, -0.013, 0.248), (0.050, 0.013, 0.260), V_BK)
    box(t, (-0.050, -0.016, 0.004), (0.050, 0.016, 0.018), V_BK)


def valve(t, w=0.075, d=0.052, h=0.075):
    box(t, (-w / 2, -d / 2, -h / 2), (w / 2, d / 2, h / 2), V_BK)
    lathe(t, [(h / 2, 0.0005), (h / 2, 0.022), (h / 2 + 0.050, 0.022), (h / 2 + 0.056, 0.017), (h / 2 + 0.066, 0.017), (h / 2 + 0.066, 0.0005)], segs=16, axis="z", mat_index=V_AL)
    lathe(t, [(h / 2 + 0.066, 0.008), (h / 2 + 0.078, 0.008), (h / 2 + 0.078, 0.0005)], segs=8, axis="z", mat_index=V_RB)


def front_gap(body, under, sx, y0, y1, zt, xw, xd, zs):
    # open the sill from y0 forward to the wheel arch: the carbon panel and the black shell under it go,
    # and a black recess (end wall, a shallow wall behind the collar, a shelf and a deeper wall behind
    # the bell) closes what is left, so nothing shows through from the cabin
    poly = [(y0, 0.08), (y1 + 0.02, 0.08), (y1 + 0.02, zt), (y0, zt)]
    cut_side_poly(body, sx, poly)
    edge = [v.co.copy() for v in body.data.vertices if abs(v.co.y - y0) < 2e-4 and v.co.x * sx > 0.6 and v.co.z < zt + 0.002]
    if under is None or len(edge) < 3:
        return
    cut_side_poly(under, sx, poly, xmin=0.80)   # leaves the wheel arch liner alone
    out = [c for c in edge if abs(c.x) > max(abs(e.x) for e in edge) - 0.008]
    top_out = max(out, key=lambda c: c.z)
    knee = min(out, key=lambda c: c.z)
    bot_in = min(edge, key=lambda c: abs(c.x))
    hi = [c for c in edge if c.z > top_out.z - 0.006]
    top_in = min(hi, key=lambda c: abs(c.x))
    X = lambda c: abs(c.x)
    bm = bmesh.new()
    bm.from_mesh(under.data)

    def face(pts, want):
        f = bm.faces.new([bm.verts.new((sx * x, y, z)) for x, y, z in pts])
        f.normal_update()
        if f.normal.dot(Vector(want)) < 0:
            f.normal_flip()
        f.material_index = 0
        f.smooth = False

    xb, zb = X(bot_in) + 0.008, bot_in.z
    # the panel's square end
    face([(xw, y0, zt), (X(top_in), y0, top_in.z), (X(top_out), y0, top_out.z), (X(knee), y0, knee.z), (xw, y0, zs)], (0, 1, 0))
    face([(X(knee), y0, knee.z), (X(bot_in), y0, zb), (xd, y0, zs), (xw, y0, zs)], (0, 1, 0))
    # the recess
    face([(xw, y0, zs), (xw, y1, zs), (xw, y1, zt), (xw, y0, zt)], (sx, 0, 0))
    face([(xw, y0, zt), (xw, y1, zt), (X(top_out) - 0.004, y1, zt), (X(top_out) - 0.004, y0, zt)], (0, 0, -1))
    face([(xd, y0, zs), (xd, y1, zs), (xw, y1, zs), (xw, y0, zs)], (0, 0, -1))
    face([(xb, y0, zb), (xb, y1, zb), (xd, y1, zs), (xd, y0, zs)], (sx, 0, 0))
    bm.to_mesh(under.data)
    bm.free()


def cabin_straps(bm):
    """Two metal bands with rolled edges, isolation pads and recessed clamp fasteners."""
    cx, cy, cz = TANK_C
    for a in (-0.19, 0.19):
        saddle(bm, TANK_C, TANK_R, a, 0.066, "y", CB.FLOOR + 0.028)
        for w, lift, thick, mi in ((0.056, 0, 0.004, V_RB), (0.045, 0.003, 0.005, V_BK),
                                  (0.033, 0.007, 0.002, V_AL)):
            secs = []
            for k in range(53):
                th = math.radians(-43 + 266*k/52)
                secs.append([axp("y", TANK_C, a+u, (TANK_R+v)*math.cos(th), (TANK_R+v)*math.sin(th))
                             for u, v in ((-w/2, lift), (w/2, lift), (w/2, lift+thick), (-w/2, lift+thick))])
            CB.loft(bm, secs, mi=lambda k, i: mi, caps=(mi, mi))

        # A two-piece shoe on the inboard quadrant, facing the cockpit.
        theta = math.radians(143)
        nr = Vector((math.cos(theta), 0, math.sin(theta)))
        uz = Vector((math.sin(theta), 0, -math.cos(theta)))
        ux = Vector((0, -1, 0))
        c = Vector((cx, cy+a, cz)) + nr*TANK_R
        for s in (-1, 1):
            pos = c + uz * (s*0.027) + nr * 0.016
            CB.slab(bm, pos, ux, uz, nr, 0.033, 0.025, 0.005, 0.017, V_BK, V_BK, n=2)
            for x in (-0.019, 0.019):
                p = pos + ux*x
                for h, rad, mi, count in ((0.001, 0.008, V_AL, 12), (0.003, 0.006, V_BK, 6),
                                          (0.0033, 0.0031, V_RB, 6)):
                    rim = [ux * (rad*math.cos(t*math.tau/count)) + uz * (rad*math.sin(t*math.tau/count))
                           for t in range(count)]
                    CB.loft(bm, [[p+v+nr*d for v in rim] for d in (-0.001, h)],
                            mi=lambda k, i: mi, caps=(mi, mi))


def cabin_plate(bm):
    """Conformal ID plate. Match the same angular stations as the surface below it."""
    uv = bm.loops.layers.uv.verify()
    rows = []
    for k in range(5):
        t = math.radians(146.25 + k * 3.75)
        r = TANK_R + 0.0012
        rows.append([bm.verts.new(axp("y", TANK_C, u, r*math.cos(t), r*math.sin(t)))
                     for u in (0.135, -0.135)])
    for i, (a, b) in enumerate(zip(rows, rows[1:])):
        f = bm.faces.new([a[0], b[0], b[1], a[1]])
        f.material_index = len(VMATS)
        for l, (u, v) in zip(f.loops, ((0, i), (0, i+1), (1, i+1), (1, i))):
            l[uv].uv = (u, 1 - (1 + 89.5*v) / 512)


def build_rocket():
    wipe(["copv_", "plumbing", "thruster_down", "thruster_yaw", "thruster_fairing"])
    floor_z = CB.FLOOR

    # 400 L cabin tank (Rocket): lies fore-aft in the passenger seat position on two saddles
    bm = bmesh.new()
    # Fuller shoulders bring the scaled outside envelope to 400 L without
    # moving the ends through the dash or the bulkhead.
    e = vessel(bm, TANK_C, TANK_R, TANK_L, TANK_D, "y", segs=96, power=3.36)
    cabin_straps(bm)
    cx, cy, cz = TANK_C

    def mounts(b):
        for sx in (-1, 1):
            box(b, (cx + sx * 0.235 - 0.030, cy - 0.30, floor_z), (cx + sx * 0.235 + 0.030, cy + 0.30, floor_z + 0.030), V_AL)
            for a in (-0.27, -0.11, 0.11, 0.27):
                lathe(b, [(floor_z + 0.030, 0.0005), (floor_z + 0.036, 0.008), (floor_z + 0.030, 0.008)][::-1], segs=6, axis="z", center=(cx + sx * 0.235, cy + a, 0), mat_index=V_BK)
    CB.part(bm, mounts, 0.004, 2)

    yv = cy - e - 0.030 - 0.026

    def fittings(b):
        oriented(b, valve, (cx, yv, cz), (0, 0, 1))
        lathe(b, [(-0.004, 0.0005), (-0.004, 0.020), (0.012, 0.020), (0.014, 0.017), (0.014, 0.0005)], segs=16, axis="x", center=(cx - 0.0375 - 0.012, yv, cz + 0.012), mat_index=V_RB)
        pipe(b, [(cx, yv, cz - 0.0375), (cx, yv, CB.STEP_Z + 0.004)], 0.024, V_AL, collars=True)
        lathe(b, [(CB.STEP_Z, 0.0005), (CB.STEP_Z, 0.050), (CB.STEP_Z + 0.008, 0.050), (CB.STEP_Z + 0.008, 0.0005)], segs=20, axis="z", center=(cx, yv, 0), mat_index=V_BK)
        px = 0.822
        pipe(b, [(cx + 0.0375, yv, cz), (px, yv, cz), (px, yv, CB.STEP_Z + 0.040), (px, CB.STEP_Y + 0.03, CB.STEP_Z + 0.040), (px, CB.STEP_Y + 0.11, floor_z + 0.034), (px, 0.955, floor_z + 0.034), (px, 1.03, floor_z + 0.10)], 0.021, V_AL, rad=0.05)
        for y in (-0.42, -0.05, 0.32, 0.69):
            box(b, (px - 0.030, y - 0.014, floor_z), (px + 0.030, y + 0.014, floor_z + 0.060), V_BK)
        pipe(b, [(cx, yv, cz + 0.0375 + 0.078), (cx - 0.05, yv - 0.01, cz + 0.16), (cx - 0.10, yv - 0.03, cz + 0.17)], 0.006, V_AL, rad=0.03, segs=8, collars=False)
    CB.part(bm, fittings, 0.0025, 1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    cabin_plate(bm)
    new_obj("copv_cabin", bm, VMATS + ["copv_plate"], angle=40)

    # trunk tank: transverse, feeds the four rear thrusters through one actuated valve
    bm = bmesh.new()
    e = vessel(bm, REAR_C, REAR_R, REAR_L, REAR_D, "x")
    rx, ry, rz = REAR_C
    tz = 0.398

    def rmounts(b):
        for a in (-0.105, 0.105):
            saddle(b, REAR_C, REAR_R, a, 0.066, "x", tz, half=46.0)
            strap(b, REAR_C, REAR_R, a, 0.046, "x", half=46.0)
    CB.part(bm, rmounts, 0.004, 2)
    xv = -(e + 0.030 + 0.024)
    thr = sorted(o.location.x for o in bpy.data.objects if o.name.startswith("thruster_rear_"))
    thy = min([o.location.y for o in bpy.data.objects if o.name.startswith("thruster_rear_")] or [-2.32]) + 0.15
    thz = ([o.location.z for o in bpy.data.objects if o.name.startswith("thruster_rear_")] or [0.517])[0]

    def rfit(b):
        oriented(b, lambda t: valve(t, 0.048, 0.090, 0.090), (xv, ry, rz), (0, 0, 1))
        oriented(b, actuator, (xv + 0.005, ry - 0.055, rz + 0.030), (0.10, -0.50, 0.86), (1, 0, 0))
        my = thy + 0.055
        pipe(b, [(xv + 0.01, ry - 0.045, rz + 0.01), (xv + 0.05, -1.50, rz + 0.07), (-0.36, -1.70, 0.66), (-0.20, -1.725, 0.615), (0.0, -1.725, 0.605), (0.0, -1.93, 0.56), (0.0, my, thz)], 0.031, V_RB, rad=0.085, segs=16)
        if thr:
            CB.tube(b, [(thr[0] - 0.03, my, thz), (thr[-1] + 0.03, my, thz)], 0.027, 14, V_RB)
            for x in thr:
                CB.tube(b, [(x, my, thz), (x, thy - 0.005, thz)], 0.019, 12, V_AL)
                lathe(b, [(my - 0.02, 0.0005), (my - 0.02, 0.033), (my + 0.02, 0.033), (my + 0.02, 0.0005)], segs=14, axis="y", center=(x, 0, thz), mat_index=V_RB)
    CB.part(bm, rfit, 0.0025, 1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("copv_trunk", bm, VMATS, angle=40)

    # down and yaw thrusters and the lines the cabin tank feeds them through
    # front pair: on the body side behind the front wheel, under a body-colour bullet fairing, as on the
    # car shown in the hangar photo (to_Tesla-Roadster-Rocket-Nozzles...). All four down-thrusters are
    # fixed: the bell hangs below the fairing (front) or below the blade (rear), parked or firing.
    # The black sill panel is not notched for the front nozzle: it stops with a square end just behind
    # the nozzle's collar, and the nozzle hangs in the open gap between that end and the tyre
    # (reference/THRUSTER.md). GAP_Y is where the panel ends; the recess behind the nozzle is black.
    # F_STOW/R_STOW are where the top of the assembly sits; F_DEP/R_DEP how far below it the bell hangs.
    fty = 0.925
    sec = RL.section(RL.unwarp_y(0.97, fty))
    ftx, ftz = float(sec[3][0]), float(sec[3][2])
    F_STOW, F_DEP = ftz + 0.004, 0.115
    R_STOW, R_DEP = 0.350, 0.146
    RX, RY = 0.765, -1.998
    body = bpy.data.objects["body"]
    blade = bpy.data.objects.get("body_blade")
    import rd_body2
    GAP_Y, GAP_F = fty - 0.046, 1.012
    WALL_X, DEEP_X, SHELF_Z = 0.972, 0.905, 0.232
    under = bpy.data.objects.get("body_under")
    for sx, tag in ((-1, "l"), (1, "r")):
        def brackets(b, sx=sx):
            for y0, y1 in ((0.078, 0.062), (0.066, 0.036)):
                CB.tube(b, [(0.0, y0, -0.027), (-sx * 0.022, (y0 + y1) / 2, -0.046), (-sx * 0.050, y1, -0.064)], 0.0032, 6, 2)
            box(b, (-0.007, 0.004, 0.030), (0.007, 0.016, 0.040), 2)
        thruster_stack("thruster_down_f" + tag, (sx * (ftx - 0.004), fty, F_STOW - F_DEP), (0, 0, -1), mats=["silver_dark", "silver_dark", "silver_dark", "trim_black"], extra=brackets)
        front_gap(body, under, sx, GAP_Y, GAP_F, ftz - 0.0005, WALL_X, DEEP_X, SHELF_Z)
        if blade is not None:
            cut_port(blade, (sx * RX, RY, 0.338), (0, 0, -1), 0.045)
        thruster_bell("thruster_down_r" + tag, (sx * RX, RY, R_STOW - R_DEP), (0, 0, -1), 0.039, 0.066, 0.016, 0.029, 0.16, 0.036, ring=0.02, mats=["silver_dark", "silver_dark", "silver_dark", "trim_black"])
    rd_body2.apply_normals(body)


    fr_ = 0.05
    ft_top = ftz + 0.245
    fprof = [(ftz + 0.002, 0.0005), (ftz + 0.002, fr_ * 0.93), (ftz, fr_ * 0.97), (ftz + 0.003, fr_)]
    for k in range(1, 15):
        f = k / 14
        fprof.append((ftz + 0.003 + (ft_top - ftz - 0.003) * f, max(0.0005, fr_ * (1 - f ** 2.6) ** 0.62)))
    for sx, tag in ((-1, "l"), (1, "r")):
        fb = bmesh.new()
        lathe(fb, fprof, segs=32, axis="z", center=(sx * ftx, fty, 0), mat_index=0)
        fb.verts.ensure_lookup_table()
        # stands 39 mm proud of the body at its base; the half inside the body is kept thin so that it
        # stays inside the body's skin and out of the footwell
        for v in fb.verts:
            d = v.co.x - sx * ftx
            v.co.x = sx * (ftx - 0.004) + d * (0.86 if d * sx > 0 else 0.50)
        bmesh.ops.recalc_face_normals(fb, faces=fb.faces)
        new_obj("thruster_fairing_f" + tag, fb, ["paint"], angle=40)

    bm = bmesh.new()
    fy = FA - FR - 0.10
    ftop = F_STOW + 0.205
    # the rear risers run straight up from each nozzle, through the carbon shelf and into the white body,
    # as on the real car. The nozzle's own pipe ends inside this sleeve
    SLV0, RISE = R_STOW + 0.088, 0.815
    px = 0.822
    lines = [
        ([(px, 1.03, floor_z + 0.10), (px, 1.10, 0.34), (0.62, 1.17, 0.34)], 0.021),
        ([(0.62, 1.17, 0.34), (-0.62, 1.17, 0.34)], 0.021),
        ([(0.62, 1.17, 0.34), (0.86, fy + 0.05, 0.36), (ftx - 0.03, fty + 0.06, ftop - 0.065), (ftx - 0.014, fty + 0.010, ftop - 0.065)], 0.013),
        ([(-0.62, 1.17, 0.34), (-0.86, fy + 0.05, 0.36), (-(ftx - 0.03), fty + 0.06, ftop - 0.065), (-(ftx - 0.014), fty + 0.010, ftop - 0.065)], 0.013),
        ([(0.62, 1.17, 0.34), (0.66, 1.75, 0.36), (0.78, 1.95, 0.38)], 0.015),
        ([(-0.62, 1.17, 0.34), (-0.66, 1.75, 0.36), (-0.78, 1.95, 0.38)], 0.015),
        ([(cx, yv, CB.STEP_Z + 0.004), (cx, yv, 0.275), (0.56, -0.95, 0.275), (0.60, -1.72, 0.50), (0.66, -1.86, RISE - 0.03), (RX - 0.03, RY + 0.03, RISE - 0.02)], 0.019),
        ([(0.56, -0.95, 0.275), (-0.56, -0.95, 0.275), (-0.60, -1.72, 0.50), (-0.66, -1.86, RISE - 0.03), (-(RX - 0.03), RY + 0.03, RISE - 0.02)], 0.019),
    ]
    for ln, rr in lines:
        pipe(bm, ln, rr, 0, rad=0.05, segs=10, collars=False)
    for c in ((0.62, 1.17, 0.34), (-0.62, 1.17, 0.34), (0.56, -0.95, 0.275)):
        box(bm, (c[0] - 0.035, c[1] - 0.035, c[2] - 0.035), (c[0] + 0.035, c[1] + 0.035, c[2] + 0.035), 1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for sx in (-1, 1):
        CB.tube(bm, [(sx * RX, RY, SLV0), (sx * RX, RY, RISE)], 0.034, 20, 2)
        for z0, z1, rc in ((SLV0, SLV0 + 0.016, 0.040), (0.606, 0.622, 0.043), (0.574, 0.594, 0.043)):
            CB.tube(bm, [(sx * RX, RY, z0), (sx * RX, RY, z1)], rc, 20, 2)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("plumbing", bm, ["aluminium", "metal_dark", "trim_black"], angle=40)

    for sx, tag in ((-1, "l"), (1, "r")):
        tree, tb = body_bvh()
        h, nrm = project(tree, (sx * 1.6, YAW_Y, YAW_Z), (-sx, 0, 0))
        tb.free()
        if h is None:
            continue
        nrm = Vector(nrm).normalized()
        if nrm.x * sx < 0:
            nrm = -nrm
        cut_port(body, h, nrm, YAW_R + 0.003)
        rd_body2.apply_normals(body)
        thruster_bell("thruster_yaw_" + tag, Vector(h) + nrm * 0.0005, nrm, YAW_R, 0.058, 0.013, 0.017, 0.05, 0.022, ring=0.018, mats=["silver_dark", "silver_dark", "silver_dark", "trim_black"], bezel=0.006)
