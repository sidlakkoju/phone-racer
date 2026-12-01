import math, importlib
import numpy as np
import bpy
import geo, trim, cam as C, shell, bodygen as BG, bl_build as B
from geo import MB

FA = (1.2285, 0.350)
RA = (-1.2285, 0.367)


class Surf:
    def __init__(self, H):
        self.sh = H["sh"]; self.G = H["G"]; self.N = shell.grid_normals(H["G"])
        self.tr = trim.Tris(self.G, 1)

    def _interp(self, prm):
        i = np.clip(prm[0], 0, self.G.shape[0] - 1.001); j = np.clip(prm[1], 0, self.G.shape[1] - 1.001)
        i0, j0 = int(i), int(j); fi, fj = i - i0, j - j0
        f = lambda A: (A[i0, j0] * (1 - fi) * (1 - fj) + A[i0 + 1, j0] * fi * (1 - fj) + A[i0 + 1, j0 + 1] * fi * fj + A[i0, j0 + 1] * (1 - fi) * fj)
        n = f(self.N)
        return f(self.G), n / np.linalg.norm(n)

    def xy(self, x, y):
        prm, hit = self.tr.cast(np.array([abs(x), y, 3.0]), np.array([[0, 0, -1.0]]))
        if np.isnan(prm[0]).any():
            return None, None
        p, n = self._interp(prm[0])
        s = np.array([1 if x >= 0 else -1, 1, 1])
        return p * s, n * s

    def yz(self, y, z, sign=1):
        prm, hit = self.tr.cast(np.array([3.0, y, z]), np.array([[-1.0, 0, 0]]))
        if np.isnan(prm[0]).any():
            return None, None
        p, n = self._interp(prm[0])
        s = np.array([sign, 1, 1])
        return p * s, n * s

    def xz(self, x, z, from_y):
        d = -1.0 if from_y > 0 else 1.0
        prm, hit = self.tr.cast(np.array([abs(x), from_y, z]), np.array([[0, d, 0]]))
        if np.isnan(prm[0]).any():
            return None, None
        p, n = self._interp(prm[0])
        s = np.array([1 if x >= 0 else -1, 1, 1])
        return p * s, n * s

    def photo(self, view, px, side):
        prm, hit = trim.photo_to_param(view, np.array([px], float), self.G, side)
        if np.isnan(prm[0]).any():
            return None, None
        p, n = self._interp(prm[0])
        s = np.array([side, 1, 1])
        return p * s, n * s

    def rib(self, name, mv=6):
        k = self.sh.idx(name) * BG.MU
        return self.G[k]


def under_shell(S, mb, H):
    G = S.G[::2, ::2] - S.N[::2, ::2] * 0.016
    V, F = geo.grid(G)
    nv = G.shape[1]
    cr = H["cell_region"]
    keep = []
    for f in F:
        I, J = divmod(min(f), nv)
        regs = {cr.get((2 * I + a, 2 * J + b), "paint") for a in (0, 1) for b in (0, 1)}
        if regs <= {"paint", "cheek"}:
            keep.append(f)
    mb.add_mirror(V, keep, "trim_black")


def floor(mb):
    prof = [(2.20, 0.55, 0.13), (1.66, 0.60, 0.122), (0.80, 0.60, 0.118), (0.70, 0.86, 0.118), (-0.78, 0.86, 0.118), (-0.86, 0.56, 0.118), (-1.62, 0.56, 0.125), (-1.80, 0.74, 0.16), (-2.02, 0.72, 0.20), (-2.16, 0.68, 0.215)]
    P = []
    for y, w, z in prof:
        P.append([(-w, y, z), (0, y, z), (w, y, z)])
    V, F = geo.grid(np.array(P), flip=False)
    mb.add(V, F, "trim_black")


def liners(mb):
    for (yc, zc), r, x0 in ((FA, 0.392, 0.56), (RA, 0.398, 0.52)):
        ang = np.radians(np.linspace(-25, 205, 24))
        P = []
        for a in ang:
            y = yc + r * math.cos(a); z = zc + r * math.sin(a)
            P.append([(x0, y, z), (0.925, y, z)])
        V, F = geo.grid(np.array(P), flip=True)
        mb.add_mirror(V, F, "trim_black")
        fan = [(x0, yc, zc)] + [(x0, yc + r * math.cos(a), zc + r * math.sin(a)) for a in ang]
        Ff = [[0, k + 1, k + 2] for k in range(len(ang) - 1)]
        mb.add_mirror(np.array(fan), Ff, "trim_black")


def splitter(S, mb, tip_y):
    rib = S.rib("f_bot")
    inner = rib[::2].copy()
    lead = tip_y - inner[0, 1]
    tang = np.gradient(inner, axis=0)
    P = []
    for k, p in enumerate(inner):
        tn = tang[k] / max(np.linalg.norm(tang[k]), 1e-9)
        outw = np.array([tn[1], -tn[0], 0.0])
        if outw @ np.array([p[0], p[1] - 1.2, 0]) < 0:
            outw = -outw
        w = lead * max(0.0, 1.0 - (p[0] / 0.86) ** 3)
        out = np.array([p[0], p[1], 0.14]) + outw * w
        inn = np.array([p[0], p[1], 0.14]) - outw * 0.10
        P.append([inn, out, out + np.array([0, 0, -0.012]), inn + np.array([0, 0, -0.012])])
    V, F = geo.grid(np.array(P), wrap_v=True)
    mb.add_mirror(V, F, "carbon")
    can = np.array([[(0.88, 1.93, 0.30), (0.935, 1.80, 0.33)], [(0.90, 1.95, 0.295), (0.955, 1.80, 0.325)]])
    Vc, Fc = geo.grid(can)
    mb.add_mirror(Vc, Fc, "carbon"); mb.add_mirror(Vc, [list(reversed(f)) for f in Fc], "carbon")


def skirts(mb):
    sec = np.array([(0.862, 0.182), (0.902, 0.168), (0.916, 0.132), (0.862, 0.126)])
    ys = np.linspace(0.63, -0.80, 12)
    P = []
    for y in ys:
        bulge = 0.012 * math.sin(math.pi * (0.63 - y) / 1.43)
        P.append([(x + bulge, y, z) for x, z in sec])
    V, F = geo.loft(np.array(P), flip=True)
    mb.add_mirror(V, F, "trim_black")


def front_outlets(mb):
    wall = [(0.975, 0.628), (0.83, 0.628), (0.73, 0.512), (0.686, 0.376), (0.64, 0.20), (0.64, 0.126), (0.86, 0.126), (0.93, 0.20), (0.985, 0.40)]
    V, F = geo.extrude_poly(wall, 0, 0.872, 0.874)
    mb.add_mirror(V, F, "trim_black")
    blade = [(0.852, 0.132), (0.80, 0.132), (0.792, 0.40), (0.815, 0.56), (0.86, 0.626), (0.915, 0.626), (0.878, 0.55), (0.858, 0.40)]
    V, F = geo.extrude_poly(blade, 0, 0.936, 0.95)
    mb.add_mirror(V, F, "trim_black")
    top = geo.box((0.09, 0.18, 0.012), (0.905, 0.90, 0.626))
    mb.add_mirror(top[0], top[1], "trim_black")


def fang_low(y):
    pts = np.array([(-1.60, 0.56), (-1.64, 0.552), (-1.70, 0.47), (-1.77, 0.345), (-1.82, 0.29), (-1.868, 0.292), (-1.90, 0.36), (-1.94, 0.47), (-1.975, 0.535), (-2.02, 0.56)])
    if y > pts[0][0] or y < pts[-1][0]:
        return 0.56
    return float(np.interp(y, pts[::-1, 0], pts[::-1, 1]))


def rear_w(t):
    return 1.0 - 0.6 * t ** 3


def rear_lower(S, mb):
    rib0 = S.rib("r_low")
    seg = np.linalg.norm(np.diff(rib0, axis=0), axis=1)
    sarc = np.concatenate([[0], np.cumsum(seg)])
    ss = np.linspace(0, sarc[-1], 90)
    rib = np.stack([np.interp(ss, sarc, rib0[:, k]) for k in range(3)], axis=1)
    tang = np.gradient(rib, axis=0)
    Pw = []; Pb = []
    for k, p in enumerate(rib):
        t = min(1.0, p[0] / 0.95)
        tn = tang[k] / max(np.linalg.norm(tang[k]), 1e-9)
        inw = np.array([-tn[1], tn[0], 0.0])
        if (inw @ np.array([-p[0], -p[1] - 1.2, 0])) < 0:
            inw = -inw
        zl = min(fang_low(p[1]), 0.497)
        corner = math.exp(-((p[1] + 1.93) / 0.16) ** 2)
        outlet = 1.0 if p[1] > -1.70 and p[0] > 0.8 else 0.0
        colw = []
        for f in np.linspace(0, 1, 6):
            z = 0.50 + (zl - 0.50) * f
            d = (0.50 - z) / 0.21
            colw.append(np.array([p[0], p[1], z]) + inw * (0.085 * corner * d ** 1.6 + 0.04 * d ** 1.5 * rear_w(t)))
        Pw.append(colw)
        rear = 1.0 - t ** 4
        base = colw[-1]
        col = []
        for f in (0.0, 0.35, 0.7, 1.0):
            z = zl + (0.215 - zl) * f
            dd = (0.50 - z) / 0.285
            q = np.array([p[0], p[1], z]) + inw * (0.085 * corner * min(1.0, (0.50 - zl) / 0.21) ** 1.6 + 0.04 * ((0.50 - zl) / 0.21) ** 1.5 * rear_w(t) + 0.045 * outlet)
            col.append(q + inw * (0.016 + (0.03 + 0.10 * f * f) * rear * dd))
        Pb.append(col)
    V, F = geo.grid(np.array(Pw)); mb.add_mirror(V, F, "paint")
    Vb, Fb = geo.grid(np.array(Pb)); mb.add_mirror(Vb, Fb, "trim_black")
    step = np.array([[w[-1], c[0]] for w, c in zip(Pw, Pb)])
    Vs, Fs = geo.grid(step); mb.add_mirror(Vs, Fs, "trim_black")
    for x in (0.16, 0.30, 0.44):
        fin = [(-2.02, 0.20), (-2.215, 0.215), (-2.225, 0.275), (-2.10, 0.30)]
        Vf, Ff = geo.extrude_poly(fin, 0, x - 0.005, x + 0.005)
        mb.add_mirror(Vf, Ff, "trim_black")
    for x in (-0.062, 0.062):
        prof = [(-2.10, 0.041), (-2.262, 0.041), (-2.268, 0.044), (-2.262, 0.047), (-2.10, 0.047)]
        Vt, Ft = geo.lathe([(p[0], p[1]) for p in prof], axis=1, n=20, center=(x, 0, 0.315))
        mb.add(Vt, [list(reversed(f)) for f in Ft], "trim_black")
        Vi, Fi = geo.lathe([(-2.15, 0.001), (-2.15, 0.041)], axis=1, n=20, center=(x, 0, 0.315))
        mb.add(Vi, Fi, "trim_black")
    Vs, Fs = geo.box((0.30, 0.10, 0.13), (0, -2.19, 0.315))
    mb.add(Vs, Fs, "trim_black")
    for sx in (1, -1):
        Vr, Fr = geo.box((0.20, 0.008, 0.026))
        mb.add(geo.xform(Vr, rot=geo.rot_z(sx * 0.12), loc=(sx * 0.55, -2.165, 0.40)), Fr, "accent")


def fangs(S, mb):
    rib = S.rib("r_bot")
    def xy_at(y):
        k = np.argsort(rib[:, 1])
        return float(np.interp(y, rib[k, 1], rib[k, 0]))
    poly = [(-1.60, 0.565), (-1.665, 0.44), (-1.813, 0.288), (-1.873, 0.292), (-1.957, 0.533), (-2.02, 0.565)]
    out = []; inn = []
    for y, z in poly:
        x = xy_at(y) - 0.004 - 0.03 * (0.565 - z)
        out.append((x, y, z)); inn.append((x - 0.012, y + 0.004, z))
    n = len(poly)
    V = np.array(out + inn)
    F = [list(range(n))] + [[n + i for i in reversed(range(n))]] + [[i, n + i, n + (i + 1) % n, (i + 1) % n] for i in range(n)]
    mb.add(V, [list(reversed(f)) for f in F], "paint")
    Vm = V * np.array([-1, 1, 1])
    mb.add(Vm, F, "paint")
    wall = [(-1.585, 0.56), (-1.60, 0.30), (-1.70, 0.20), (-1.80, 0.20), (-1.82, 0.30), (-1.68, 0.44), (-1.61, 0.56)]
    Vw, Fw = geo.extrude_poly(wall, 0, 0.90, 0.905)
    mb.add_mirror(Vw, Fw, "trim_black")


def mirrors(mb):
    secs = []
    spine = [(0.845, 0.0, 0.6, 0.55), (0.87, 0.2, 0.92, 0.95), (0.915, 0.5, 1.0, 1.0), (0.96, 0.8, 0.92, 0.9), (1.0135, 1.0, 0.55, 0.5)]
    for x, t, sy, sz in spine:
        yc = 0.325 - 0.05 * t; zc = 0.918 + 0.004 * t
        ring = [(0.085, 0.012), (0.045, 0.05), (-0.055, 0.046), (-0.075, 0.0), (-0.055, -0.04), (0.05, -0.044)]
        secs.append([(x, yc + a * sy, zc + b * sz) for a, b in ring])
    S_ = np.array(secs)
    V, F = geo.grid(S_, wrap_v=True)
    Fp = []; Fg = []
    for k, f in enumerate(F):
        (Fg if k % 6 in (2, 3) else Fp).append(f)
    mb.add_mirror(V, [list(reversed(f)) for f in Fp], "paint")
    mb.add_mirror(V, [list(reversed(f)) for f in Fg], "chrome")
    mb.add_mirror(S_[0], [list(range(6))], "paint"); mb.add_mirror(S_[-1], [list(reversed(range(6)))], "paint")
    path = [(0.80, 0.40, 0.846), (0.84, 0.375, 0.862), (0.885, 0.335, 0.888)]
    sec = [[(p[0], p[1] + 0.032, p[2] - 0.004), (p[0], p[1] + 0.02, p[2] + 0.006), (p[0], p[1] - 0.03, p[2] + 0.005), (p[0], p[1] - 0.034, p[2] - 0.005)] for p in path]
    Vs, Fs = geo.loft(np.array(sec), flip=True)
    mb.add_mirror(Vs, Fs, "trim_black")


def handles(S, mb):
    ys = np.linspace(-0.255, -0.495, 9)
    sec = []
    for k, y in enumerate(ys):
        p, n = S.yz(y, 0.711)
        if p is None:
            return
        t = abs(k - 4) / 4.0
        h = 0.021 * math.sqrt(max(0.0, 1 - t ** 4)) + 0.002
        up = np.array([0, 0, 1.0])
        ring = [p + up * h - n * 0.004, p + up * h * 0.6 + n * 0.011, p - up * h * 0.6 + n * 0.011, p - up * h - n * 0.004]
        sec.append(ring)
    V, F = geo.loft(np.array(sec))
    mb.add_mirror(V, F, "paint")


def roof_fins(S, mb):
    ys = np.linspace(-0.40, -0.87, 10)
    sec = []
    for k, y in enumerate(ys):
        p, n = S.xy(0.44, y)
        if p is None:
            continue
        h = 0.006 + 0.026 * min(1.0, k / 3.0) * (1.0 if k < 9 else 0.5)
        w = 0.008
        sec.append([p + np.array([-w, 0, -0.004]), p + np.array([-w * 0.6, 0, h]), p + np.array([w * 0.6, 0, h]), p + np.array([w, 0, -0.004])])
    V, F = geo.loft(np.array(sec), flip=True)
    mb.add_mirror(V, F, "trim_black")


def wipers(S, mb):
    for a, b in (((-0.42, 0.915), (0.22, 0.86)), ((0.12, 0.925), (0.70, 0.76))):
        pts = []
        for t in np.linspace(0, 1, 8):
            x = a[0] + (b[0] - a[0]) * t; y = a[1] + (b[1] - a[1]) * t
            p, n = S.xy(x, y)
            if p is None:
                continue
            pts.append(p + n * (0.022 - 0.008 * t))
        if len(pts) > 2:
            V, F = geo.tube(np.array(pts), 0.007, 6)
            mb.add(V, F, "trim_black")
            blade = [q - np.array([0, 0.0, 0.010]) for q in pts[2:]]
            V, F = geo.tube(np.array(blade), 0.005, 4)
            mb.add(V, F, "trim_black")


def surf_strip(S, pts_xy, width, wdir, mb, mat, offset=0.0015):
    Cn = []; Nn = []
    for x, y in pts_xy:
        p, n = S.xy(x, y)
        if p is not None:
            Cn.append(p); Nn.append(n)
    if len(Cn) < 2:
        return
    Cn = np.array(Cn); Nn = np.array(Nn)
    W = np.tile(np.asarray(wdir, float), (len(Cn), 1))
    W -= Nn * np.einsum("ij,ij->i", W, Nn)[:, None]
    W /= np.linalg.norm(W, axis=1, keepdims=True)
    V, F = geo.ribbon(Cn, Nn, W, width, offset)
    mb.add(V, F, mat)
    mb.add(V * np.array([-1, 1, 1]), [list(reversed(f)) for f in F], mat)


def louvre_slats(S, mb):
    xs = np.linspace(0.765, 0.935, 8)
    ys = np.linspace(1.01, 1.50, 12)
    Pg = []
    for y in ys:
        row = []
        for x in xs:
            t = (y - 1.01) / 0.49
            xx = x + (0.03 * t if x < 0.85 else -0.02 * t)
            p, n = S.xy(xx, y)
            row.append(p + n * 0.003)
        Pg.append(row)
    V, F = geo.grid(np.array(Pg), flip=True)
    mb.add_mirror(V, F, "trim_black")
    for y in (1.07, 1.165, 1.26, 1.355, 1.445):
        sec = []
        t = (y - 1.01) / 0.49
        for x in np.linspace(0.765 + 0.03 * t, 0.935 - 0.02 * t, 7):
            pf, n = S.xy(x, y + 0.03)
            pr, n2 = S.xy(x, y - 0.03)
            pf, n = S.xy(x, y + 0.042)
            pr, n2 = S.xy(x, y - 0.032)
            sec.append([pf + n * 0.0045, pr + n2 * 0.013, pr + n2 * 0.006, pf + n * 0.004])
        V, F = geo.loft(np.array(sec))
        mb.add_mirror(V, F, "paint")


def vent_vanes(S, mb):
    top = []; bot = []
    for y in np.linspace(1.40, 1.76, 8):
        p, n = S.xy(0.24, y)
        if p is None:
            continue
        t = (1.76 - y) / 0.36
        top.append(p + np.array([0, 0, 0.002 + 0.035 * math.sin(math.pi * min(1.0, t * 1.15)) ** 0.7])); bot.append(p + np.array([0.0, 0, -0.11]))
    sec = [[t + np.array([-0.009, 0, 0]), t + np.array([0.009, 0, 0]), b + np.array([0.02, 0, 0]), b + np.array([-0.02, 0, 0])] for t, b in zip(top, bot)]
    V, F = geo.loft(np.array(sec))
    mb.add_mirror(V, F, "carbon")


def drl(S, mb):
    rib = S.rib("f_lip")
    seg = rib[16:23]
    P = np.array([[q + np.array([0, 0.004, 0.006]), q + np.array([0, 0.004, 0.018])] for q in seg])
    V, F = geo.grid(P)
    mb.add_mirror(V, F, "lights")


def grille_bars(S, mb):
    top = S.rib("f_int"); bot = S.rib("f_bot")
    for j in (4,):
        a = top[j] + np.array([0, -0.03, -0.02]); b = bot[j] + np.array([0, -0.03, 0.02])
        V, F = geo.tube(np.array([a, b]), 0.005, 4)
        mb.add_mirror(V, F, "trim_black")


def wing_section(le, te, thick, camber, n=10):
    le = np.asarray(le, float); te = np.asarray(te, float)
    chord = np.linalg.norm(te - le)
    ang = math.atan2(te[1] - le[1], -(te[0] - le[0]))
    prof = geo.airfoil(chord, thick, n, camber=camber)
    out = []
    for cx, cz in prof:
        out.append((le[0] - (cx * math.cos(ang) - cz * math.sin(ang)), le[1] + (cx * math.sin(ang) + cz * math.cos(ang))))
    return out


def wing(S):
    mb = MB()
    sec2 = wing_section((-1.795, 1.168), (-2.04, 1.20), 0.075, -0.07, 14)
    sec = [[(x, y, z) for (y, z) in sec2] for x in np.linspace(-0.846, 0.846, 9)]
    V, F = geo.loft(np.array(sec), flip=True)
    mb.add(V, F, "carbon")
    ep = [(-1.743, 1.116), (-1.775, 1.19), (-1.822, 1.266), (-1.87, 1.288), (-1.942, 1.298), (-2.166, 1.312), (-2.204, 1.309), (-2.21, 1.285), (-2.206, 1.257), (-2.15, 1.215), (-2.081, 1.170), (-1.99, 1.135), (-1.910, 1.121), (-1.80, 1.112)]
    for sx in (1, -1):
        Ve, Fe = geo.extrude_poly(ep, 0, sx * 0.846, sx * 0.860, flip=(sx < 0))
        mb.add(Ve, Fe, "carbon")
    neck = [(-1.67, 0.985), (-1.705, 1.08), (-1.75, 1.157), (-1.80, 1.238), (-1.835, 1.283), (-1.875, 1.302), (-1.97, 1.308), (-2.0, 1.29), (-1.99, 1.225), (-1.93, 1.215), (-1.89, 1.235), (-1.862, 1.2), (-1.848, 1.085), (-1.855, 0.90)]
    for sx in (1, -1):
        Vn, Fn = geo.extrude_poly(neck, 0, sx * 0.30, sx * 0.322, flip=(sx < 0))
        mb.add(Vn, Fn, "carbon")
    V, parts = mb.arrays()
    ob = BG.plain_object("wing_main", V, parts, smooth_angle=0.7)
    mf = MB()
    hinge = np.array([0, -2.035, 1.238])
    sec2 = wing_section((0.0, 0.0), (-0.168, 0.062), 0.06, -0.05, 10)
    sec = [[(x, y, z) for (y, z) in sec2] for x in np.linspace(-0.844, 0.844, 7)]
    Vf, Ff = geo.loft(np.array(sec), flip=True)
    mf.add(Vf, Ff, "carbon")
    V, parts = mf.arrays()
    of = BG.plain_object("wing_flap", V, parts, smooth_angle=0.7)
    of.location = tuple(hinge)
    return ob, of


def color_object(ob, col):
    me = ob.data
    ca = me.color_attributes.get("Col") or me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for d in ca.data:
        d.color = (*col, 1.0)
    me.color_attributes.active_color = ca
    try:
        me.color_attributes.render_color_index = list(me.color_attributes).index(ca)
    except Exception:
        pass


def strip_from_photo(S, view, side, pxs, width, offset, updir=(0, 0, 1)):
    C0 = []; N0 = []
    for px in pxs:
        p, n = S.photo(view, px, side)
        if p is not None:
            C0.append(p); N0.append(n)
    if len(C0) < 2:
        return None
    C0 = np.array(C0); N0 = np.array(N0)
    W = np.tile(np.asarray(updir, float), (len(C0), 1))
    W -= N0 * np.einsum("ij,ij->i", W, N0)[:, None]
    W /= np.linalg.norm(W, axis=1, keepdims=True)
    return geo.ribbon(C0, N0, W, width, offset)


def lights(S):
    out = {}
    mb = MB()
    Cn = []; Nn = []
    for x in np.linspace(1586, 962, 40):
        p, n = S.photo("rear", (x, 976), -1)
        if p is not None:
            Cn.append(p); Nn.append(n)
    Cn = np.array(Cn); Nn = np.array(Nn)
    Nh = Nn * np.array([1, 1, 0]); Nh /= np.linalg.norm(Nh, axis=1, keepdims=True)
    up = np.array([0, 0, 1.0])
    m = len(Cn)
    taper = np.minimum(1.0, (m - 1 - np.arange(m)) / 4.0 + 0.25)[:, None]
    outp = Cn + Nh * 0.026 * taper
    base = Cn - Nh * 0.012
    hh = 0.014
    sec = np.stack([base + up * (hh + 0.004), outp + up * hh, outp + up * 0.004, outp - up * 0.004, outp - up * hh, base - up * (hh + 0.004)], axis=1)
    bar = MB()
    Vh, Fh = geo.grid(sec)
    Fb_ = [f for k, f in enumerate(Fh) if k % 5 != 2]
    Fl_ = [f for k, f in enumerate(Fh) if k % 5 == 2]
    bar.add(Vh, [list(reversed(f)) for f in Fb_], "trim_black"); bar.add(Vh * np.array([-1, 1, 1]), Fb_, "trim_black")
    endcap = [0, 1, 2, 3, 4, 5]
    bar.add(sec[-1], [endcap], "trim_black"); bar.add(sec[-1] * np.array([-1, 1, 1]), [endcap[::-1]], "trim_black")
    Vt, pt = bar.arrays()
    BG.plain_object("body_lightbar", Vt, pt, smooth_angle=0.5)
    mb.add(Vh, [list(reversed(f)) for f in Fl_], "lights"); mb.add(Vh * np.array([-1, 1, 1]), Fl_, "lights")
    V, parts = mb.arrays()
    ob = BG.plain_object("light_tail", V, parts); color_object(ob, (1.0, 0.03, 0.02)); out["light_tail"] = ob
    mb = MB()
    pxs = [(x, 1016) for x in np.linspace(1185, 985, 10)]
    r = strip_from_photo(S, "rear", -1, pxs, 0.010, -0.006)
    if r:
        mb.add(r[0], r[1], "lights"); mb.add(r[0] * np.array([-1, 1, 1]), [list(reversed(f)) for f in r[1]], "lights")
    Vh, Fh = geo.box((0.30, 0.006, 0.012), (0, -1.02, 1.168))
    V, parts = mb.arrays()
    ob = BG.plain_object("light_brake", V, parts); color_object(ob, (1.0, 0.02, 0.02)); out["light_brake"] = ob
    mb = MB()
    Vr, Fr = geo.box((0.11, 0.006, 0.03), (0, -2.262, 0.47))
    mb.add(Vr, Fr, "lights")
    V, parts = mb.arrays()
    ob = BG.plain_object("light_reverse", V, parts); color_object(ob, (1.0, 1.0, 1.0)); out["light_reverse"] = ob
    mb = MB()
    cx, cz, rad = 0.695, 0.695, 0.128
    pc, _n = S.xz(cx, cz, 5.0)
    if pc is not None:
        ring = []
        for a in np.linspace(0, 2 * math.pi, 32, endpoint=False):
            po, _ = S.xz(cx + rad * 0.985 * math.cos(a), cz + rad * 0.985 * math.sin(a), 5.0)
            if po is None:
                continue
            ring.append([po + np.array([0, -0.006, 0]),
                         np.array([cx + rad * 0.93 * math.cos(a), po[1] - 0.016, cz + rad * 0.93 * math.sin(a)]),
                         np.array([cx + rad * 0.84 * math.cos(a), po[1] - 0.05, cz + rad * 0.84 * math.sin(a)])])
        Vb, Fb = geo.grid(np.array(ring), wrap_u=True)
        mb.add_mirror(Vb, Fb, "chrome")
        ym = pc[1] - 0.09
        def disc(r0, r1, y0, y1, mat, n=24, c=(cx, cz)):
            P = [[(c[0] + r0 * math.cos(a), y0, c[1] + r0 * math.sin(a)), (c[0] + r1 * math.cos(a), y1, c[1] + r1 * math.sin(a))] for a in np.linspace(0, 2 * math.pi, n, endpoint=False)]
            V_, F_ = geo.grid(np.array(P), wrap_u=True, flip=True)
            mb.add_mirror(V_, F_, mat)
        disc(0.0005, 0.066, ym, ym, "chrome")
        disc(0.068, 0.076, ym + 0.012, ym + 0.012, "lights")
        disc(0.066, 0.058, ym, ym + 0.014, "chrome")
        disc(0.066, 0.066, ym - 0.03, ym, "chrome")
        disc(0.0005, 0.02, ym + 0.016, ym + 0.008, "chrome", 12)
        disc(0.02, 0.024, ym + 0.008, ym, "trim_black", 12)
        for sx in (-1, 1):
            for sz in (-1, 1):
                x0 = cx + sx * 0.034; z0 = cz + sz * 0.036
                q = np.array([(x0 - 0.02, ym + 0.006, z0 - 0.012), (x0 - 0.02, ym + 0.006, z0 + 0.012), (x0 + 0.02, ym + 0.006, z0 + 0.012), (x0 + 0.02, ym + 0.006, z0 - 0.012)])
                mb.add_mirror(q, [[0, 1, 2, 3]], "lights")
    drl(S, mb)
    V, parts = mb.arrays()
    ob = BG.plain_object("light_head", V, parts); color_object(ob, (1.0, 1.0, 1.0)); out["light_head"] = ob
    return out


def build_all(tip_y=2.304):
    for m in (geo,):
        importlib.reload(m)
    H = BG.build.last
    S = Surf(H)
    mb = MB()
    under_shell(S, mb, H); floor(mb); liners(mb)
    V, parts = mb.arrays()
    BG.plain_object("body_under", V, parts, smooth_angle=1.0)
    mb = MB()
    splitter(S, mb, tip_y); skirts(mb); front_outlets(mb); rear_lower(S, mb); mirrors(mb); handles(S, mb); roof_fins(S, mb); wipers(S, mb); vent_vanes(S, mb); grille_bars(S, mb)
    V, parts = mb.arrays()
    BG.plain_object("body_aero", V, parts, smooth_angle=0.7)
    wing(S)
    lights(S)
    return True
