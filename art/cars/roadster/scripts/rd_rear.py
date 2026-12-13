import bpy
import bmesh
import math
import numpy as np
from mathutils import Vector, Matrix
from rd_common import *
import rd_lines as RL
from rd_details import fan, thruster_tube, thruster_bell, ribbon, body_bvh

Y0 = -2.303
BOW = 0.069
NOZ_X = (-0.37, -0.123, 0.123, 0.37)
FAN_X = (-0.465, -0.15, 0.15, 0.465)
FAN_Z = 0.3705
NOZ_Z = 0.5175
FAN_R = 0.105
FAN_ZC = 0.335
FAN_TILT = math.radians(18.0)


XK_T, XE_T, SW_T = 0.445, 0.90, 0.076


def yc(x):
    u = abs(x) - XK_T
    h = 0.5 * (u + math.sqrt(u * u + 0.0004)) - 0.5 * (-XK_T + math.sqrt(XK_T * XK_T + 0.0004))
    return Y0 + SW_T * h / (XE_T - XK_T)


def sw(x):
    return 0.0


def blade_y(x):
    t = min(max((abs(x) - 0.655) / 0.33, 0.0), 1.0)
    return (Y0 + 0.02) + (RL.Y_REAR + 0.012 - (Y0 + 0.02)) * t - 0.04 * math.sin(math.pi * t)


def ring_tube(bm, path, y, r, mi, segs=10):
    n = len(path)
    rings = []
    for k, p in enumerate(path):
        p = np.array(p, float)
        a = np.array(path[max(k - 1, 0)], float)
        b = np.array(path[min(k + 1, n - 1)], float)
        t = b - a
        t = t / np.linalg.norm(t)
        nrm = np.array([-t[1], t[0]])
        ring = []
        for i in range(segs):
            ang = 2 * math.pi * i / segs
            o = p + nrm * r * math.cos(ang)
            ring.append(bm.verts.new((o[0], y + r * math.sin(ang), o[1])))
        rings.append(ring)
    for k in range(n - 1):
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i])).material_index = mi


def strip(bm, a, b, mi):
    for k in range(len(a) - 1):
        bm.faces.new((a[k], a[k + 1], b[k + 1], b[k])).material_index = mi


def beam(bm, path, w, y_rear, depth, mi):
    n = len(path)
    rings = []
    for k, p in enumerate(path):
        p = np.array(p, float)
        a = np.array(path[max(k - 1, 0)], float)
        b = np.array(path[min(k + 1, n - 1)], float)
        t1 = p - a
        t2 = b - p
        t1 = t1 / np.linalg.norm(t1) if np.linalg.norm(t1) > 1e-9 else None
        t2 = t2 / np.linalg.norm(t2) if np.linalg.norm(t2) > 1e-9 else None
        t = t1 if t2 is None else (t2 if t1 is None else (t1 + t2) / np.linalg.norm(t1 + t2))
        nrm = np.array([-t[1], t[0]])
        c = 1.0 if (t1 is None or t2 is None) else max(0.5, float(t1 @ t))
        o = p + nrm * w / 2 / c
        i = p - nrm * w / 2 / c
        rings.append([bm.verts.new((o[0], y_rear, o[1])), bm.verts.new((i[0], y_rear, i[1])), bm.verts.new((i[0], y_rear + depth, i[1])), bm.verts.new((o[0], y_rear + depth, o[1]))])
    for k in range(n - 1):
        for j in range(4):
            bm.faces.new((rings[k][j], rings[k][(j + 1) % 4], rings[k + 1][(j + 1) % 4], rings[k + 1][j])).material_index = mi
    bm.faces.new(rings[0]).material_index = mi
    bm.faces.new(rings[-1][::-1]).material_index = mi


def prism(bm, poly, yfun, depth, mi):
    f = [bm.verts.new((x, yfun(x), z)) for x, z in poly]
    b = [bm.verts.new((x, yfun(x) + depth, z)) for x, z in poly]
    bm.faces.new(f).material_index = mi
    bm.faces.new(b[::-1]).material_index = mi
    n = len(poly)
    for k in range(n):
        bm.faces.new((f[k], b[k], b[(k + 1) % n], f[(k + 1) % n])).material_index = mi


def xprism(bm, poly, x0, x1, mi):
    a = [bm.verts.new((x0, y, z)) for y, z in poly]
    b = [bm.verts.new((x1, y, z)) for y, z in poly]
    bm.faces.new(a).material_index = mi
    bm.faces.new(b[::-1]).material_index = mi
    n = len(poly)
    for k in range(n):
        bm.faces.new((a[k], b[k], b[(k + 1) % n], a[(k + 1) % n])).material_index = mi


def polyline(pts, t):
    pts = np.array(pts, float)
    d = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))])
    return np.array([np.interp(t * d[-1], d, pts[:, c]) for c in range(pts.shape[1])])


def side_table():
    rows = []
    for s in np.linspace(-1.60, RL.Y_TAIL, 16):
        sc = RL.section(float(s))
        rows.append([float(v) for v in sc[3]])
    rows.sort(key=lambda r: r[1])
    return np.array(rows)


def jet_fan(bm, r):
    """A swept, twisted rotor. Local Y is the spindle, facing aft at -Y."""
    # Closed airfoils catch a highlight on both edges, even from below.
    # Keep the leading edge behind the rolled intake and clear the back wall.
    for k in range(11):
        rows = []
        for span in (0, .18, .52, .84, 1):
            radius = r * (.425 + .548 * span)
            stagger = .16 * span**2
            chord = .515 - .17 * span
            row = []
            for u, thickness in ((0, 0), (.12, .0023), (.5, .0026), (.90, .0012),
                                 (1, 0), (.90, -.0007), (.5, -.0011), (.12, -.0012)):
                angle = math.tau * k / 11 + stagger + chord * u
                y = (.041 - .015 * span) * (u - .38) - .006 * math.sin(math.pi*u)
                row.append(bm.verts.new((radius*math.sin(angle), y+thickness, radius*math.cos(angle))))
            rows.append(row)
        for a, b in zip(rows, rows[1:]):
            for i in range(len(a)):
                bm.faces.new((a[i-1], a[i], b[i], b[i-1])).material_index = 2
        for row in (rows[0], rows[-1]):
            bm.faces.new(row).material_index = 2

    # The long, hollow centre cone is visible even in the dark recess.
    shell = [(.032,.49), (.025,.505), (-.010,.50), (-.040,.46),
             (-.053,.42), (-.055,.40), (-.055,.377), (-.029,.37)]
    lathe(bm, [(y, r*f) for y,f in shell], 40, "y", mat_index=2)
    cone = [(-.029,.37), (-.029,.335), (-.036,.31), (-.060,.29),
            (-.103,.218), (-.123,.182), (-.125,.17), (-.125,.147),
            (-.122,.14), (-.067,.12), (-.067,.001)]
    lathe(bm, [(y, r*f) for y,f in cone], 40, "y", mat_index=1)


def fan_throat(bm, x):
    # Stationary lip and sleeve share the rotor's inclined coordinate system.
    # The throat continues past the blade tips to the plenum, with a dark
    # return behind it so daylight cannot shine through the assembly.
    centre = Vector((x, Y0 + .205, FAN_ZC))
    tilt = Matrix.Rotation(-FAN_TILT, 3, "X")
    section = [(-.008,1.092), (-.012,1.067), (-.012,1.039), (-.008,1.014),
               (0,1.004), (.04,1.004), (.069,1.045)]
    rings = lathe(bm, [(y, FAN_R*f) for y,f in section], 48, "y", mat_index=1)
    for row in rings:
        for v in row:
            v.co = centre + tilt @ v.co


def wing_tail(wl, thick=0.012):
    """Give the tail lip thickness and join it into wing_main."""
    w = bpy.data.objects.get("wing_main")
    if w is None:
        wl.free()
        return
    bmesh.ops.recalc_face_normals(wl, faces=wl.faces)
    wl.normal_update()
    if sum(f.normal.z - f.normal.y for f in wl.faces) < 0:
        bmesh.ops.reverse_faces(wl, faces=wl.faces)
        wl.normal_update()
    outer = list(wl.faces)
    vmap = {v: wl.verts.new(v.co - v.normal * thick) for v in list(wl.verts)}
    for f in outer:
        wl.faces.new([vmap[v] for v in reversed(f.verts)]).material_index = 0
    for e in [e for e in wl.edges if len(e.link_faces) == 1 and e.verts[0] in vmap and e.verts[1] in vmap]:
        a, b = e.verts
        wl.faces.new((a, b, vmap[b], vmap[a])).material_index = 0
    bmesh.ops.recalc_face_normals(wl, faces=wl.faces)
    o = new_obj("_tmp_wing_tail", wl, ["paint"], angle=35)
    for s in bpy.context.selected_objects:
        s.select_set(False)
    o.select_set(True)
    w.select_set(True)
    bpy.context.view_layer.objects.active = w
    bpy.ops.object.join()
    w.select_set(False)


def build_rear():
    wipe(["body_rear", "body_blade", "body_blade_back", "light_tail", "light_brake", "branding_plate", "branding_text", "thruster_rear", "bumper_rear", "fan_"])
    tsec = RL.section(RL.Y_TAIL)
    deck = [tsec[8], tsec[7], tsec[5], tsec[4]]
    dxs = [float(p[0]) for p in deck]
    dzs = [float(p[2]) for p in deck]
    dys = [float(p[1]) for p in deck]
    l3 = tsec[3]
    ty = lambda x: float(np.interp(abs(x), dxs, dys))
    zt = lambda x: float(np.interp(abs(x), dxs, dzs))
    XE = 0.893
    xs = [-XE, -0.8, -0.6, -0.4, -0.2, 0.0, 0.2, 0.4, 0.6, 0.8, XE]

    ZB_, ZL_ = 0.607, 0.770
    DT_, LEAN_, BOWH_, MS_, XS0_, KS_, DMAX_, WQ_ = 0.060, 0.110, 0.015, 1.30, 0.46, 32.0, 0.40, 1.15
    sstep = lambda t: (lambda u: u * u * (3 - 2 * u))(min(max(t, 0.0), 1.0))
    shelf_y = lambda x: yc(x) - 0.005 + (-2.17 - yc(x) + 0.005) * sstep((abs(x) - 0.72) / 0.10)
    und_slope = lambda x: -0.04 * sstep((abs(x) - 0.50) / 0.20)
    wq = lambda x: WQ_ + 2.0 * sstep((abs(x) - 0.60) / 0.15)
    zlip = lambda x: ZL_
    zund = lambda x, d: zlip(x) - und_slope(x) * d

    def hull_depth(x, t):
        back = DT_ + LEAN_ * t + BOWH_ * (abs(x) / 0.5) ** 2
        sidep = DT_ + MS_ * (abs(x) - XS0_) + 0.02 * t
        return math.log(math.exp(KS_ * back) + math.exp(KS_ * sidep)) / KS_

    DCAP = DMAX_ + 0.02

    def hull_point(x, s):
        dh = hull_depth(x, 0)
        lam = sstep((dh - (DCAP - 0.12)) / 0.12)
        dc = min(dh, DCAP)
        d2 = min(hull_depth(x, 1.0), DCAP)
        p0 = np.array((0.010, zlip(x) - 0.003))
        pc = np.array((dc, zund(x, dc)))
        p2 = np.array((d2, ZB_ + (zund(x, d2) - ZB_) * lam))
        w0, w1, w2 = (1 - s) ** 2, 2 * wq(x) * s * (1 - s), s * s
        return (w0 * p0 + w1 * pc + w2 * p2) / (w0 + w1 + w2)

    def hull_column(x):
        zl = zlip(x)
        pts = [(yc(x), 0.778), (yc(x), zl + 0.012), (yc(x) + 0.0035, zl + 0.0035)]
        for k in range(25):
            q = hull_point(x, k / 24)
            pts.append((yc(x) + float(q[0]), float(q[1])))
        return pts, True

    bm = bmesh.new()
    # The wing runs to the very back of the car: the shelf from the deck edge to the light bar and the
    # corner returns beside the bar are the wing's trailing edge, so they are built into wing_main and
    # lift with it. Only the fascia under the bar stays on the body.
    wl = bmesh.new()
    tops = [(x, ty(x) - 0.001, zt(x) - 0.001) for x in xs]
    lips = [(x, yc(x) + 0.004, zt(x) - 0.012) for x in xs]
    lip2s = [(x, yc(x) + 0.03, zt(x) - 0.022) for x in xs]
    wt_, wp_, wq_ = ([wl.verts.new(q) for q in row] for row in (tops, lips, lip2s))
    strip(wl, wt_, wp_, 0)
    strip(wl, wp_, wq_, 0)
    rows = []
    for z, dy in ((0.817, 0.018), (0.790, -0.002), (0.778, 0.0)):
        rows.append([bm.verts.new((x, yc(x) + dy, z)) for x in xs])
    for a, b in zip(rows, rows[1:]):
        strip(bm, a, b, 0)
    for s_, sg in ((0, -1), (-1, 1)):
        colp = [tops[s_], lips[s_], lip2s[s_]] + [tuple(r[s_].co) for r in rows]
        zt_, zb_ = float(deck[3][2]), float(l3[2])
        if zb_ < 0.776:
            colp.append((xs[s_], yc(xs[s_]) + 0.02 * (0.778 - zb_) / 0.06, zb_))
        xt_, xb_ = float(deck[3][0]), float(l3[0])
        sidep = []
        for q in colp:
            w = min(max((zt_ - q[2]) / (zt_ - zb_), 0.0), 1.0)
            sidep.append((sg * (xt_ + (xb_ - xt_) * w), float(deck[3][1]) + (float(l3[1]) - float(deck[3][1])) * w, zt_ + (zb_ - zt_) * w))
        strip(wl, [wl.verts.new(q) for q in colp[:4]], [wl.verts.new(q) for q in sidep[:4]], 0)
        strip(bm, [bm.verts.new(q) for q in colp[3:]], [bm.verts.new(q) for q in sidep[3:]], 0)
        # black return behind the wing's corner, seen when the wing is up
        strip(bm, [bm.verts.new((q[0] - sg * .050, q[1] + .038, min(.856, q[2] - .022))) for q in colp[:4]], [bm.verts.new((q[0] - sg * .050, q[1] + .038, min(.856, q[2] - .022))) for q in sidep[:4]], 1)
    wing_tail(wl)
    hst = side_table()
    skin_x = lambda y: float(np.interp(y, hst[:, 1], hst[:, 0])) - 0.004
    hcols = []
    for i in range(161):
        x = -XE + 2 * XE * i / 160
        pts, hull = hull_column(x)
        edge = i in (0, 160)
        hcols.append(([bm.verts.new(((1 if x > 0 else -1) * max(XE, skin_x(y)) if edge else x, y, z)) for y, z in pts], hull))
    for (a, ha), (b, hb) in zip(hcols, hcols[1:]):
        if ha == hb:
            strip(bm, a, b, 0)
        else:
            strip(bm, a[:4], b[:4], 0)
    # Close the rear-quarter returns ahead of the wheel liner. Leave
    # the diffuser mouth open but hide the road behind the fascia.
    for side in (-1, 1):
        rows = []
        for x, y in ((.48,-2.015), (.61,-2.025), (.735,-2.065), (.85,-2.085), (.859,-2.052)):
            rows.append([bm.verts.new((side*x,y+dy,z)) for dy,z in
                         ((.085,.435),(.018,.574),(0,.621),(-.01,.740),(.02,.79))])
        for a,b in zip(rows, rows[1:]):
            strip(bm, a, b, 1)
        # A folded black cheek under the lifting corner and behind the lamp.
        strip(bm, [bm.verts.new((side*x, y, .59)) for x,y in ((.826,-2.131),(.854,-2.099),(.862,-1.93))],
              [bm.verts.new((side*x, y, .831)) for x,y in ((.826,-2.131),(.854,-2.099),(.862,-1.93))], 1)
    # Reversing camera in the dark strip above the registration plate,
    # with two inset satin reflectors tucked under the body-colour lip.
    box(bm, (-.13, Y0+.004, .773), (.13, Y0+.03, .790), 1)
    box(bm, (-.024, Y0+.005, .762), (.024, Y0+.032, .781), 1)
    for sign in (-1, 1):
        x = sign*.097
        box(bm, (x-.018, Y0+.002, .769), (x+.018, Y0+.023, .774), 1)
        box(bm, (x-.015, Y0+.003, .767), (x+.015, Y0+.022, .770), 3)
    lathe(bm, [(.003,.010),(-.002,.010),(-.004,.008),(-.004,.006)], 20,
          "y", (0,Y0+.006,.772), mat_index=1)
    lathe(bm, [(-.004,.006),(-.005,.004),(-.0055,.001)], 20,
          "y", (0,Y0+.006,.772), mat_index=2, cap=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("bumper_rear", bm, ["paint", "trim_black", "glass_dark", "aluminium"], angle=35)

    bm = bmesh.new()
    xl = [-0.859, -0.8, -0.6, -0.3, 0.0, 0.3, 0.6, 0.8, 0.859]
    xb = [-0.856, -0.8, -0.6, -0.3, 0.0, 0.3, 0.6, 0.8, 0.856]
    # The fixed light housing ends below the swept path of the two
    # four-bar linkages. Its top edge rolls back into the deck recess.
    ht = [bm.verts.new((x, yc(x) + .019, .899)) for x in xl]
    h0 = [bm.verts.new((x, yc(x) + 0.026, 0.890)) for x in xl]
    h1 = [bm.verts.new((x, yc(x) + 0.026, 0.864)) for x in xl]
    h2 = [bm.verts.new((x, yc(x) + 0.022, 0.851)) for x in xl]
    h3 = [bm.verts.new((x, yc(x) + 0.022, 0.827)) for x in xl]
    h4 = [bm.verts.new((x, yc(x) + 0.018, 0.817)) for x in xl]
    hr = [bm.verts.new((x, yc(x) + .030, .895)) for x in xl]
    strip(bm, hr, ht, 1)
    strip(bm, ht, h0, 1)
    strip(bm, h0, h1, 1)
    strip(bm, h1, h2, 1)
    strip(bm, h2, h3, 2)
    strip(bm, h3, h4, 1)
    b0 = [bm.verts.new((x, yc(x) + 0.0245, 0.888)) for x in xb]
    b1 = [bm.verts.new((x, yc(x) + 0.0245, 0.866)) for x in xb]
    strip(bm, b0, b1, 0)
    # Polished upper and lower lens edges over a smoked channel.
    for z in (.865, .889):
        a = [bm.verts.new((x, yc(x)+.024, z-.001)) for x in xb]
        b = [bm.verts.new((x, yc(x)+.021, z+.001)) for x in xb]
        strip(bm, a, b, 2)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("light_tail", bm, ["light_tail", "trim_black", "glass_dark"], smooth=False)

    bm = bmesh.new()

    def fil(pts, r, n=6):
        out = [pts[0]]
        for i in range(1, len(pts) - 1):
            p = np.array(pts[i], float)
            a = np.array(pts[i - 1], float) - p
            b = np.array(pts[i + 1], float) - p
            a = a / np.linalg.norm(a)
            b = b / np.linalg.norm(b)
            d = r / math.tan(math.acos(float(a @ b)) / 2)
            p0, p1 = p + a * d, p + b * d
            for k in range(n + 1):
                s_ = k / n
                q = (1 - s_) ** 2 * p0 + 2 * (1 - s_) * s_ * p + s_ * s_ * p1
                out.append((float(q[0]), float(q[1])))
        out.append(pts[-1])
        return out

    ZLG, SLF, TH, YBK, YTF = 0.216, 0.324, 0.008, Y0 + 0.285, -2.246
    hoop_y = lambda z: -2.285 - (z - 0.45) * 0.166
    half = [(0.634, ZLG), (0.634, 0.489), (0.50, 0.578)]
    path = fil([(-x, z) for x, z in half] + [(x, z) for x, z in half[::-1]], 0.035)
    zend = ZLG - (YBK - hoop_y(ZLG)) * SLF
    rings = []
    for i, (x, z) in enumerate(path):
        a = np.array(path[max(i - 1, 0)], float)
        b = np.array(path[min(i + 1, len(path) - 1)], float)
        d = (b - a) / np.linalg.norm(b - a)
        n_ = np.array((-d[1], d[0]))
        o = np.array((x, z)) + n_ * TH / 2
        q = np.array((x, z)) - n_ * TH / 2
        end = i in (0, len(path) - 1)
        yfr = hoop_y(z) + 0.055 + (YBK - hoop_y(z) - 0.055) * sstep((z - 0.489) / 0.089)
        zlow = ZLG - 0.055 * 0.59
        rings.append([bm.verts.new((o[0], hoop_y(z), o[1])), bm.verts.new((o[0], yfr, zlow if end else o[1])), bm.verts.new((q[0], yfr, zlow if end else q[1])), bm.verts.new((q[0], hoop_y(z), q[1]))])
    for a, b in zip(rings, rings[1:]):
        for j in range(4):
            bm.faces.new((a[j], a[(j + 1) % 4], b[(j + 1) % 4], b[j])).material_index = 0
    bm.faces.new(rings[0]).material_index = 0
    bm.faces.new(rings[-1][::-1]).material_index = 0

    BMP, BLEN, ZFO = 0.012, 0.12, 0.2455
    bump = lambda x: BMP * float(np.interp(abs(x), [0, 0.33, 0.42, 0.63], [1.0, 1.0, 0.0, 0.0]))
    zfloor = lambda x, d: ZFO - d * SLF + bump(x) * max(0.0, 1.0 - d / BLEN)
    zbay = lambda y: zfloor(0.0, y - YTF)
    box(bm, (-0.62, Y0 + 0.02, 0.447), (0.62, Y0 + 0.14, 0.459), 0)
    box(bm, (-0.62, Y0 + 0.13, 0.459), (0.62, Y0 + 0.14, 0.570), 1)
    box(bm, (-0.62, Y0 + 0.315, zbay(Y0 + 0.315) - 0.03), (0.62, Y0 + 0.325, 0.455), 1)
    for x in (-0.307, 0.0, 0.307):
        xprism(bm, [(YTF + 0.02, zbay(YTF + 0.02)), (YTF + BLEN, zbay(YTF + BLEN)), (Y0 + 0.28, zbay(Y0 + 0.28)), (Y0 + 0.28, 0.447), (YTF + 0.02, 0.447)], x - 0.003, x + 0.003, 0)
    fx = [-0.63, -0.42, -0.33, 0.33, 0.42, 0.63]
    fds = [0.0, 0.03, 0.06, 0.09, BLEN, 0.39]
    for dz in (0.0, -0.010):
        frows = [[bm.verts.new((x, YTF + d, zfloor(x, d) + dz)) for x in fx] for d in fds]
        for a, b in zip(frows, frows[1:]):
            strip(bm, a, b, 0)
        if dz == 0.0:
            ftop = frows
    strip(bm, ftop[0], frows[0], 0)
    strip(bm, ftop[-1], frows[-1], 0)
    YM, MA = YTF + 0.02, 0.1505
    fan_up = np.array((0.0, math.sin(FAN_TILT), math.cos(FAN_TILT)))
    for xcn in FAN_X:
        fan_throat(bm, xcn)
        zlo = zfloor(xcn, 0.02) + 0.002
        zm, mb = (0.447 + zlo) / 2, (0.447 - zlo) / 2
        rings_ = []
        for q in range(7):
            s_ = q / 6
            f = s_ ** 2.2
            ring = []
            for k in range(48):
                th = 2 * math.pi * k / 48
                ct, st_ = math.cos(th), math.sin(th)
                ex = abs(ct) ** 0.22 * (1 if ct >= 0 else -1)
                ez = abs(st_) ** 0.22 * (1 if st_ >= 0 else -1)
                pm = np.array((xcn + MA * ex, YM, zm + mb * ez))
                pf = np.array((xcn, Y0 + 0.205, FAN_ZC)) + (np.array((1.0, 0.0, 0.0)) * ct + fan_up * st_) * (FAN_R * 1.05)
                pq = pf + (pm - pf) * f
                pq[1] = pf[1] + (pm[1] - pf[1]) * s_
                ring.append(bm.verts.new((float(pq[0]), float(pq[1]), float(pq[2]))))
            rings_.append(ring)
        for a, b in zip(rings_, rings_[1:]):
            for k in range(48):
                k2 = (k + 1) % 48
                bm.faces.new((a[k], a[k2], b[k2], b[k])).material_index = 0
    sxs = [-0.925 + 1.85 * i / 22 for i in range(23)]
    sh = []
    # Stop the outer ends of the shelf behind the rear wheel tubs.
    shelf_front = lambda x: min(yc(x) + 0.42, RA - 0.35)
    for z in (0.606, 0.594):
        a = [bm.verts.new((x, shelf_y(x), z)) for x in sxs]
        b = [bm.verts.new((x, shelf_front(x), z)) for x in sxs]
        strip(bm, a, b, 0)
        sh.append(a)
    strip(bm, sh[0], sh[1], 0)
    for sg in (-1, 1):
        bm.faces.new([bm.verts.new((sg * x, shelf_y(x) - 0.001, z)) for x, z in ((0.885, 0.560), (0.80, 0.560), (0.66, 0.560), (0.60, 0.594), (0.80, 0.594), (0.885, 0.594))]).material_index = 0
    box(bm, (-0.62, Y0 + 0.26, 0.55), (0.62, Y0 + 0.27, 0.596), 1)
    for sg in (-1, 1):
        xprism(bm, [(Y0 + 0.075, zfloor(0.63, Y0 + 0.075 - YTF) + 0.004), (Y0 + 0.29, zfloor(0.63, Y0 + 0.29 - YTF) + 0.004), (Y0 + 0.29, 0.565), (Y0 + 0.075, 0.48)], sg * 0.628 - 0.004, sg * 0.628 + 0.004, 0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("body_rear", bm, ["carbon", "trim_black"], angle=35)

    for k, x in enumerate(FAN_X):
        fb = bmesh.new()
        jet_fan(fb, FAN_R)
        bmesh.ops.recalc_face_normals(fb, faces=fb.faces)
        fo = new_obj("fan_%d" % (k + 1), fb, ["carbon", "trim_black", "fan_graphite"], angle=38)
        fo.location = (x, Y0 + 0.205 + sw(x), FAN_ZC)
        # Stagger the identical rotors about their own axes.
        fo.rotation_euler = (Matrix.Rotation(-FAN_TILT, 3, "X") @ Matrix.Rotation(k * math.tau / 44, 3, "Y")).to_euler()
        fo["spin_axis_blender"] = "Y"
    for k, x in enumerate(NOZ_X):
        thruster_bell("thruster_rear_%d" % (k + 1), (x, Y0 - 0.02, NOZ_Z), (0, -1, 0), 0.0455, 0.104, 0.018, 0.0125, 0.034, 0.023, ring=0.012)

    st = side_table()
    x3 = lambda y: float(np.interp(y, st[:, 1], st[:, 0]))
    z3 = lambda y: float(np.interp(y, st[:, 1], st[:, 2]))
    RAr = RR + 0.030
    yarch = lambda z: RA - math.sqrt(max(RAr * RAr - (z - RR) ** 2, 1e-6)) - 0.014
    bm = bmesh.new()
    YR_, YF_, RF_, XC_ = -2.185, -1.935, 0.055, 0.687
    ztop = lambda y: float(np.interp(y, [-2.245, -2.028, -1.917, -1.899], [0.732, 0.628, 0.581, 0.56]))
    zmid = lambda y: float(np.interp(y, [YR_, YF_], [0.45, 0.30]))
    ylead = lambda z: RA - math.sqrt(max((RR + 0.052) ** 2 - (z - RR) ** 2, 1e-6))

    def blade_row(t):
        yn = YR_ + t * (YF_ - YR_)
        z0 = zmid(yn)
        pts = []
        for i in range(6):
            f = i / 5
            y = YR_ + t * (ylead(0.56 + (0.34 - 0.56) * f) - YR_)
            zt_ = ztop(y)
            z = zt_ + (z0 + RF_ - zt_) * f
            pts.append((x3(y) - 0.004 - 0.10 * (zt_ - z), y, z))
        xa = pts[-1][0]
        cx, cz = xa - RF_, z0 + RF_
        for i in range(1, 6):
            a_ = -math.pi / 2 * i / 6
            pts.append((cx + RF_ * math.cos(a_), yn, cz + RF_ * math.sin(a_)))
        x2 = XC_ + RF_
        for i in range(5):
            pts.append((cx + (x2 - cx) * i / 4, yn, z0))
        for i in range(1, 6):
            a_ = math.pi / 2 + math.pi / 2 * i / 6
            pts.append((x2 + RF_ * math.cos(a_), yn, z0 - RF_ + RF_ * math.sin(a_)))
        for i in range(6):
            f = i / 5
            y = YR_ + 0.013 + 0.034 * f
            y = y + t * (YF_ - y)
            zl = float(np.interp(y, [YR_ + 0.047, YF_], [0.176, 0.105]))
            pts.append((XC_, y, z0 - RF_ + (zl - z0 + RF_) * f))
        return pts

    ts = [k / 14 for k in range(15)]
    for sx in (-1, 1):
        grid_ = [[bm.verts.new((sx * x, y, z)) for x, y, z in blade_row(t)] for t in ts]
        for a, b in zip(grid_, grid_[1:]):
            for j in range(len(a) - 1):
                bm.faces.new((a[j], a[j + 1], b[j + 1], b[j])).material_index = 0
        lin, lout = [], []
        for k in range(13):
            z = 0.30 + 0.29 * k / 12
            yi = RA - math.sqrt((RR + 0.012) ** 2 - (z - RR) ** 2)
            yo = RA - math.sqrt((RR + 0.052) ** 2 - (z - RR) ** 2)
            xx = x3(yo) - 0.006 - 0.10 * max(0.58 - z, 0.0)
            lin.append(bm.verts.new((sx * xx, yi, z)))
            lout.append(bm.verts.new((sx * xx, yo, z)))
        strip(bm, lin, lout, 1)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bo = new_obj("body_blade", bm, ["carbon", "trim_black"], angle=35)
    sm = bo.modifiers.new("solid", "SOLIDIFY")
    sm.thickness = 0.008
    sm.offset = 0
    apply_mods(bo)
    for p_ in bo.data.polygons:
        p_.use_smooth = True
    bo.data.set_sharp_from_angle(angle=math.radians(40))

    bm = bmesh.new()
    for sx in (-1, 1):
        rxs = (0.70, 0.74, 0.78, 0.82, 0.86)
        rlo = [bm.verts.new((sx * a_, shelf_y(a_) - 0.004, 0.571)) for a_ in rxs]
        rhi = [bm.verts.new((sx * a_, shelf_y(a_) - 0.004, 0.580)) for a_ in rxs]
        strip(bm, rlo, rhi, 0)
        bm.faces.new((rlo[0], rhi[0], bm.verts.new((sx * 0.665, shelf_y(0.665) - 0.004, 0.5755)))).material_index = 0
        row0, row1 = [], []
        for y in (-1.925, -1.950, -1.975):
            row0.append(bm.verts.new((sx * (x3(y) - 0.002), y, z3(y) - 0.022)))
            row1.append(bm.verts.new((sx * (x3(y) + 0.004), y, z3(y) + 0.002)))
        strip(bm, row0, row1, 0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    new_obj("light_brake", bm, ["light_tail"], smooth=False)

    bm = bmesh.new()
    c = Vector((0, Y0 + 0.006, 0.6785))
    w, h = 0.158, 0.0735
    from rd_cabin import round_rect, loft
    steps = ((.006,.012), (0,-.01), (-.004,-.013), (-.007,-.013), (-.010,-.01))
    rows = [[c+Vector((x,y,z)) for x,z in round_rect(w+d,h+d,.012+d,4)] for d,y in steps]
    loft(bm, rows, mi=lambda k,i: 1 if k in (2,3) else 0, caps=(0,0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    po = new_obj("branding_plate", bm, ["plate", "metal_dark"], smooth=False)
    piv = Vector((0, Y0 + 0.006, 0.605))
    tilt = Matrix.Translation(Vector((0, 0.010, 0.003))) @ Matrix.Translation(piv) @ Matrix.Rotation(-math.radians(13.0), 4, "X") @ Matrix.Translation(-piv)
    po.data.transform(tilt)
    cu = bpy.data.curves.new("rdstr_curve", "FONT")
    cu.body = "RDSTR"
    cu.size = 0.11
    cu.extrude = 0.002
    cu.align_x = "CENTER"
    cu.align_y = "CENTER"
    to = bpy.data.objects.new("rdstr_tmp", cu)
    coll("car").objects.link(to)
    bpy.context.view_layer.update()
    me = bpy.data.meshes.new_from_object(to.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    bpy.data.objects.remove(to, do_unlink=True)
    bpy.data.curves.remove(cu)
    for v in me.vertices:
        x_, y_, z_ = v.co
        v.co = (x_ * 0.62, -z_, y_)
    me.materials.append(mat("metal_dark"))
    tx = bpy.data.objects.new("branding_text", me)
    coll("car").objects.link(tx)
    tx.matrix_world = tilt @ Matrix.Translation(Vector((0, c.y - 0.0125, c.z)))
