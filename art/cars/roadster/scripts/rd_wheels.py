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


# The outer crest stays on the xF plane inside the rim lip. In radial
# section the inner face of each spoke slopes down with the white vane,
# forming a right triangle with its deepest end at the hub.
VANE_DROP = .053


def face_build(bm, Rf, xF):
    pitch = math.tau / NSPOKE
    half = pitch / 2
    outer = Rf + .001
    forward = (1, 0, 0)
    divisions = 12

    def polar(x, r, angle):
        return bm.verts.new((x, r * math.cos(angle), r * math.sin(angle)))

    def vane_x(r):
        # The outer shoulder rolls into the narrow ring at the bead.
        u = (outer - r) / (.70 * Rf)
        shoulder = min(1, u / .16)
        slope = max(0, (u - .16) / .84)
        return xF - .002 + .001 * shoulder - VANE_DROP * slope

    def arc(theta, x, r, a, n):
        return [polar(x, r, theta + a*(2*j/n-1)) for j in range(n+1)]

    def band(a, b, mat, want):
        for j in range(len(a)-1):
            face(bm, (a[j], a[j+1], b[j+1], b[j]), mat, want)

    def vane(theta):
        # The straight sides of the triangular flap sit just under the
        # machined borders. Split the outer bevel to keep a crisp crescent.
        edge = .148 * Rf
        ri = edge / math.sin(half)
        tip = polar(vane_x(ri), ri, theta)
        last = None
        for t in (.042, .13, .28, .50, .70, .82, .84, .86, .97, 1):
            r = lin(ri, outer, t)
            width = half - math.asin(lin(edge, .124*Rf, t) / r)
            row = arc(theta, vane_x(r), r, width, divisions)
            if last is None:
                for a, b in zip(row, row[1:]):
                    face(bm, (tip, a, b), M_WHITE, forward)
            else:
                band(last, row, M_WHITE, forward)
            last = row

    def fork(theta):
        # Each side of the V has a narrow, peaked silver arris, black
        # flanks and a tapered bronze inset. Matching mitres join at the hub.
        steps = (0, .04, .095, .14, .28, .50, .64, .78, .89, .96, 1)
        for sign in (-1, 1):
            phi = theta + sign * half
            toward = (0, sign*math.sin(phi), -sign*math.cos(phi))
            rows = []
            for t in steps:
                # Width is measured transversely from the adjacent slot axis.
                root = lin(.112, .103, t)
                lip = lin(.153, .126, t)
                w = lip - root
                # Cross-section from the slot wall over the crest to the flap.
                # The depth scales with the separation of the two planes.
                inset = max(0, min(1, (.78-t)/.68))
                stripe = .006 + .11 * inset
                section = [(root, 1.10), (root, .10), (root+.13*w, .025),
                           (root+.48*w, 0), (lip-.10*w, .025), (lip, .095),
                           (lip, .39-stripe), (lip-.010*inset, .43-stripe),
                           (lip-.010*inset, .43+stripe), (lip, .47+stripe), (lip, 1.10)]
                row = []
                for offset, depth in section:
                    d = offset * Rf
                    r = lin(d / math.sin(half), outer, t)
                    a = phi - sign * math.asin(d/r)
                    x = xF - depth * (xF - vane_x(r) + .006)
                    row.append(polar(x, r, a))
                rows.append(row)
            mats = [M_RIM, M_HUB, M_FRAME, M_FRAME, M_HUB, M_BLADE,
                    M_HUB, M_GOLD, M_RIM, M_BLADE]
            for i, (a, b) in enumerate(zip(rows, rows[1:])):
                for j, mi in enumerate(mats):
                    if j == 7 and (i == 0 or steps[i] >= .78):
                        mi = M_RIM
                    want = forward
                    if j == 0:
                        want = tuple(-c for c in toward)
                    elif j >= 5:
                        want = toward
                    face(bm, (a[j], a[j+1], b[j+1], b[j]), mi, want)

    def slot(phi, valve):
        # The split spokes leave the brake visible down a deep channel.
        # Short transverse bridges land the fork on the barrel at the rim.
        last = None
        for r, depth in ((.875,.056), (.89,.034), (.901,.022),
                         (.915,.018), (.991,.003), (1.005,.002)):
            row = arc(phi, xF-depth, Rf*r, math.asin(.107/r), 4)
            if last:
                band(last, row, M_HUB if r > .90 else M_RIM, forward)
            last = row
        if valve:
            y, z = pt(phi, .935*Rf, 0)
            stem = [(xF-.021,.009), (xF-.009,.009), (xF-.008,.006),
                    (xF+.001,.006), (xF+.002,.005)]
            lathe(bm, stem, 12, "x", (0,y,z), M_BLADE, cap=True)

    for i in range(NSPOKE):
        vane(pitch*i)
        fork(pitch*i)
        slot(pitch*i + half, i == 4)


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
        f = face(bm, hi, M_RIM, (1, 0, 0))
        bmesh.ops.triangulate(bm, faces=[f], quad_method="BEAUTY", ngon_method="BEAUTY")
        sg = signed_area_sign(poly)
        n = len(poly)
        for i in range(n):
            j = (i + 1) % n
            dy, dz = poly[j][0] - poly[i][0], poly[j][1] - poly[i][1]
            face(bm, (lo[i], lo[j], hi[j], hi[i]), M_HUB, tuple(Vector((0.0, dz, -dy)) * sg))


def hub_build(bm, xF, Rf):
    """A chamfered six-lobed forging with the cap and badge inside the rim."""
    xH = xF - .004
    # Angular stations on each arm, from the valley to the next valley.
    section = [(-30,.171), (-22,.172), (-15,.259), (-11,.28), (0,.288),
               (11,.28), (15,.259), (22,.172)]
    rings = []
    for k in range(4):
        row = []
        for i in range(NSPOKE):
            for angle,r in section:
                phi = math.radians(60*i + angle)
                x = [xH-.082,xH-.012,xH-.006,xH+.001][k]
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
