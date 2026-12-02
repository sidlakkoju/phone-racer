import os
import sys
import math
import random
import shutil

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib
import envlib
importlib.reload(envlib)
from envlib import MB, Family, material, render_family

SEG = 4.0
T = 0.008
RAIL_Z = (0.14, 0.47)
TYRE_R = SEG / 12.0
TYRE_H = 0.21
K = [(0.083, 0.0), (0.083, 0.01), (0.0, 0.048), (0.0, 0.108), (0.083, 0.146), (0.083, 0.166), (0.0, 0.204), (0.0, 0.264), (0.083, 0.302), (0.083, 0.312)]
VAR_OFF = {"": 0.0, "_b": 1.37, "_c": 2.71}


def round_poly(pts, r, n):
    if n == 0:
        return list(pts)
    out = [pts[0]]
    for i in range(1, len(pts) - 1):
        a, b, c = pts[i - 1], pts[i], pts[i + 1]
        la = math.hypot(a[0] - b[0], a[1] - b[1])
        lc = math.hypot(c[0] - b[0], c[1] - b[1])
        ra, rc = min(r, la * 0.45), min(r, lc * 0.45)
        p0 = (b[0] + (a[0] - b[0]) * ra / la, b[1] + (a[1] - b[1]) * ra / la)
        p1 = (b[0] + (c[0] - b[0]) * rc / lc, b[1] + (c[1] - b[1]) * rc / lc)
        for k in range(n + 1):
            t = k / n
            out.append(((1 - t) ** 2 * p0[0] + 2 * t * (1 - t) * b[0] + t * t * p1[0], (1 - t) ** 2 * p0[1] + 2 * t * (1 - t) * b[1] + t * t * p1[1]))
    out.append(pts[-1])
    return out


def arcv(prof):
    ln = [0.0]
    for i in range(len(prof) - 1):
        ln.append(ln[-1] + math.hypot(prof[i + 1][0] - prof[i][0], prof[i + 1][1] - prof[i][1]))
    return [l / ln[-1] for l in ln]


def rail(mb, z0, xs, lod, uoff=0.0, off=None, yb=T, back=True, end_edge=False):
    pf = round_poly(K, 0.014, [2, 1, 0][lod])
    pb = round_poly(K, 0.014, [1, 0, 0][lod])

    def secs(prof, dy0):
        out = []
        for x in xs:
            dy, dz = off(x) if off else (0.0, 0.0)
            out.append([(x, p[0] + dy0 + dy, p[1] + z0 + dz) for p in prof])
        return out

    us = [x + uoff for x in xs]
    mb.loft(secs(pf, yb), us, "galv_rail", arcv(pf))
    if back:
        mb.loft(secs(list(reversed(pb)), yb + T), us, "galv_rail", list(reversed(arcv(pb))))
        if lod < 2:
            mb.loft(secs([(K[0][0] + T, 0.0), (K[0][0], 0.0)], yb), us, "galv_rail", [0.0, 0.02])
            mb.loft(secs([(K[-1][0], K[-1][1]), (K[-1][0] + T, K[-1][1])], yb), us, "galv_rail", [0.98, 1.0])
    if end_edge:
        x = xs[-1]
        a = [(x, p[0] + yb, p[1] + z0) for p in pf]
        b = [(x, p[0] + yb + T, p[1] + z0) for p in pf]
        mb.loft([a, b], [x + uoff, x + uoff + 0.01], "galv_rail", arcv(pf))


def bolt(mb, x, y, z, r=0.014, h=0.01, n=6, uoff=0.0):
    mb.tube((x, y, z), (x, y - h, z), r, r * 0.6, n, "steel_post", 0.55, 0.7, cap1=True, uoff=uoff)


def c_post(mb, xc, y0, ztop, lod, zbot=0.0):
    if lod < 2:
        mb.box(xc - 0.03, y0, zbot, xc - 0.02, y0 + 0.12, ztop, "steel_post", skip="z-", vr=(0, 0.85), uoff=xc * 3.1)
        mb.box(xc - 0.02, y0, zbot, xc + 0.03, y0 + 0.01, ztop, "steel_post", skip="z-x-", vr=(0, 0.85), uoff=xc * 1.7)
        mb.box(xc - 0.02, y0 + 0.11, zbot, xc + 0.03, y0 + 0.12, ztop, "steel_post", skip="z-x-", vr=(0, 0.85), uoff=xc * 2.3)
    else:
        mb.box(xc - 0.04, y0, zbot, xc + 0.04, y0 + 0.12, ztop, "steel_post", skip="z-", vr=(0, 0.85), uoff=xc * 1.7)


POST_Y = 0.083 + 2 * T + 0.09


def armco(variant):
    uo = VAR_OFF[variant]

    def build(lod):
        mb = MB()
        xs = [[0, 1, 2, 3, 4], [0, 2, 4], [0, 2, 4]][lod]
        for z0 in RAIL_Z:
            rail(mb, z0, xs, lod, uo)
            if lod < 2:
                rail(mb, z0, [0.0, 0.32], lod, uo + 2.0, yb=0.0, back=False, end_edge=True)
        for xc in (0.16, 2.16):
            c_post(mb, xc, POST_Y, 0.81, lod)
            for z0 in RAIL_Z:
                mb.box(xc - 0.055, 0.083 + 2 * T, z0 + 0.09, xc + 0.055, POST_Y, z0 + 0.222, "steel_post", skip="y-y+" if lod else "", vr=(z0 - 0.3, z0 + 0.6), uoff=0.4 + xc)
                if lod < 2:
                    yv = 0.083 + (0.0 if xc < 1 else T)
                    bolt(mb, xc, yv, z0 + 0.156, 0.016, 0.011, 6 if lod == 0 else 4, xc)
        if lod < 2:
            for z0 in RAIL_Z:
                for xb in (0.06, 0.26):
                    for dz, yy in ((0.03, 0.045), (0.127, 0.045), (0.185, 0.045), (0.282, 0.045)):
                        bolt(mb, xb, yy, z0 + dz, 0.012, 0.009, 6 if lod == 0 else 4, xb + dz)
        return mb
    return build


def armco_end(mirror=False):
    L = 3.0

    def build(lod):
        mb = MB()
        n = [10, 7, 3][lod]

        def off(x):
            t = x / L
            s = t * t * (3 - 2 * t)
            return (0.5 * t * t, -0.82 * s)

        xs = [L * k / n for k in range(n + 1)]
        for z0 in RAIL_Z:
            rail(mb, z0, xs, lod, 0.6, off)
        for xc in (0.16, 1.2):
            dy, dz = off(xc)
            c_post(mb, xc, POST_Y + dy, 0.81 + dz, lod)
            for z0 in RAIL_Z:
                if z0 + dz + 0.09 > 0.02:
                    mb.box(xc - 0.055, 0.083 + 2 * T + dy, z0 + dz + 0.09, xc + 0.055, POST_Y + dy, z0 + dz + 0.222, "steel_post", skip="y-y+" if lod else "", vr=(z0 - 0.3, z0 + 0.6), uoff=0.4 + xc)
                    if lod < 2:
                        bolt(mb, xc, 0.083 + T + dy, z0 + dz + 0.156, 0.016, 0.011, 6 if lod == 0 else 4, xc)
        if mirror:
            mb.mirror_x(L / 2)
        return mb
    return build


def grass(seed, count, x0, x1, y0, y1, hmin=0.12, hmax=0.32, anchors=()):
    def make():
        rng = random.Random(seed)
        mb = MB()
        spots = [(ax + rng.uniform(-0.08, 0.08), ay + rng.uniform(-0.05, 0.05)) for ax, ay in anchors]
        spots += [(rng.uniform(x0, x1), rng.uniform(y0, y1)) for _ in range(count)]
        for (x, y) in spots:
            w = rng.uniform(0.22, 0.4)
            h = rng.uniform(hmin, hmax)
            t = rng.randrange(4)
            a = rng.uniform(0, math.pi)
            for da in (0.0, math.pi / 2):
                d = (math.cos(a + da), math.sin(a + da), 0)
                mb.panel((x, y, 0), d, -w / 2, w / 2, 0.0, h, "grass", fu=(t * 0.25 + 0.01, t * 0.25 + 0.24))
        return mb
    return make


def tyre(mb, cx, cy, z0, lod, top, half, rng):
    n = [16, 8, 6][lod]
    Rr = TYRE_R - 0.004
    uo = rng.random()
    a0, a1, nn = (0.0, math.pi, n // 2) if half else (0.0, 2 * math.pi, n)
    c = (cx, cy, z0)
    if lod == 0 or (lod == 1 and (top or not half)):
        mb.lathe(c, [(Rr - 0.04, 0.004), (Rr, 0.045), (Rr, 0.165), (Rr - 0.04, 0.206)], nn, "tyre_tread", [0.02, 0.18, 0.82, 0.98], a0, a1, uoff=uo)
    else:
        mb.lathe(c, [(Rr - 0.004, 0.0), (Rr - 0.004, TYRE_H)], nn, "tyre_tread", [0.06, 0.94], a0, a1, uoff=uo)
    if top:
        zt = 0.206 if lod < 2 else TYRE_H
        if lod < 2:
            mb.lathe(c, [(Rr - 0.04, zt), (0.27, zt + 0.01), (0.2, zt + 0.002)], n, "tyre_side", [1.0, 0.5, 0.14], uoff=uo)
            mb.lathe(c, [(0.2, zt + 0.002), (0.2, 0.0)], n, "tyre_side", [0.1, 0.0], uoff=uo)
            zc = 0.0
        else:
            mb.lathe(c, [(Rr - 0.004, zt), (0.2, zt)], n, "tyre_side", [1.0, 0.14], uoff=uo)
            zc = zt
        ring = [(cx + 0.2 * math.cos(2 * math.pi * k / n), cy + 0.2 * math.sin(2 * math.pi * k / n), z0 + zc) for k in range(n)]
        mb.poly(ring, "tyre_side", lambda p: (uo + (p[0] - cx) * 0.2, 0.02))


def tyre_wall(variant, painted=False):
    uo = VAR_OFF[variant]
    breg = "belt_paint" if painted else "belt"

    def build(lod):
        mb = MB()
        rng = random.Random(7 + int(uo * 100))
        nx = [12, 6, 2][lod]
        amp = 0.02
        BT = 0.024

        def by(x):
            return BT + amp * 0.5 * (1 - math.cos(2 * math.pi * (x - TYRE_R) / (2 * TYRE_R)))

        xs = [SEG * i / nx for i in range(nx + 1)]
        us = [x + uo for x in xs]
        H = 1.0
        ch = 0.007 if lod == 0 else 0.0
        if ch:
            mb.loft([[(x, by(x), 0.0), (x, by(x), H - ch), (x, by(x) + ch, H), (x, by(x) + BT - ch, H), (x, by(x) + BT, H - ch)] for x in xs], us, breg, [0.0, 0.965, 0.975, 0.99, 1.0])
        else:
            mb.loft([[(x, by(x), 0.0), (x, by(x), H)] for x in xs], us, breg, [0.0, 1.0])
            mb.loft([[(x, by(x), H), (x, by(x) + BT, H)] for x in xs], us, breg, [0.975, 1.0])
        if lod < 2:
            mb.loft([[(x, by(x) + BT, H - ch), (x, by(x) + BT, 0.0)] for x in xs], us, "belt", [0.9, 0.3])
            lx = [0.0, 0.14, 0.28, 0.288]
            fo = [BT, BT, BT, BT - 0.008]
            mb.loft([[(x, by(x) - o, 0.0), (x, by(x) - o, H)] for x, o in zip(lx, fo)], [x + uo + 2.2 for x in lx], breg, [0.0, 1.0])
            mb.loft([[(x, by(x) - o, H), (x, by(x), H)] for x, o in zip(lx, fo)], [x + uo for x in lx], breg, [0.975, 1.0])
            xe = lx[-1]
            mb.quad((xe, by(xe) - fo[-1], 0.0), (xe, by(xe), 0.0), (xe, by(xe), H), (xe, by(xe) - fo[-1], H), breg, uo, 0.0, uo + 0.02, 1.0)
        for row in range(2):
            cy = 2 * BT + 0.004 + TYRE_R + row * 2 * TYRE_R
            for k in range(6):
                cx = TYRE_R + 2 * TYRE_R * k
                for lvl in range(5):
                    top = lvl == 4
                    jx, jy = rng.uniform(-0.006, 0.006), rng.uniform(-0.004, 0.004)
                    half = (not top) and row == 0 and 0 < k < 5
                    tyre(mb, cx + jx, cy + jy, lvl * TYRE_H, lod, top, half, rng)
        if lod < 2:
            for k in range(6):
                for z in (0.2 * H, 0.82 * H):
                    x = TYRE_R + 2 * TYRE_R * k
                    if x < 0.3:
                        continue
                    y = by(x)
                    if lod == 0:
                        mb.box(x - 0.04, y - 0.008, z - 0.04, x + 0.04, y, z + 0.04, "steel_post", skip="y+", vr=(z - 0.3, z + 0.3), uoff=k * 0.7)
                    bolt(mb, x, y - (0.008 if lod == 0 else 0), z, 0.016, 0.012, 8 if lod == 0 else 4, k * 0.3)
        return mb
    return build


JF = [(0.0, 0.0), (0.0, 0.08), (0.125, 0.33), (0.172, 0.975), (0.197, 1.0)]
JT = [(0.197, 1.0), (0.403, 1.0)]
JB = [(0.403, 1.0), (0.428, 0.975), (0.475, 0.33), (0.6, 0.08), (0.6, 0.0)]


def jersey(mb, lod, uo=0.0):
    c = 0.018
    if lod == 0:
        xs = [(0.004, c), (0.004 + c, 0.0), (1.335, 0.0), (2.665, 0.0), (SEG - 0.004 - c, 0.0), (SEG - 0.004, c)]
    elif lod == 1:
        xs = [(0.004, 0.0), (2.0, 0.0), (SEG - 0.004, 0.0)]
    else:
        xs = [(0.004, 0.0), (2.0, 0.0), (SEG - 0.004, 0.0)]

    def ins(p, d):
        return (p[0] + (d if p[0] < 0.3 else -d), p[1] - (d if p[1] > 0.9 else 0.0))

    f = JF if lod < 2 else [JF[0], JF[1], JF[2], JF[4]]
    b = JB if lod < 2 else [JB[0], JB[2], JB[3], JB[4]]
    us = [x + uo for x, _ in xs]
    for prof, reg, v0, v1, du in ((f, "concrete", 0.0, 1.0, 0.0), (JT, "concrete_top", 0.1, 0.9, 0.0), (b, "concrete", 1.0, 0.0, 1.7)):
        av = arcv(prof)
        vs = [v0 + (v1 - v0) * a for a in av]
        mb.loft([[(x,) + ins(p, d) for p in prof] for x, d in xs], [u + du for u in us], reg, vs)
    loop = f + b[1:]
    d0 = xs[0][1]
    mb.poly([(xs[0][0],) + ins(p, d0) for p in reversed(loop)], "concrete_top", lambda p: (p[1] + uo, p[2]))
    mb.poly([(xs[-1][0],) + ins(p, d0) for p in loop], "concrete_top", lambda p: (p[1] + 1.3 + uo, p[2]))
    if lod < 2:
        for xc in (1.0, 3.0):
            n = 5 if lod == 0 else 3
            mb.tube((xc - 0.07, 0.3, 0.99), (xc - 0.07, 0.3, 1.06), 0.009, 0.009, n, "steel_post", 0.75, 0.95)
            mb.tube((xc + 0.07, 0.3, 0.99), (xc + 0.07, 0.3, 1.06), 0.009, 0.009, n, "steel_post", 0.75, 0.95)
            mb.tube((xc - 0.078, 0.3, 1.06), (xc + 0.078, 0.3, 1.06), 0.009, 0.009, n, "steel_post", 0.75, 0.95, along_u=True)


def concrete_barrier(variant):
    def build(lod):
        mb = MB()
        jersey(mb, lod, VAR_OFF[variant])
        return mb
    return build


FENCE_PATH = [(0.245, 1.0), (0.245, 3.05), (0.215, 3.22), (0.13, 3.38), (-0.335, 3.84)]
POST_PATH = [(0.30, 1.0), (0.30, 3.05), (0.27, 3.24), (0.18, 3.415), (-0.30, 3.89)]
CABLE_T = [0.12, 0.27, 0.42, 0.57, 0.72, 0.9]


def path_point(path, t):
    ln = [0.0]
    for i in range(len(path) - 1):
        ln.append(ln[-1] + math.hypot(path[i + 1][0] - path[i][0], path[i + 1][1] - path[i][1]))
    d = t * ln[-1]
    for i in range(len(path) - 1):
        if d <= ln[i + 1] or i == len(path) - 2:
            f = (d - ln[i]) / (ln[i + 1] - ln[i])
            return (path[i][0] + (path[i + 1][0] - path[i][0]) * f, path[i][1] + (path[i + 1][1] - path[i][1]) * f)


def concrete_fence(variant):
    uo = VAR_OFF[variant]

    def build(lod):
        mb = MB()
        jersey(mb, lod, uo)
        xs = [[0, 1, 2, 3, 4], [0, 2, 4], [0, 4]][lod]
        path = FENCE_PATH if lod < 2 else [FENCE_PATH[0], FENCE_PATH[1], FENCE_PATH[4]]
        vs = [0.0]
        for i in range(len(path) - 1):
            vs.append(vs[-1] + math.hypot(path[i + 1][0] - path[i][0], path[i + 1][1] - path[i][1]))
        mb.loft([[(x, p[0], p[1]) for p in path] for x in xs], xs, "fence", vs, mat=1, tile_v=True)
        ppath = [POST_PATH, POST_PATH, [POST_PATH[0], POST_PATH[1], POST_PATH[3], POST_PATH[4]]][lod]
        for xc in (1.0, 3.0):
            mb.pipe([(xc, p[0], p[1]) for p in ppath], [0.045, 0.05, 0.07][lod], [10, 6, 4][lod], "steel_post", 0.3, 0.95, uoff=xc)
            if lod < 2:
                mb.box(xc - 0.1, 0.2, 1.0, xc + 0.1, 0.4, 1.014, "steel_post", skip="z-", vr=(0.9, 1.1), vtop=(0.4, 0.6), uoff=0.2)
            if lod < 2:
                for bx, byy in ((-0.075, 0.225), (0.075, 0.225), (-0.075, 0.375), (0.075, 0.375)):
                    mb.tube((xc + bx, byy, 1.014), (xc + bx, byy, 1.03), 0.012, 0.011, 6, "steel_post", 0.5, 0.6, cap1=True)
                mb.tube((xc, POST_PATH[-1][0], POST_PATH[-1][1]), (xc, POST_PATH[-1][0] - 0.004, POST_PATH[-1][1] + 0.004), 0.05, 0.05, 8, "steel_post", 0.5, 0.6, cap1=True)
        if lod < 2:
            mb.tube((1.0, 0.345, 2.45), (1.0, 1.3, 0.02), 0.03, 0.03, 6 if lod == 0 else 4, "steel_post", 0.9, 0.05)
            mb.box(0.9, 1.2, 0.0, 1.1, 1.42, 0.02, "steel_post", skip="z-", vr=(0, 0.3), vtop=(0.0, 0.2))
        py, pz = FENCE_PATH[-1]
        mb.tube((0, py - 0.012, pz + 0.01), (SEG, py - 0.012, pz + 0.01), [0.021, 0.03, 0.05][lod], [0.021, 0.03, 0.05][lod], [6, 4, 3][lod], "steel_post", 0.4, 0.6, along_u=True)
        if lod < 2:
            mb.tube((0, 0.235, 1.035), (SEG, 0.235, 1.035), 0.016, 0.016, 6 if lod == 0 else 3, "steel_post", 0.4, 0.6, along_u=True)
        for i, t in enumerate(CABLE_T):
            if lod == 2 or (lod == 1 and i % 2):
                continue
            cy, cz = path_point(FENCE_PATH, t)
            cr = 0.009 if lod == 0 else 0.018
            mb.tube((0, cy - 0.012 - cr, cz), (SEG, cy - 0.012 - cr, cz), cr, cr, 5 if lod == 0 else 3, "steel_post", 0.45, 0.6, along_u=True)
            if lod == 0 and i % 2 == 0:
                mb.tube((1.2, cy - 0.012, cz), (1.38, cy - 0.012, cz), 0.016, 0.016, 6, "steel_post", 0.45, 0.6, along_u=True, cap0=True, cap1=True)
            if lod < 2:
                for xc in (1.0, 3.0):
                    px, pz2 = path_point(POST_PATH, t)
                    mb.box(xc - 0.012, cy - 0.03, cz - 0.012, xc + 0.012, px - 0.03, cz + 0.012, "steel_post", vr=(cz - 0.3, cz + 0.3), uoff=1.0)
        return mb
    return build


def main(render_only=None, do_render=True):
    render_only = render_only or (os.environ.get("ENV_ONLY", "").split(",") if os.environ.get("ENV_ONLY") else None)
    fam = Family("barriers")
    mb_ = material("env_barriers", "barriers")
    mf = material("env_fence", "fence", alpha=True, two_sided=True, normal=False, blend=True, vcol=False)
    mg = material("env_grass", "grass", alpha=True, two_sided=True, normal=False, cutoff=0.4, vcol=False)
    conv = dict(pivot="start end, ground level, track-facing front line at local Y=0 (Blender) with the body extending to +Y", tile="4.0 m along +X; variants (no suffix, _b, _c) are interchangeable")
    for i, var in enumerate(VAR_OFF):
        gr = dict(seed=11 + i, amount=0.1, off=i * 13.0)
        fam.add("armco" + var, armco(var), [mb_], col=[(0, 0, 0, SEG, 0.31, 0.81)], info=conv, bevel=0.004, ao=dict(dist=0.4, strength=0.55), grime=gr,
                extras=(lambda i=i, var=var: {"armco%s_grass" % var: (grass(21 + i, 5, 0, SEG, 0.0, 0.3, anchors=((0.16, 0.24), (2.16, 0.24)))(), [mg], None)}))
    c2 = dict(pivot="armco_end: joining end at the origin, rail flares back and buries toward +X over 3 m; armco_start is its mirror with the joining end at X=3", tile="3.0 m terminal")
    fam.add("armco_end", armco_end(False), [mb_], col=[(0, 0, 0, 1.6, 0.4, 0.6)], info=c2, bevel=0.004, ao=dict(dist=0.5), grime=dict(seed=31, amount=0.2))
    fam.add("armco_start", armco_end(True), [mb_], col=[(1.4, 0, 0, 3.0, 0.4, 0.6)], info=c2, bevel=0.004, ao=dict(dist=0.5), grime=dict(seed=32, amount=0.2))
    tw_col = [(0, 0, 0, SEG, 0.03 + 4 * TYRE_R, 5 * TYRE_H)]
    for i, var in enumerate(VAR_OFF):
        fam.add("tyre_wall" + var, tyre_wall(var), [mb_], col=tw_col, info=conv, ao=dict(dist=0.45, strength=0.9), grime=dict(seed=41 + i, amount=0.2, off=i * 9.0),
                extras=(lambda i=i, var=var: {"tyre_wall%s_grass" % var: (grass(51 + i, 6, 0, SEG, -0.03, 0.02, 0.08, 0.2)(), [mg], None)}))
    for i, var in enumerate(("", "_b")):
        fam.add("tyre_wall_painted" + var, tyre_wall(var, True), [mb_], col=tw_col, info=dict(conv, tile="4.0 m along +X; red and white painted belt, variants (no suffix, _b)"),
                ao=dict(dist=0.45, strength=0.9), grime=dict(seed=45 + i, amount=0.25, off=i * 9.0))
    for i, var in enumerate(VAR_OFF):
        gr = dict(seed=61 + i, amount=0.15, off=i * 17.0)
        fam.add("concrete_barrier" + var, concrete_barrier(var), [mb_], col=[(0, 0, 0, SEG, 0.6, 1.0)], info=conv, bevel=0.012, ao=dict(dist=0.6), grime=gr,
                extras=(lambda i=i, var=var: {"concrete_barrier%s_grass" % var: (grass(71 + i, 7, 0, SEG, -0.03, 0.0, 0.08, 0.22)(), [mg], None)}))
        fam.add("concrete_fence" + var, concrete_fence(var), [mb_, mf], col=[(0, 0, 0, SEG, 0.6, 1.0)], bevel=0.012, ao=dict(dist=0.6), grime=gr,
                info=dict(conv, note="the mesh uses the alpha-blended env_fence material, so the wire texture averages to a translucent veil in the distance instead of vanishing or turning solid"),
                extras=(lambda i=i, var=var: {"concrete_fence%s_grass" % var: (grass(81 + i, 7, 0, SEG, -0.03, 0.0, 0.08, 0.22)(), [mg], None)}))
    st = fam.stats()
    for k, v in st.items():
        print("STAT", k, v["tris"], v["dims"])
    fam.export()
    shutil.copyfile(os.path.join(envlib.TEX, "world_grime_mask.png"), os.path.join(envlib.OUT, "textures", "world_grime_mask.png"))
    if do_render:
        seq = ["", "_b", "_c", "", "_c", "_b"]
        shots = {
            "armco": dict(car=(7.5, -3.6, 0), cam=(-1.8, -4.6, 1.25), target=(8, 0.1, 0.5), lens=30,
                          close_cam=(1.5, -1.15, 0.85), close_target=(0.25, 0.1, 0.5), close_lens=35,
                          **{"with": [("armco" + seq[k], (4.0 * k, 0, 0)) for k in range(1, 6)]}),
            "armco_end": dict(car=(-6.5, -3.4, 0), cam=(6.5, -3.8, 1.3), target=(-0.5, 0.2, 0.35), lens=35, **{"with": [("armco", (-4, 0, 0)), ("armco_b", (-8, 0, 0))]},
                              close_cam=(3.4, -1.7, 0.9), close_target=(1.4, 0.3, 0.3), close_lens=35),
            "tyre_wall": dict(car=(6.5, -3.6, 0), cam=(-2.2, -4.6, 1.5), target=(6.5, 0.4, 0.55), lens=30,
                              close_cam=(-0.9, -1.3, 1.6), close_target=(0.9, 0.5, 0.75), close_lens=30,
                              **{"with": [("tyre_wall" + seq[k], (4.0 * k, 0, 0)) for k in range(1, 5)]}),
            "tyre_wall_painted": dict(car=(6.5, -3.6, 0), cam=(-2.2, -4.6, 1.5), target=(6.5, 0.4, 0.55), lens=30,
                                      close_cam=(1.2, -1.6, 1.3), close_target=(2.6, 0.2, 0.7), close_lens=30,
                                      **{"with": [("tyre_wall_painted" + ("_b" if k % 2 else ""), (4.0 * k, 0, 0)) for k in range(1, 5)]}),
            "concrete_barrier": dict(car=(6.5, -3.6, 0), cam=(-2.2, -4.8, 1.5), target=(6.5, 0.3, 0.55), lens=30,
                                     close_cam=(2.7, -1.5, 1.0), close_target=(4.1, 0.1, 0.6), close_lens=32,
                                     **{"with": [("concrete_barrier" + seq[k], (4.0 * k, 0, 0)) for k in range(1, 5)]}),
            "concrete_fence": dict(car=(7.5, -3.8, 0), cam=(-3.5, -8.5, 1.5), target=(8, 0.3, 1.9), lens=28,
                                   close_cam=(1.9, -2.0, 1.6), close_target=(0.9, 0.3, 1.5), close_lens=30,
                                   **{"with": [("concrete_fence" + seq[k], (4.0 * k, 0, 0)) for k in range(1, 6)]}),
        }
        render_family(fam, shots, render_only)
    fam.save()


if __name__ == "__main__":
    main()
