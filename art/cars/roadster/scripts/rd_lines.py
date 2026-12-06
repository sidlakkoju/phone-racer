import os
import json
import numpy as np

LINES = {
    "L0": [(2.28, 0.0, .15), (2.0, 0.0, .12), (-1.5, 0.0, .12), (-1.95, 0.0, .14)],
    "L1": [(2.20, .55, .15), (2.0, .66, .12), (1.47, .86, .12), (0.0, .86, .12), (-1.4, .86, .13), (-1.62, .86, .16), (-1.72, .93, .29), (-1.80, .925, .30), (-2.137, .925, .30)],
    "L2": [(2.17, .65, .20), (2.08, .725, .16), (1.85, .875, .15), (1.47, .972, .145), (0.0, .966, .145), (-1.07, .98, .16), (-1.45, .99, .19), (-1.70, .98, .34), (-1.80, .985, .37), (-2.137, .985, .37)],
    "L3": [(2.16, .655, .365), (2.08, .715, .355), (1.96, .795, .34), (1.85, .863, .325), (1.73, .945, .31), (1.47, .974, .298), (.939, .972, .293), (.671, .970, .299), (.402, .970, .308), (.134, .970, .319), (-.134, .970, .328), (-.268, .971, .34), (-.60, .975, .37), (-.939, .982, .40), (-1.2, .992, .425), (-1.41, 1.0, .44), (-1.608, 1.0, .50), (-1.76, .957, .612), (-1.93, .915, .675), (-2.11, .88, .757), (-2.137, .875, .766)],
    "L4": [(2.17, .66, .50), (2.08, .72, .545), (1.96, .80, .60), (1.85, .87, .65), (1.73, .955, .70), (1.47, .984, .755), (1.30, .985, .735), (1.072, .98, .697), (.804, .978, .719), (.536, .978, .745), (.268, .978, .774), (0.0, .978, .803), (-.268, .979, .829), (-.536, .98, .854), (-.804, .985, .876), (-1.072, .99, .894), (-1.34, .992, .904), (-1.608, .992, .911), (-1.876, .93, .908), (-2.01, .895, .907), (-2.137, .88, .905)],
    "L5": [(2.19, .635, .525), (2.08, .69, .58), (1.96, .735, .635), (1.85, .77, .69), (1.73, .80, .745), (1.60, .80, .785), (1.47, .885, .825), (1.36, .89, .745), (1.30, .885, .74), (1.226, .88, .745), (1.08, .87, .765), (.94, .865, .785), (.678, .865, .823), (.542, .865, .824), (.407, .865, .836), (.271, .865, .848), (.136, .86, .863), (0.0, .85, .877), (-.136, .838, .892), (-.271, .82, .907), (-.407, .80, .926), (-.542, .78, .942), (-.678, .755, .962), (-.813, .725, .981), (-.949, .67, 1.004), (-1.03, .64, 1.037), (-1.2, .675, 1.01), (-1.41, .73, .99), (-1.65, .78, .955), (-1.86, .81, .928), (-2.137, .82, .908)],
    "L6": [(2.21, .60, .533), (2.08, .64, .605), (1.96, .65, .665), (1.85, .655, .715), (1.73, .65, .77), (1.565, .62, .81), (1.47, .80, .843), (1.36, .845, .855), (1.30, .86, .86), (1.207, .84, .88), (1.104, .81, .913), (.966, .78, .962), (.828, .748, 1.009), (.69, .718, 1.054), (.552, .688, 1.097), (.414, .657, 1.134), (.276, .633, 1.163), (.138, .625, 1.173), (0.0, .62, 1.174), (-.138, .622, 1.171), (-.276, .626, 1.165), (-.414, .63, 1.154), (-.552, .63, 1.144), (-.69, .628, 1.129), (-.828, .626, 1.116), (-.966, .63, 1.08), (-1.03, .63, 1.04), (-1.2, .665, 1.015), (-1.41, .72, .994), (-1.65, .77, .958), (-1.86, .80, .93), (-2.137, .81, .91)],
    "L7": [(2.25, .50, .535), (2.19, .615, .575), (2.08, .59, .63), (1.96, .57, .69), (1.85, .54, .74), (1.73, .50, .787), (1.565, .455, .815), (1.47, .62, .84), (1.36, .822, .862), (1.30, .81, .875), (1.207, .795, .893), (1.109, .765, .943), (.97, .672, .992), (.832, .645, 1.037), (.693, .615, 1.082), (.554, .60, 1.122), (.416, .585, 1.163), (.277, .58, 1.191), (.139, .577, 1.202), (0.0, .575, 1.205), (-.139, .566, 1.204), (-.277, .558, 1.20), (-.416, .548, 1.192), (-.554, .538, 1.181), (-.693, .528, 1.169), (-.832, .517, 1.153), (-.97, .505, 1.136), (-1.109, .492, 1.114), (-1.247, .476, 1.092), (-1.386, .42, 1.067), (-1.525, .377, 1.041), (-1.663, .338, 1.012), (-1.802, .295, .983), (-1.86, .28, .972), (-2.137, .28, .915)],
    "C": [(2.31, 0.0, .535), (2.179, 0.0, .585), (2.043, 0.0, .652), (1.906, 0.0, .717), (1.77, 0.0, .772), (1.62, 0.0, .815), (1.47, 0.0, .87), (1.34, 0.0, .915), (1.247, 0.0, .94), (1.109, 0.0, .985), (.97, 0.0, 1.03), (.832, 0.0, 1.07), (.693, 0.0, 1.11), (.554, 0.0, 1.15), (.416, 0.0, 1.188), (.277, 0.0, 1.215), (.139, 0.0, 1.227), (0.0, 0.0, 1.23), (-.139, 0.0, 1.229), (-.277, 0.0, 1.225), (-.416, 0.0, 1.215), (-.554, 0.0, 1.20), (-.693, 0.0, 1.185), (-.832, 0.0, 1.168), (-.97, 0.0, 1.15), (-1.109, 0.0, 1.125), (-1.247, 0.0, 1.10), (-1.386, 0.0, 1.075), (-1.525, 0.0, 1.048), (-1.663, 0.0, 1.018), (-1.802, 0.0, .988), (-1.86, 0.0, .975), (-2.137, 0.0, .918)],
}
ORDER = ["L0", "L1", "L2", "L3", "L4", "L5", "L6", "L7", "C"]
LEVEL = {"L0": 0, "L1": 0, "L2": 0, "L3": 0, "L4": .5, "L5": 1, "L6": 1, "L7": 1, "C": 1}
UPPER = {"L6": 1.0, "L7": 1.0}
SKEW_UP = [(1.20, 0.0), (.887, -.20), (.45, 0.0)]
SKEW = [(1.25, 0.0), (.887, -.087), (.26, 0.0), (-.367, .177), (-.95, 0.0)]
SKEW_L = {
    "L4": [(1.25, 0.0), (.887, -.021), (.26, 0.0), (-.367, .024), (-.95, 0.0)],
    "L5": [(1.25, 0.0), (.887, -.112), (.26, 0.0), (-.367, .006), (-.95, 0.0)],
}
SEGS = [1, 1, 1, 8, 6, 4, 4, 10]
T7 = [0.0, 0.125, 0.25, 0.375, 0.5, 0.607, 0.714, 0.786, 0.857, 0.93]
CROWN = [0, 0, 0, .012, .004, .005, 0, 0]

Y_HOOD_SEAM = 1.847
Y_FLAP_TE = 1.634
Z_GLASS_C = 0.750
Z_GLASS_E = 0.745
Y_GLASS_BASE = 1.614
Y_GLASS_FRONT = 1.281
Y_DOOR_F = .887
Y_ROOF_F = .29
Y_ROOF_R = -.597
Y_DOOR_R = -.367
Y_TIP = -1.05
Y_K = -0.90
Y_AF = 0.4245
Y_AR = -0.487
Y_M = -1.50
Y_DECK = -1.92
Y_DECK_S = -1.984
Y_ROOF_RW = -0.565
HEADER = (0.287, 0.346, 0.62)
Y_TAIL = -2.20
Y_RIDGE0 = -1.30
SPECIAL = [-1.30, 0.74, 2.39, 2.33, 2.25, 2.17, 2.071, 2.0, 1.92, Y_HOOD_SEAM, 1.77, 1.70, Y_FLAP_TE, 1.624, Y_GLASS_BASE, 1.56, 1.50, 1.44, 1.374, 1.33, Y_GLASS_FRONT, 1.24, 1.20, Y_DOOR_F, Y_AF, Y_ROOF_F, Y_AR, Y_ROOF_R, Y_DOOR_R, Y_K, Y_TIP, Y_M, Y_DECK, Y_DECK_S, -2.115, Y_TAIL]


def pchip(xs, ys, xq):
    xs = np.asarray(xs, float)
    ys = np.asarray(ys, float)
    h = np.diff(xs)
    d = np.diff(ys) / h
    m = np.zeros_like(xs)
    m[0], m[-1] = d[0], d[-1]
    for i in range(1, len(xs) - 1):
        if d[i - 1] * d[i] > 0:
            w1 = 2 * h[i] + h[i - 1]
            w2 = h[i] + 2 * h[i - 1]
            m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])
    xq = np.clip(np.asarray(xq, float), xs[0], xs[-1])
    i = np.clip(np.searchsorted(xs, xq) - 1, 0, len(xs) - 2)
    t = (xq - xs[i]) / h[i]
    h00 = 2 * t ** 3 - 3 * t ** 2 + 1
    h10 = t ** 3 - 2 * t ** 2 + t
    h01 = -2 * t ** 3 + 3 * t ** 2
    h11 = t ** 3 - t ** 2
    return h00 * ys[i] + h10 * h[i] * m[i] + h01 * ys[i + 1] + h11 * h[i] * m[i + 1]


XS = 1.0256
Y_FRONT_OLD = 2.31
Y_FMAP = 2.293
Y_FRONT = 2.39
Y_CORNER = 2.30
X_CORNER = 0.634
S_HL = 2.071
S_B = 1.374
S_C = 1.20
P_A = (0.862, 1.374, 0.808)
P_AG = (0.862, 1.374, 0.805)
FLAP_SLOPE = 0.215
FLAP_SLOPE_E = 0.18
WS_Z0 = 1.293
WS_K = 0.345
T_TIP = (0.865, 1.281, 0.811)
G_IN = (0.505, 1.602)
Y_REAR = -2.20
KNOTS = {
    "C": [1.595, 0.35, -0.55, -1.984],
    "L7": [1.53, 1.319, 0.35, -0.55, -1.30, -1.984],
    "L6": [1.53, 1.432, 1.28, 0.35, -0.55, -1.07, -1.984],
    "L5": [1.565, 1.432, 1.28, 0.26, -0.95, -1.07, -1.984],
    "L4": [1.70, 1.10, -1.50, -1.90],
    "L3": [1.70, 0.90, -0.30, -1.41, -1.90],
}
RAIL_W = 0.045
_RS = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "blueprint", "rail_side.json")))


def side_z(key, x, y):
    d = 12.0 - x
    u = 2334.4 - y * 4935.0 / d
    us = _RS["belt_u"] if key == "belt" else _RS["u"]
    return 1.0 - (np.interp(u, us, _RS[key]) - 405.8) * d / 4935.0
Y_F = Y_FRONT
_FIT = {}


def fmap(y_old):
    return Y_FMAP - (Y_FRONT_OLD - y_old) * XS


def inv(y):
    return Y_FRONT_OLD - (Y_FMAP - y) / XS


def dz(y):
    return -0.022 + 0.0085 * (1.4125 - y)


def fit_pq(ys, vs, knots):
    ys = np.asarray(ys, float)
    vs = np.asarray(vs, float)
    k = np.asarray(knots, float)
    m = len(k) - 1
    A = []
    rhs = []
    for y, v in zip(ys, vs):
        s = int(np.clip(np.searchsorted(k, y, side="right") - 1, 0, m - 1))
        t = (y - k[s]) / (k[s + 1] - k[s])
        r = np.zeros(2 * m + 1)
        r[s] += (1 - t) ** 2
        r[s + 1] += t * t
        r[m + 1 + s] += 2 * t * (1 - t)
        A.append(r)
        rhs.append(v)
    for s in range(m):
        r = np.zeros(2 * m + 1)
        r[s] = -0.5
        r[s + 1] = -0.5
        r[m + 1 + s] = 1.0
        A.append(r * 0.35)
        rhs.append(0.0)
    sol = np.linalg.lstsq(np.array(A), np.array(rhs), rcond=None)[0]
    return k, sol[:m + 1], sol[m + 1:]


def eval_pq(fit, y):
    k, E, M = fit
    y = np.clip(np.asarray(y, float), k[0], k[-1])
    s = np.clip(np.searchsorted(k, y, side="right") - 1, 0, len(k) - 2)
    t = (y - k[s]) / (k[s + 1] - k[s])
    return (1 - t) ** 2 * E[s] + 2 * t * (1 - t) * M[s] + t * t * E[s + 1]


def fits(name):
    if name in _FIT:
        return _FIT[name]
    pts = sorted(LINES[name])
    ys = np.array([p[0] for p in pts])
    xs = np.array([p[1] for p in pts])
    zs = np.array([p[2] for p in pts])
    if name in KNOTS:
        kz = sorted(set([ys[0], ys[-1]] + [v for v in KNOTS[name] if ys[0] < v < ys[-1]]))
        kx = sorted(set([ys[0], ys[-1]] + [float(inv(v)) for v in KNOTS[name] if ys[0] < inv(v) < ys[-1]]))
        dense = np.linspace(ys[0], ys[-1], 200)
        fx = fit_pq(dense, pchip(ys, xs, dense), kx)
        fz = fit_pq(dense, pchip(ys, zs, dense), kz)
    else:
        fx = fit_pq(ys, xs, list(ys))
        fz = fit_pq(ys, zs, list(ys))
    _FIT[name] = (ys, fx, fz)
    return _FIT[name]


STRAIGHT = {"L7": [1.319, 1.53], "C": [1.595]}


def line_raw(name, y):
    x, yy, z = line_base(name, y)
    if name in STRAIGHT:
        ys, fx, fz = fits(name)
        anchors = STRAIGHT[name] + [float(fmap(ys[-1]))]
        y = np.asarray(yy, float)
        for a0, a1 in zip(anchors, anchors[1:]):
            xa, _, za = line_base(name, a0)
            xb, _, zb = line_base(name, a1)
            t = np.clip((y - a0) / (a1 - a0), 0, 1)
            m = (y > a0) & (y <= a1)
            x = np.where(m, xa + (xb - xa) * t, x)
            z = np.where(m, za + (zb - za) * t, z)
    return x, yy, z


def line_base(name, y):
    ys, fx, fz = fits(name)
    y = np.clip(np.asarray(y, float), Y_REAR, fmap(ys[-1]))
    yx = np.clip(inv(y), ys[0], ys[-1])
    w = np.clip((y - 1.6) / 0.4, 0, 1)
    w = w * w * (3 - 2 * w)
    yz = np.clip(y + w * (yx - y), ys[0], ys[-1])
    x = XS * eval_pq(fx, yx)
    z = eval_pq(fz, yz)
    if name in ("L3", "L4", "L5", "L6", "L7", "C"):
        z = z + dz(y)
    return x, y, z


_ANCH = {}
SINK_D = 0.045
SINK_ON = [True]


def sink(y, ease=True):
    t = np.clip((Y_RIDGE0 - y) / (Y_RIDGE0 - Y_DECK), 0, 1)
    if not ease:
        return SINK_D * t
    e = 0.25
    f = np.where(t < e, t * t / (2 * e), t - e / 2) / (1 - e / 2)
    return SINK_D * f


def ridge_x(y):
    r = _ANCH["r"]
    return float(r["xk"] + r["slope"] * (float(y) - Y_RIDGE0))


def ridge_z(x, y):
    r = _ANCH["r"]
    return float(np.interp(float(y), [-2.2, Y_RIDGE0], [r["zt"], r["zk"]]))


def _core(name, y):
    x, y, z = line_raw(name, y)
    if name in ("L5", "L6"):
        w = np.clip((y - 1.20) / 0.10, 0, 1)
        w = w * w * (3 - 2 * w)
        x7, _, z7 = line_raw("L7", y)
        x4, _, z4 = line_raw("L4", y)
        f = 2.0 / 3.0 if name == "L5" else 1.0 / 3.0
        x = x * (1 - w) + (x7 + (x4 - x7) * f) * w
        z = z * (1 - w) + (z7 + (z4 - z7) * f) * w
    if name in ("L5", "L6"):
        wr = np.clip((-1.12 - y) / 0.10, 0, 1)
        x7, _, z7 = line_raw("L7", y)
        x4, _, z4 = line_raw("L4", y)
        zc = z7 + (z4 - z7) * np.clip((x - x7) / np.maximum(x4 - x7, 1e-6), 0, 1)
        z = z * (1 - wr) + zc * wr
    if name == "L4":
        w = np.clip((-0.15 - y) / 0.35, 0, 1)
        w = w * w * (3 - 2 * w)
        x = x * (1 - w) + np.interp(y, [-2.2, -1.92, -0.42], [0.900, 0.906, 0.983]) * w
    if name in ("L7", "C") and SINK_ON[0]:
        zs = line_raw(name, Y_DECK)[2] - SINK_D
        zt = line_raw(name, -2.2)[2]
        u = np.clip((Y_DECK - y) / (Y_DECK + 2.2), 0, 1)
        z = np.where(y < Y_DECK, zs + (zt - zs) * u, z - sink(y, name == "C"))
    if name == "L7":
        x = x + np.interp(y, [-2.2, Y_DECK], [0.133, 0.0])
    if name == "L5":
        wb = np.clip((y - (Y_K - 0.16)) / 0.16, 0, 1)
        wb = wb * wb * (3 - 2 * wb) * (y < 1.25)
        z = z * (1 - wb) + side_z("belt", x, y) * wb
    if name == "L6":
        z = np.where((y >= Y_TIP - 0.005) & (y < 1.23), side_z("bot", x, y), z)
    if name == "C":
        d = z - (WS_Z0 - WS_K * y)
        z = np.where(d > 0, z - d * np.clip((y - 0.05) / 0.25, 0, 1), z)
        cap = 1.0 - (np.interp(2334.4 - y * 4935.0 / 12.0, _RS["u"], _RS["top"]) - 1.0 - 405.8) * 12.0 / 4935.0
        wc = np.clip((y + 1.35) / 0.40, 0, 1)
        wc = wc * wc * (3 - 2 * wc) * (y < 0.6)
        z = z + (np.minimum(z, cap) - z) * wc
    if name == "L7":
        x6, _, z6 = line_raw("L6", y)
        w = np.clip((1.30 - y) / 0.06, 0, 1) * np.clip((y + 1.07) / 0.35, 0, 1)
        rw = np.interp(y, [0.0, 0.29, 0.6, 1.3], [0.042, 0.034, 0.016, 0.009]) + 0.026 * np.clip((-0.40 - y) / 0.67, 0, 1)
        x = x * (1 - w) + (x6 - rw) * w
        z = z * (1 - w) + (z6 + 0.009 + 0.015 * np.clip((-0.40 - y) / 0.67, 0, 1)) * w
        wt = np.clip((y + 1.25) / 0.40, 0, 1)
        wt = wt * wt * (3 - 2 * wt) * (y < 1.23)
        z = z * (1 - wt) + side_z("top", x, y) * wt
    return np.stack([x, y, z], axis=-1)


HOOD_Z = [(1.602, 0.760), (1.679, 0.745), (1.796, 0.712), (1.915, 0.668), (2.034, 0.616), (2.156, 0.555), (2.30, 0.478)]
C_Z = [(1.614, 0.756), (1.664, 0.750), (1.786, 0.731), (1.907, 0.698), (2.029, 0.652), (2.151, 0.596), (2.272, 0.529), (2.39, 0.476)]
B_X = [(1.374, 1.008), (1.60, 1.003), (1.731, 0.992), (1.87, 0.94), (2.02, 0.86), (2.16, 0.755), (2.30, X_CORNER)]
LOW = {
    "L3": [(1.731, 0.992, 1.731, 0.268), (2.02, 0.868, 2.00, 0.258), (2.17, 0.76, 2.13, 0.270), (2.30, 0.645, 2.25, 0.296)],
    "L2": [(1.731, 0.93, 1.731, 0.15), (2.02, 0.86, 1.99, 0.165), (2.30, 0.64, 2.235, 0.190)],
    "L1": [(2.02, 0.66, 2.0, 0.16), (2.30, 0.56, 2.22, 0.198)],
}
BLEND = {"L7": (S_C, S_B), "L4": (S_C, S_B), "L3": (1.5, 1.731), "L2": (1.6, 1.731), "L1": (1.85, 2.02), "L0": (2.1, 2.2), "C": (1.30, Y_GLASS_BASE)}


def bow(s):
    return float(np.interp(s, [S_B, Y_GLASS_BASE, Y_FRONT], [0.0, 0.012, 0.09]))


def dzf(y):
    return float(np.interp(y, [1.85, 1.91, 1.99, 2.06, 2.15, 2.23, 2.31, 2.39], [0.0, -0.004, -0.008, -0.0105, -0.013, -0.015, -0.012, -0.013]))


def hood_z(y):
    return float(pchip([a for a, b in HOOD_Z], [b for a, b in HOOD_Z], y)) + dzf(y)


def tab(t, p):
    k = np.array(t, float)
    return [float(np.interp(p, k[:, 0], k[:, c])) for c in range(1, k.shape[1])]


def din(p):
    return float(np.interp(p, [G_IN[1], 1.812, 2.013, Y_CORNER], [0.0, 0.012, 0.012, 0.0]))


def flap_z(s, z0, run, zg, k=FLAP_SLOPE):
    if s >= Y_FLAP_TE:
        return z0 + k * run
    zt = z0 + k * (run - (Y_FLAP_TE - s) * 0.9)
    return float(np.interp(s, [Y_GLASS_BASE, (Y_GLASS_BASE + Y_FLAP_TE) / 2, Y_FLAP_TE], [zg, zt - 0.012, zt]))


def front(name, s):
    p = s - bow(s)
    if name == "C":
        if s >= Y_HOOD_SEAM:
            tn = min(1.0, max(0.0, (2.2 - s) / 0.25))
            return np.array([0.0, s, hood_z(p) - din(p) + 0.010 * tn - 0.004 * (1 - tn)])
        ph = Y_HOOD_SEAM - bow(Y_HOOD_SEAM)
        z0 = hood_z(ph) - din(ph) + 0.010
        return np.array([0.0, s, flap_z(s, z0, Y_HOOD_SEAM - s, Z_GLASS_C)])
    if name == "L0":
        return np.array([0.0, min(s, 2.33), float(np.interp(s, [1.9, 2.2], [0.145, 0.205]))])
    if name in LOW:
        return np.array(tab(LOW[name], p))
    if name in ("L7", "L6"):
        ps = Y_HOOD_SEAM - bow(Y_HOOD_SEAM)
        if p >= G_IN[1] - 1e-9:
            x = X_CORNER + (G_IN[0] - X_CORNER) * (Y_CORNER - p) / (Y_CORNER - G_IN[1])
            z = hood_z(p) - din(p)
            if name == "L7" and s < Y_HOOD_SEAM:
                z = flap_z(s, hood_z(ps) - din(ps), ps - p, Z_GLASS_E, FLAP_SLOPE_E)
            return np.array([x, p, z])
        top = P_A if name == "L6" else P_AG
        a = np.array([G_IN[0], G_IN[1], hood_z(G_IN[1]) - din(G_IN[1]) if name == "L6" else Z_GLASS_E])
        return a + (np.array(top) - a) * (G_IN[1] - p) / (G_IN[1] - S_B)
    if name == "L5":
        u = Y_CORNER - p
        x = X_CORNER + 0.4762 * u - 0.2507 * u * u
        if p >= G_IN[1]:
            return np.array([x, p, hood_z(p) - dzf(p) * (1.0 - min(1.0, max(0.0, (p - 2.2) / 0.1))) + float(np.interp(p, [1.60, 1.674, 1.814, 1.949, 2.102, 2.174, 2.246, Y_CORNER], [0.012, 0.009, -0.007, -0.014, -0.015, -0.013, -0.003, 0.0]))])
        za = hood_z(G_IN[1]) + 0.012
        return np.array([x, p, za + (P_A[2] - za) * (G_IN[1] - p) / (G_IN[1] - S_B)])
    u = (Y_CORNER - p) / (Y_CORNER - S_B)
    return np.array([float(pchip([a for a, b in B_X], [b for a, b in B_X], p)), p, 0.478 + dzf(Y_CORNER) + 0.245 * u])


def line_at(name, y):
    s = float(min(float(np.asarray(y)), Y_FRONT))
    if name == "L5" and s < Y_K:
        return _core("L5", s)
    if name == "L6" and s < Y_TIP:
        if s > Y_M:
            a, b = _core("L6", Y_TIP), _core("L5", Y_M)
            w = (Y_TIP - s) / (Y_TIP - Y_M)
            return a + (b - a) * w
        return _core("L5", s)
    if name in ("L5", "L6"):
        if s >= S_B:
            return front(name, s)
        if s >= T_TIP[1]:
            a, b = np.array(P_A), np.array(T_TIP)
            return a + (b - a) * (S_B - s) / (S_B - T_TIP[1])
        if s > S_C:
            a, b = np.array(T_TIP), _core(name, S_C)
            v = a + (b - a) * (T_TIP[1] - s) / (T_TIP[1] - S_C)
        else:
            v = _core(name, s)
        if name == "L5" and s > BELT_S0:
            x0 = float(_core("L5", BELT_S0)[0])
            v = np.array(v, float)
            v[0] = x0 + (T_TIP[0] - x0) * (s - BELT_S0) / (T_TIP[1] - BELT_S0)
        return v
    if name == "L4" and SH_S0 < s < SH_S2:
        p0, p1 = _core("L4", SH_S0), _core("L4", SH_S0 - 0.20)
        ext = lambda t: p0 + (p0 - p1) * (t - SH_S0) / 0.20
        if s <= SH_S1:
            v = ext(s)
        else:
            a, b = ext(SH_S1), front("L4", SH_S2)
            v = a + (b - a) * (s - SH_S1) / (SH_S2 - SH_S1)
        v = np.array(v, float)
        v[1] = s
        return v
    lo, hi = BLEND[name]
    if s >= hi:
        return front(name, s)
    if s > lo:
        a, b = front(name, hi), _core(name, lo)
        v = a + (b - a) * (hi - s) / (hi - lo)
        if name in ("C", "L0"):
            v[1] = s
        if name == "C":
            v[2] = float(pchip([lo, 1.40, 1.50, hi], [b[2], 0.810, 0.777, Z_GLASS_C], s))
        return v
    return _core(name, s)


def skew(s):
    k = sorted(SKEW)
    return np.interp(s, [a for a, b in k], [b for a, b in k], left=0.0, right=0.0)


def stations(step=0.075):
    ys = list(SPECIAL)
    y = Y_FRONT
    while y > Y_TAIL:
        if min(abs(y - s) for s in ys) > step * 0.55:
            ys.append(y)
        y -= step
    return sorted(set(round(v, 4) for v in ys), reverse=True)


BELT_S0 = 0.74
SH_S0, SH_S1, SH_S2 = 0.95, 1.25, 1.60
RAIL_S0 = Y_ROOF_F
RAIL_A = 0.022
RAIL_SL = 0.20
TAIL_ADV = {"L3": 0.087, "L4": 0.087, "L5": 0.087, "L6": 0.087}
CAM_D = 18.0
CAM_YC = -1.5


def cam_k(x):
    return x * (CAM_D - 12.0) / (CAM_D * (12.0 - x))


CAM_ZC = 1.0 + cam_k(0.87)


def warp_y(x, y):
    ax = abs(x)
    f = float(np.clip((1.75 - y) / (1.75 - S_B), 0, 1))
    return y + (CAM_YC * ax / CAM_D + y * cam_k(ax)) * f


def unwarp_y(x, y):
    s = y
    for _ in range(4):
        s = s - (warp_y(x, s) - y)
    return s


def warp_z(x, z):
    return z + (CAM_ZC - 1.0) + (z - 1.0) * cam_k(abs(x))


def warp(p, zon=True):
    x, y, z = float(p[0]), float(p[1]), float(p[2])
    return np.array([x, warp_y(x, y), warp_z(x, z) if zon else z])


def skew_of(n, s):
    if n in SKEW_L:
        k = sorted(SKEW_L[n])
    elif LEVEL[n] == 0:
        k = sorted(SKEW)
    else:
        return 0.0
    return float(np.interp(s, [a for a, b in k], [b for a, b in k], left=0.0, right=0.0))


def section(s):
    out = section_raw(s)
    if not _ANCH:
        a, b, c = section_raw(RAIL_S0), section_raw(Y_TIP), section_raw(Y_RIDGE0)
        _ANCH[6] = ([float(b[6][1]), float(a[6][1])], [float(b[6][0]), float(a[6][0])])
        _ANCH[7] = ([float(c[7][1]), float(a[7][1])], [float(c[7][0]), float(a[6][0]) - RAIL_A])
    if "r" not in _ANCH:
        c, d, t = section_raw(Y_RIDGE0), section_raw(Y_DECK), section_raw(-2.2)
        ya, xa = _ANCH[7][0][1], _ANCH[7][1][1]
        _ANCH["r"] = dict(xk=float(c[7][0]), zk=float(c[7][2]), slope=(xa - float(c[7][0])) / (ya - float(c[7][1])), zt=float(t[7][2]), xs=float(d[7][0]))
    if Y_DECK < s < Y_RIDGE0:
        out[7][0] = float(np.interp(out[7][1], [Y_DECK, Y_RIDGE0], [_ANCH["r"]["xs"], _ANCH["r"]["xk"]]))
    if s < Y_DECK:
        out[7][0] = float(np.interp(out[7][1], [-2.2, Y_DECK], [ridge_x(-2.2) - 0.006, _ANCH["r"]["xs"]]))
    if "belt" not in _ANCH:
        a, b = section_raw(Y_K), section_raw(BELT_S0)
        _ANCH["belt"] = ([float(a[5][1]), float(b[5][1])], [float(a[5][2]), float(b[5][2])])
    if Y_K < s < BELT_S0:
        out[5][2] = float(np.interp(out[5][1], *_ANCH["belt"]))
    if 5 not in _ANCH:
        a, b, m, t = section_raw(Y_K), section_raw(Y_DECK_S), section_raw(Y_M), section_raw(Y_TIP)
        ys, xs = [float(b[5][1]), float(a[5][1])], [float(b[5][0]), float(a[5][0])]
        _ANCH[5] = (ys, xs, float(np.interp(float(m[5][1]), ys, xs)), float(t[6][0]))
    if s < Y_K:
        if s < Y_RIDGE0:
            xr = ridge_x(float(out[7][1]))
            zr = ridge_z(xr, float(out[7][1]))
        else:
            xr, zr = float(out[7][0]), float(out[7][2])
        x4, z4 = float(out[4][0]), float(out[4][2])

        def chord(x):
            return z4 + (zr - z4) * (x4 - x) / max(x4 - xr, 1e-6)

        w = float(np.clip((Y_K - s) / 0.10, 0, 1))
        w = w * w * (3 - 2 * w)
        if s > Y_DECK_S:
            out[5][0] = float(np.interp(out[5][1], _ANCH[5][0], _ANCH[5][1]))
        out[5][2] = float(out[5][2]) * (1 - w) + chord(float(out[5][0])) * w
        if s <= Y_M:
            out[6] = out[5].copy()
        elif s < Y_TIP:
            u = (Y_TIP - s) / (Y_TIP - Y_M)
            out[6][0] = _ANCH[5][3] + (_ANCH[5][2] - _ANCH[5][3]) * u
            out[6][2] = chord(float(out[6][0]))
    if Y_TIP < s < RAIL_S0:
        out[6][0] = float(np.interp(out[6][1], *_ANCH[6]))
    if Y_RIDGE0 < s < RAIL_S0:
        out[7][0] = float(np.interp(out[7][1], *_ANCH[7]))
    if RAIL_S0 <= s < 1.47:
        out[7][0] = min(float(out[7][0]), _ANCH[7][1][1] + RAIL_SL * (float(out[7][1]) - _ANCH[7][0][1]))
    return out


def section_raw(s):
    out = []
    ta = float(np.clip((-2.0 - s) / 0.2, 0, 1)) ** 1.5
    for n in ORDER:
        p = line_at(n, s + skew_of(n, s) + TAIL_ADV.get(n, 0.0) * ta)
        q = warp(p, n not in ("L0", "L1", "L2"))
        if n == "L7":
            w = float(np.clip((s + 1.3) / 0.4, 0, 1))
            q[1] = q[1] * w + float(p[1]) * (1 - w)
        if n in ("L6", "L7") and s <= RAIL_S0:
            q[0] -= float(np.interp(s, [-2.0, -1.3, RAIL_S0], [0.0, 0.04, 0.044]))
        out.append(q)
    if RAIL_S0 < s < T_TIP[1]:
        x6a = float(warp(line_at("L6", RAIL_S0 + skew_of("L6", RAIL_S0)))[0]) - 0.044
        x6t = x6a + (T_TIP[0] - x6a) * (s - RAIL_S0) / (T_TIP[1] - RAIL_S0)
        d = float(out[6][0]) - x6t
        out[6][0] -= d
        out[7][0] -= d
    for j in range(3, 8):
        if j == 6 and S_B + 0.005 < s < Y_HOOD_SEAM - 0.001:
            continue
        if np.linalg.norm(out[j + 1] - out[j]) < 0.004 and j + 1 < 8:
            out[j + 1] = out[j].copy()
    return np.array(out)
