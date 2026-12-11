import bpy
import bmesh
import math
from mathutils import Vector, Matrix
from rd_common import *

NSPOKE = 6
WHEEL_MATS = ["rubber", "rim", "rim_disc", "wheel_gold", "gloss_black", "wheel_frame", "tyre_wall", "wheel_hub"]
M_RUB, M_RIM, M_WHITE, M_GOLD, M_BLADE, M_FRAME, M_WALL, M_HUB = range(8)


def face(bm, vs, mi, want):
    f = bm.faces.new(vs)
    f.material_index = mi
    f.normal_update()
    if f.normal.dot(Vector(want)) < 0:
        f.normal_flip()
    return f


def rev(bm, prof, segs, mats, phase=0.0):
    if isinstance(segs, int):
        angs = [2 * math.pi * i / segs + phase for i in range(segs)]
    else:
        angs = list(segs)
    n = len(angs)
    rings = []
    for (a, r) in prof:
        rings.append([bm.verts.new((a, r * math.cos(t), r * math.sin(t))) for t in angs])
    out = []
    for k in range(len(rings) - 1):
        mi = mats[k] if isinstance(mats, (list, tuple)) else mats
        for i in range(n):
            j = (i + 1) % n
            f = bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
            f.material_index = mi
            out.append((k, f))
    return rings, out


def lin(a, b, s):
    return a + (b - a) * s


def tyre_build(bm, h, R, Rr, side, segs):
    H = R - Rr
    half = [(h - 0.024, Rr - 0.003), (h - 0.013, Rr + 0.004), (h - 0.006, Rr + 0.010), (h - 0.003, Rr + 0.016),
            (h - 0.005, Rr + 0.021), (h - 0.004, Rr + 0.026), (h - 0.001, Rr + 0.45 * H), (h, Rr + 0.62 * H),
            (h - 0.003, Rr + 0.80 * H), (h - 0.010, R - 0.010), (h - 0.020, R - 0.004), (h - 0.034, R - 0.001), (h - 0.050, R)]
    inner = [(-a, r) for (a, r) in half]
    tread = []
    for g in (-0.36 * h, 0.16 * h):
        tread += [(g - 0.007, R), (g - 0.005, R - 0.007), (g + 0.005, R - 0.007), (g + 0.007, R)]
    outer = [(a, r) for (a, r) in reversed(half)]
    prof = inner + tread + outer
    nseg = len(prof) - 1
    mats = [M_RUB] * nseg
    shoulder = len(inner) + len(tread) + 3
    for k in range(9, nseg - 2):
        mats[k] = M_WALL
    _, faces = rev(bm, prof, segs, mats)
    uvl = bm.loops.layers.uv.verify()
    for k, f in faces:
        if f.material_index != M_WALL:
            continue
        unwrap = side * f.calc_center_median().y < 0
        for l in f.loops:
            x, y, z = l.vert.co
            u = math.atan2(side*y, z)/math.tau
            # Unwrap the seam on the back instead of stretching one quad.
            if unwrap and u > .49:
                u -= 1
            if k >= shoulder:
                row = 115 - 108*(math.hypot(y,z)-Rr)/H
            else:
                row = 320 + side*170*x/(h-.010)
            l[uvl].uv = (u, 1-row/512)


def rim_build(bm, h, Rr, Rf, xF, segs):
    prof = [(h - 0.026, Rr + 0.001), (h - 0.012, Rr + 0.001), (h - 0.0095, Rr - 0.002), (h - 0.011, Rr - 0.005),
            (xF + 0.0025, Rf + 0.0012), (xF, Rf), (-h + 0.020, Rf), (-h + 0.013, Rr - 0.006), (-h + 0.010, Rr - 0.002),
            (-h + 0.013, Rr + 0.001), (-h + 0.026, Rr + 0.001)]
    rev(bm, prof, segs, M_RIM)


def pt(phi, rho, o):
    c, s = math.cos(phi), math.sin(phi)
    return (rho * c - o * s, rho * s + o * c)


def rho_at_radius(line, r):
    p, q = line
    a = 1 + q * q
    b = 2 * p * q
    c = p * p - r * r
    return (-b + math.sqrt(max(b * b - 4 * a * c, 0.0))) / (2 * a)


def off(line, rho):
    return line[0] + line[1] * rho


# The face is nearly flat: the white panels dish in only a little. The spokes are ridges (/\ in section)
# that rise from the rim to a proud hub, so spokes and hub together read as a six-point star.
DISH = 0.014
HUB_PROUD = 0.009


def dish_at(r, Rf):
    rA = 0.235 * Rf
    s = min(max((r - rA) / (Rf - rA), 0.0), 1.0)
    return DISH * (1 - s) ** 1.25


def face_build(bm, Rf, xF):
    Rext = Rf + 0.0025
    rA = 0.235 * Rf
    dB = 0.040
    bev = 0.0022

    def lf(a, b):
        q = (b - a) / (Rf - rA)
        return (a - q * rA, q)

    def sub(u, v):
        return (u[0] - v[0], u[1] - v[1])

    o0 = lf(0.142 * Rf, 0.158 * Rf)
    o1 = sub(o0, lf(0.0080, 0.0055))
    oc = sub(o1, lf(0.0065, 0.0062))
    L = {"o0": o0, "o1": o1, "c": oc, "o2": (oc[0] - bev, oc[1])}
    t30 = math.tan(math.pi / NSPOKE)
    J, M = 8, 10

    def xW(r):
        return xF - 0.0042 - dish_at(r, Rf)

    def xT(yz, dz=0.0):
        return xF - dz - dish_at(math.hypot(*yz), Rf)

    def V(x, yz):
        return bm.verts.new((x, yz[0], yz[1]))

    def miter(phi, line):
        rho = line[0] / (t30 - line[1])
        return pt(phi, rho, off(line, rho))

    for k in range(NSPOKE):
        th = 2 * math.pi * k / NSPOKE
        phL = th - math.pi / NSPOKE
        phH = th + math.pi / NSPOKE
        apex = miter(phL, L["o0"])
        r_ap = math.hypot(*apex)
        rows = [r_ap + (Rext - r_ap) * (j / J) ** 0.9 for j in range(J + 1)]
        grid = [[V(xW(r_ap), apex)]]
        rhos = [None]
        for j in range(1, J + 1):
            r = rows[j]
            rl = rho_at_radius(L["o0"], r)
            pL = pt(phL, rl, off(L["o0"], rl))
            pH = pt(phH, rl, -off(L["o0"], rl))
            a0 = math.atan2(pL[1], pL[0])
            a1 = math.atan2(pH[1], pH[0])
            if a1 < a0:
                a1 += 2 * math.pi
            grid.append([V(xW(r), (r * math.cos(lin(a0, a1, i / M)), r * math.sin(lin(a0, a1, i / M)))) for i in range(M + 1)])
            rhos.append(rl)
        for i in range(M):
            face(bm, (grid[0][0], grid[1][i], grid[1][i + 1]), M_WHITE, (1, 0, 0))
        for j in range(1, J):
            for i in range(M):
                face(bm, (grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i]), M_WHITE, (1, 0, 0))
        tipB = miter(phL, L["o1"])
        tipC = miter(phL, L["c"])
        tipD = miter(phL, L["o2"])
        t0 = [grid[0][0], V(xT(tipB), tipB), V(xT(tipC), tipC), V(xT(tipD, bev * 1.4), tipD), V(xT(tipD, dB), tipD)]
        backs = {}
        for sd, phi, sg, col in (("L", phL, 1.0, 0), ("H", phH, -1.0, M)):
            strips = [t0]
            for j in range(1, J + 1):
                pts = []
                for key in ("o1", "c", "o2"):
                    rr = rho_at_radius(L[key], Rext) if j == J else rhos[j]
                    pts.append(pt(phi, rr, sg * off(L[key], rr)))
                strips.append([grid[j][col], V(xT(pts[0]), pts[0]), V(xT(pts[1]), pts[1]), V(xT(pts[2], bev * 1.4), pts[2]), V(xT(pts[2], dB), pts[2])])
            tch = tuple(Vector((0.0, math.sin(phi), -math.cos(phi))) * sg)
            for j in range(J):
                a, b = strips[j], strips[j + 1]
                for m, mi, want in ((0, M_FRAME, (1, 0, 0)), (1, M_FRAME, (1, 0, 0)), (2, M_FRAME, (1, 0, 0)), (3, M_GOLD, tch)):
                    face(bm, (a[m], b[m], b[m + 1], a[m + 1]), M_FRAME if (j == 0 and m == 3) else mi, want)
            backs[sd] = [s[4] for s in strips]
        eL, eH = backs["L"][-1].co, backs["H"][-1].co
        aL = math.atan2(eL.z, eL.y)
        aH = math.atan2(eH.z, eH.y)
        if aH < aL:
            aH += 2 * math.pi
        arc = [V(xF - dB, (Rext * math.cos(lin(aL, aH, i / M)), Rext * math.sin(lin(aL, aH, i / M)))) for i in range(1, M)]
        f = face(bm, backs["L"] + arc + backs["H"][::-1][:-1], M_RIM, (-1, 0, 0))
        bmesh.ops.triangulate(bm, faces=[f], quad_method="BEAUTY", ngon_method="BEAUTY")

    # Each spoke has two recessed champagne flanks below a narrow graphite
    # ridge. Its two edges open out into the polished borders of the inserts.
    for m in range(NSPOKE):
        phi = (2*m+1)*math.pi/NSPOKE
        et = Vector((0, -math.sin(phi), math.cos(phi)))
        rows = []
        for t in (0, .09, .15, .23, .38, .6, .76, .85, .91, .96, 1):
            rho = lin(.115*Rf, Rext, t)
            span = off(L["o2"], rho)
            edge = xF - dish_at(rho, Rf)
            crown = lin(xF + HUB_PROUD, xF + .002, t)
            w = span * (.39 + .56*t**3)
            lip = min(.008, (span-w)*.72)
            floor = edge - .010
            section = [(0, crown), (w*.70, crown-.002), (w, edge-.004),
                       (w+.0005, floor), (w+lip, floor+.003), (span, floor+.003),
                       (span, edge-.026)]
            section = [(-o, x) for o, x in section[:0:-1]] + section
            rows.append([V(x, pt(phi, rho, o)) for o,x in section])
        for i, (a,b) in enumerate(zip(rows,rows[1:])):
            for j in range(12):
                band = min(j,11-j)
                mat = [M_RIM, M_RIM, M_GOLD, M_HUB, M_BLADE, M_HUB][band]
                if i < 2 or i > 7:
                    mat = M_HUB
                face(bm, [a[j],a[j+1],b[j+1],b[j]], mat, (1,0,0) if band else tuple(et*(1 if j>5 else -1)))
        face(bm, rows[-1], M_HUB, (0,math.cos(phi),math.sin(phi)))
        if m == 4:
            # Short capped valve on one spoke at the rim end.
            y, z = pt(phi, .933*Rf, 0)
            revs = [(xF+.001,.009), (xF+.006,.009), (xF+.007,.006), (xF+.013,.006), (xF+.014,.005)]
            lathe(bm, revs, 12, "x", (0,y,z), M_BLADE, cap=True)


def signed_area_sign(poly):
    a = 0.0
    n = len(poly)
    for i in range(n):
        x0, y0 = poly[i]
        x1, y1 = poly[(i + 1) % n]
        a += x0 * y1 - x1 * y0
    return 1.0 if a > 0 else -1.0


def logo_build(bm, xl, s):
    top = [(x / 10.0, 1.0 - 0.10 * (x / 10.0) ** 2) for x in range(-9, 10, 3)]
    crest = top + [(x, y - 0.085) for (x, y) in reversed(top)]
    tee_top = [(x / 10.0, 0.83 - 0.10 * (x / 10.0) ** 2) for x in range(-10, 11, 4)]
    tee = tee_top + [(1.0, 0.70), (0.55, 0.64), (0.17, 0.57), (0.045, -1.0), (-0.045, -1.0), (-0.17, 0.57), (-0.55, 0.64), (-1.0, 0.70)]
    for poly in (crest, tee):
        lo = [bm.verts.new((xl - 0.0005, s * x, s * (y - 0.05))) for (x, y) in poly]
        hi = [bm.verts.new((xl + 0.0019, s * x, s * (y - 0.05))) for (x, y) in poly]
        f = face(bm, hi, M_FRAME, (1, 0, 0))
        bmesh.ops.triangulate(bm, faces=[f], quad_method="BEAUTY", ngon_method="BEAUTY")
        sg = signed_area_sign(poly)
        n = len(poly)
        for i in range(n):
            j = (i + 1) % n
            dy, dz = poly[j][0] - poly[i][0], poly[j][1] - poly[i][1]
            face(bm, (lo[i], lo[j], hi[j], hi[i]), M_HUB, tuple(Vector((0.0, dz, -dy)) * sg))


def hub_build(bm, xF, Rf):
    """A chamfered six-lobed forging and a flush, separately turned centre cap."""
    xH = xF + HUB_PROUD
    # Angular stations on each arm, from the valley to the next valley.
    section = [(-30,.171), (-22,.172), (-15,.244), (-11,.253), (0,.255),
               (11,.253), (15,.244), (22,.172)]
    rings = []
    for k in range(4):
        row = []
        for i in range(NSPOKE):
            for angle,r in section:
                phi = math.radians(30 + 60*i + angle)
                x = [xH-.035,xH-.008,xH-.005,xH+.001][k]
                if k == 2 and abs(angle) <= 11:
                    x += .005
                rr = [r,r,r-.009,.122][k]*Rf
                row.append(bm.verts.new((x,rr*math.cos(phi),rr*math.sin(phi))))
        rings.append(row)
    for k,(a,b) in enumerate(zip(rings,rings[1:])):
        for j in range(len(a)):
            h = (j+1)%len(a)
            want = a[j].co.copy()
            want.x = 0 if k == 0 else .12
            face(bm, (a[j],a[h],b[h],b[j]), M_HUB, want)
    rc = .121*Rf
    x = xH + .003
    rings, _ = rev(bm, [(x-.018,rc+.002), (x-.002,rc+.002), (x-.001,rc-.001),
                         (x,rc-.002), (x+.001,rc-.0035), (x+.002,rc-.006)], 48,
                   [M_RIM, M_BLADE, M_BLADE, M_FRAME, M_HUB])
    face(bm, rings[-1], M_HUB, (1,0,0))
    logo_build(bm, x+.002, .56*rc)


def wheel_mesh(R, W, side, Rr):
    bm = bmesh.new()
    h = W / 2
    Rf = Rr - 0.0075
    xF = h - 0.017
    tyre_build(bm, h, R, Rr, side, 96)
    rim_build(bm, h, Rr, Rf, xF, 96)
    face_build(bm, Rf, xF)
    hub_build(bm, xF, Rf)
    bm.normal_update()
    if side < 0:
        bmesh.ops.scale(bm, vec=(-1, 1, 1), verts=bm.verts)
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    return bm


def brake_mesh(R, side, part, Rr):
    bm = bmesh.new()
    Rd = Rr - 0.078
    if part == "disc":
        prof = [(0.017, 0.099), (0.017, 0.126), (0.017, Rd), (0.0285, Rd), (0.0295, Rd - 0.005), (0.0405, Rd - 0.005),
                (0.0415, Rd), (0.053, Rd), (0.053, 0.126), (0.053, 0.101), (0.055, 0.099), (0.094, 0.099), (0.100, 0.093),
                (0.100, 0.036), (0.062, 0.036), (0.062, 0.093), (0.020, 0.093), (0.017, 0.096), (0.017, 0.099)]
        mats = [1, 0, 0, 2, 2, 2, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]
        rings, _ = rev(bm, prof, 56, mats)
        bmesh.ops.remove_doubles(bm, verts=rings[0] + rings[-1], dist=1e-6)
        for b in range(5):
            a = 2 * math.pi * b / 5
            c = Vector((0.1015, 0.072 * math.cos(a), 0.072 * math.sin(a)))
            ring = [bm.verts.new(c + Vector((0, 0.009 * math.cos(2 * math.pi * i / 8), 0.009 * math.sin(2 * math.pi * i / 8)))) for i in range(8)]
            face(bm, ring, 2, (1, 0, 0))
    else:
        a0, a1 = math.radians(-34), math.radians(34)
        sec = [(0.004, -0.064), (0.028, -0.064), (0.028, 0.004), (0.072, 0.004), (0.072, -0.064), (0.098, -0.064),
               (0.104, -0.045), (0.105, -0.005), (0.099, 0.012), (0.088, 0.022), (0.012, 0.022), (0.001, 0.006)]
        n = 12
        rings = []
        for i in range(n + 1):
            s = lin(-1.0, 1.0, i / n)
            a = lin(a0, a1, i / n)
            k = 1.0 - 0.45 * abs(s) ** 4
            ring = []
            for (x, dr) in sec:
                r = Rd + (dr if dr > 0 else dr * k)
                ring.append(bm.verts.new((x, -r * math.cos(a), r * math.sin(a))))
            rings.append(ring)
        m = len(sec)
        for i in range(n):
            for e in range(m):
                f = bm.faces.new((rings[i][e], rings[i][(e + 1) % m], rings[i + 1][(e + 1) % m], rings[i + 1][e]))
                f.material_index = 0
        for ring in (rings[0], rings[-1]):
            f = bm.faces.new(ring)
            f.material_index = 0
            bmesh.ops.triangulate(bm, faces=[f], quad_method="BEAUTY", ngon_method="BEAUTY")
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        for sgn in (-1, 1):
            a = math.radians(14) * sgn
            r = Rd - 0.026
            c = Vector((0.1065, -r * math.cos(a), r * math.sin(a)))
            ring = [bm.verts.new(c + Vector((0.0, 0.011 * math.cos(2 * math.pi * i / 10), 0.011 * math.sin(2 * math.pi * i / 10)))) for i in range(10)]
            face(bm, ring, 1, (1, 0, 0))
    bm.normal_update()
    if side < 0:
        bmesh.ops.scale(bm, vec=(-1, 1, 1), verts=bm.verts)
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
    return bm


def build_wheels():
    wipe(["wheel_", "disc_", "caliper_"])
    spec = {"fl": (-1, FA, FR, FTW, FTX, 0.2953), "fr": (1, FA, FR, FTW, FTX, 0.2953), "rl": (-1, RA, RR, RTW, RTX, 0.3138), "rr": (1, RA, RR, RTW, RTX, 0.3138)}
    for key, (s, y, R, W, tx, rim) in spec.items():
        o = new_obj("wheel_" + key, wheel_mesh(R, W, s, rim), WHEEL_MATS, angle=32)
        o.location = (s * tx, y, R)
        d = new_obj("disc_" + key, brake_mesh(R, s, "disc", rim), ["carbon_ceramic", "metal_dark", "trim_black"], angle=40)
        d.location = (s * (tx - 0.06), y, R)
        c = new_obj("caliper_" + key, brake_mesh(R, s, "cal", rim), ["caliper_bronze", "trim_black"], angle=40)
        c.location = (s * (tx - 0.075), y, R)
