import os
import sys
import math
import random

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib
import envlib
importlib.reload(envlib)
from envlib import MB, Family, material, render_family, trans
from atlas_layout import R
from mathutils import Matrix, Vector

X = (1, 0, 0)
NX = (-1, 0, 0)
Y = (0, 1, 0)
NY = (0, -1, 0)


def hvac(mb, x, y, z, lod, reg="steel_white"):
    mb.box(x, y, z, x + 2.2, y + 1.3, z + 1.1, reg, skip="z-", fit=R[reg].u_m is None)
    if lod < 2:
        mb.panel((0, y - 0.01, 0), X, x + 0.15, x + 2.05, z + 0.15, z + 0.95, "door", fit=True)
        mb.panel((x + 2.2 + 0.01, 0, 0), Y, y + 0.15, y + 1.15, z + 0.15, z + 0.95, "door", fit=True)
        for fx in (0.55, 1.65):
            mb.tube((x + fx, y + 0.65, z + 1.1), (x + fx, y + 0.65, z + 1.2), 0.42, 0.42, 10 if lod == 0 else 6, "steel_dark", 0.3, 0.7, cap1=True)
        for fx in (0.2, 2.0):
            mb.box(x + fx - 0.1, y + 0.1, z - 0.15, x + fx + 0.1, y + 1.2, z, "steel_dark", skip="z-z+")


def seat_finish(x, y):
    # A pair of forward-pointing stripes woven through the seat banks.
    k = int(2 * x + 1.25 * abs(y - 6.6)) % 26
    return "steel_white" if k < 3 else ("steel_dark" if k < 6 else "seats")


def seat(mb, x, y, z, lod, k):
    finish = seat_finish(x, y)
    u0 = k * 0.5
    xa, xb = x + 0.03, x + 0.47
    if lod < 2:
        xs = [xa, (xa + xb) / 2, xb]
        cy = [0.0, 0.02, 0.0]
    else:
        xs = [xa, xb]
        cy = [0.0, 0.0]
    yb = y + 0.70
    us = [u0 + (xx - x) for xx in xs]
    mb.loft([[(xx, yb + c, z + 0.44), (xx, yb + c + 0.04, z + 0.85)] for xx, c in zip(xs, cy)], us, finish, [0.5, 0.97])
    mb.quad((xa, y + 0.30, z + 0.44), (xb, y + 0.30, z + 0.44), (xb, y + 0.70, z + 0.44), (xa, y + 0.70, z + 0.44), finish, u0 + 0.03, 0.05, u0 + 0.47, 0.45)
    if lod < 2:
        rx = list(reversed(xs))
        rc = list(reversed(cy))
        mb.loft([[(xx, yb + c + 0.03, z + 0.44), (xx, yb + c + 0.07, z + 0.85)] for xx, c in zip(rx, rc)], list(reversed(us)), finish, [0.5, 0.97])
        mb.loft([[(xx, yb + c + 0.04, z + 0.85), (xx, yb + c + 0.07, z + 0.85)] for xx, c in zip(xs, cy)], us, finish, [0.97, 1.0])
        mb.quad((xa, y + 0.30, z + 0.40), (xb, y + 0.30, z + 0.40), (xb, y + 0.30, z + 0.44), (xa, y + 0.30, z + 0.44), finish, u0 + 0.03, 0.0, u0 + 0.47, 0.05)
    if lod == 0:
        mb.quad((xb, yb, z + 0.44), (xb, yb + 0.03, z + 0.44), (xb, yb + 0.07, z + 0.85), (xb, yb + 0.04, z + 0.85), finish, u0 + 0.47, 0.5, u0 + 0.49, 0.97)
        mb.quad((xa, yb + 0.03, z + 0.44), (xa, yb, z + 0.44), (xa, yb + 0.04, z + 0.85), (xa, yb + 0.07, z + 0.85), finish, u0 + 0.01, 0.5, u0 + 0.03, 0.97)
        mb.quad((xb, y + 0.30, z + 0.40), (xb, y + 0.70, z + 0.40), (xb, y + 0.70, z + 0.44), (xb, y + 0.30, z + 0.44), finish, u0 + 0.1, 0.0, u0 + 0.4, 0.05)
        mb.quad((xa, y + 0.70, z + 0.40), (xa, y + 0.30, z + 0.40), (xa, y + 0.30, z + 0.44), (xa, y + 0.70, z + 0.44), finish, u0 + 0.1, 0.0, u0 + 0.4, 0.05)


def disc(mb, x, yc, zc, r, n, reg, mat=0):
    pts = [(x, yc - r * math.cos(2 * math.pi * k / n), zc + r * math.sin(2 * math.pi * k / n)) for k in range(n)]
    mb.poly(pts, reg, lambda p: (0.5 + (yc - p[1]) / (2 * r) * 0.96, 0.5 + (p[2] - zc) / (2 * r) * 0.96), mat)


def flag_pole(lod):
    mb = MB()
    n = [12, 8, 5][lod]
    mb.box(-0.35, -0.35, 0, 0.35, 0.35, 0.15, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
    pr = [1.0, 1.0, 1.8][lod]
    mb.tube((0, 0, 0.15), (0, 0, 8.0), 0.055 * pr, 0.03 * pr, n, "steel_white", 0.05, 0.95, cap1=True)
    if lod < 2:
        mb.tube((0, 0, 0.15), (0, 0, 0.18), 0.16, 0.16, n, "steel_white", 0.4, 0.6, cap1=True)
        prof = [(0.065 * math.sin(a), 8.06 - 0.065 * math.cos(a)) for a in [math.pi * k / 5 for k in range(6)]]
        mb.lathe((0, 0, 0), prof, 8, "steel_white", [0.4 + 0.04 * k for k in range(6)])
    if lod == 0:
        mb.tube((0.062, 0, 1.2), (0.04, 0, 7.95), 0.004, 0.004, 3, "steel_dark", 0.4, 0.6)
        mb.box(0.05, -0.015, 1.15, 0.09, 0.015, 1.3, "steel_dark")
        for k in range(4):
            a = k * math.pi / 2 + 0.78
            mb.tube((0.12 * math.cos(a), 0.12 * math.sin(a), 0.18), (0.12 * math.cos(a), 0.12 * math.sin(a), 0.21), 0.014, 0.014, 6, "steel_dark", 0.4, 0.6, cap1=True)
    return mb


def flag_cloth(mf):
    mb = MB()
    uv2 = []
    nx, nz = 16, 10
    x0, W, H, z1 = 0.045, 2.4, 1.6, 7.9
    for i in range(nx):
        for j in range(nz):
            ua, ub, va, vb = i / nx, (i + 1) / nx, j / nz, (j + 1) / nz
            xa, xb = x0 + W * ua, x0 + W * ub
            za, zb = z1 - H + H * va, z1 - H + H * vb
            mb.quad((xa, 0, za), (xb, 0, za), (xb, 0, zb), (xa, 0, zb), "flag", ua, va, ub, vb)
            uv2.append([(ua, va), (ub, va), (ub, vb), (ua, vb)])
    return {"flag_cloth": (mb, [mf], uv2)}


G, N, TW, D, H0, H1, H2 = 6.0, 20, 10.0, 12.5, 4.6, 8.4, 12.2
L = G * N
XT = L + TW
GD, FW, DH, CH, FZ = 9.3, 0.3, 3.6, 3.8, 0.065
DX0, DX1 = 0.5, 5.5
TOWER_Z = [H0, 8.4, 12.2, 16.0, 19.8]
CR0, CR1 = 19.8, 23.2
SCREEN = (-0.425, 2.25, 7.5, 9.19)
SPAN = 21.8
ZV = Vector((0, 0, 1))


def clad(mb, o, d, a, b, z0, z1, reg, uoff=0.0, mat=0):
    vm = R[reg].v_m or (z1 - z0)
    z = z0
    while z < z1 - 1e-5:
        h = min(vm, z1 - z)
        mb.panel(o, d, a, b, z, z + h, reg, 0.0, h / vm, uoff, mat=mat)
        z += h


def wall_f(mb, x0, x1, y, z0, z1, reg, uoff=0.0):
    clad(mb, (0, y, 0), X, x0, x1, z0, z1, reg, uoff)


def wall_b(mb, x0, x1, y, z0, z1, reg, uoff=0.0):
    clad(mb, (0, y, 0), NX, -x1, -x0, z0, z1, reg, uoff)


def wall_r(mb, x, y0, y1, z0, z1, reg, uoff=0.0):
    clad(mb, (x, 0, 0), Y, y0, y1, z0, z1, reg, uoff)


def wall_l(mb, x, y0, y1, z0, z1, reg, uoff=0.0):
    clad(mb, (x, 0, 0), NY, -y1, -y0, z0, z1, reg, uoff)


def band_f(mb, x0, x1, y, z0, z1, reg="wall"):
    mb.panel((0, y, 0), X, x0, x1, z0, z1, reg, 0.03, 0.47)


def band_b(mb, x0, x1, y, z0, z1, reg="wall"):
    mb.panel((0, y, 0), NX, -x1, -x0, z0, z1, reg, 0.03, 0.47)


def band_r(mb, x, y0, y1, z0, z1, reg="wall"):
    mb.panel((x, 0, 0), Y, y0, y1, z0, z1, reg, 0.03, 0.47)


def band_l(mb, x, y0, y1, z0, z1, reg="wall"):
    mb.panel((x, 0, 0), NY, -y1, -y0, z0, z1, reg, 0.03, 0.47)


def curtain(mb, o, d, a, b, z0, z1, lod, sb=0.24, fin=2.0):
    o = Vector(o)
    d = Vector(d)
    n = d.cross(ZV)
    gm = getattr(mb, "gm", 0)
    # Offset by complete tiles to seed a different room strip on each floor.
    # Facing and local U stay constant over a pane at every detail level.
    tile = R["glass"].u_m * round(z0 / 3.5)
    if lod == 2:
        mb.panel(tuple(o), tuple(d), a, b, z0, z1, "glass", uoff=tile, mat=gm)
        return
    mb.panel(tuple(o - n * sb), tuple(d), a, b, z0, z1, "glass", uoff=tile, mat=gm)
    P = lambda t, dep, z: tuple(o + d * t - n * dep + ZV * z)
    q = lambda p0, p1, p2, p3: mb.quad(p0, p1, p2, p3, "steel_dark", 0, 0.2, 1, 0.8)
    q(P(a, 0, z0), P(b, 0, z0), P(b, sb, z0), P(a, sb, z0))
    q(P(a, sb, z1), P(b, sb, z1), P(b, 0, z1), P(a, 0, z1))
    q(P(a, 0, z0), P(a, sb, z0), P(a, sb, z1), P(a, 0, z1))
    q(P(b, sb, z0), P(b, 0, z0), P(b, 0, z1), P(b, sb, z1))
    if lod == 0 and z1 - z0 > 2.2:
        zc, w, e = z0 + 0.85, 0.035, -0.05
        q(P(a, e, zc - w), P(b, e, zc - w), P(b, e, zc + w), P(a, e, zc + w))
        q(P(a, e, zc + w), P(b, e, zc + w), P(b, sb, zc + w), P(a, sb, zc + w))
        q(P(a, sb, zc - w), P(b, sb, zc - w), P(b, e, zc - w), P(a, e, zc - w))
    if lod == 0 and fin:
        t = math.ceil((a + 0.3) / fin) * fin
        w, e = 0.04, -0.09
        while t < b - 0.3:
            q(P(t - w, e, z0), P(t + w, e, z0), P(t + w, e, z1), P(t - w, e, z1))
            q(P(t + w, e, z0), P(t + w, sb, z0), P(t + w, sb, z1), P(t + w, e, z1))
            q(P(t - w, sb, z0), P(t - w, e, z0), P(t - w, e, z1), P(t - w, sb, z1))
            t += fin


def glass_f(mb, x0, x1, y, z0, z1, lod=1, **k):
    curtain(mb, (0, y, 0), X, x0, x1, z0, z1, lod, **k)


def glass_b(mb, x0, x1, y, z0, z1, lod=1, **k):
    curtain(mb, (0, y, 0), NX, -x1, -x0, z0, z1, lod, **k)


def glass_r(mb, x, y0, y1, z0, z1, lod=1, **k):
    curtain(mb, (x, 0, 0), Y, y0, y1, z0, z1, lod, **k)


def glass_l(mb, x, y0, y1, z0, z1, lod=1, **k):
    curtain(mb, (x, 0, 0), NY, -y1, -y0, z0, z1, lod, **k)


def down(mb, x0, x1, y0, y1, z, reg, mat=0, v0=0.2, v1=0.8):
    r = R[reg]
    ua, ub = (x0, x1) if r.u_m is not None else (0.0, 1.0)
    mb.quad((x0, y0, z), (x0, y1, z), (x1, y1, z), (x1, y0, z), reg, ua, v0, ub, v1, mat)
    mb.uv[-1] = [r.uv(ua, v0), r.uv(ua, v1), r.uv(ub, v1), r.uv(ub, v0)]


def up(mb, x0, x1, y0, y1, z, reg, mat=0, v0=0.2, v1=0.8):
    r = R[reg]
    ua, ub = (x0, x1) if r.u_m is not None else (0.0, 1.0)
    mb.quad((x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z), reg, ua, v0, ub, v1, mat)


def grid_up(mb, x0, x1, y0, y1, z, reg, nx, ny, v0=0.05, v1=0.95):
    for i in range(nx):
        for j in range(ny):
            xa, xb = x0 + (x1 - x0) * i / nx, x0 + (x1 - x0) * (i + 1) / nx
            ya, yb = y0 + (y1 - y0) * j / ny, y0 + (y1 - y0) * (j + 1) / ny
            va, vb = v0 + (v1 - v0) * j / ny, v0 + (v1 - v0) * (j + 1) / ny
            mb.quad((xa, ya, z), (xb, ya, z), (xb, yb, z), (xa, yb, z), reg, xa, va, xb, vb)


def seg_wall(put, mb, pos, a, b, z0, z1, reg, n, uoff=0.0):
    for i in range(n):
        put(mb, pos, a + (b - a) * i / n, a + (b - a) * (i + 1) / n, z0, z1, reg, uoff)


def taper_beam(mb, x, yA, yB, zA, zB, dA, dB, hw, reg="steel_white"):
    p = lambda sx, yy, zz: (x + sx * hw, yy, zz)
    ln = abs(yA - yB)
    rw = R[reg]
    if yA < yB:
        yA, yB, zA, zB, dA, dB = yB, yA, zB, zA, dB, dA
    mb.quad(p(-1, yA, zA), p(-1, yB, zB), p(1, yB, zB), p(1, yA, zA), reg, 0, 0.6, ln, 0.9)
    mb.quad(p(1, yA, zA - dA), p(1, yB, zB - dB), p(-1, yB, zB - dB), p(-1, yA, zA - dA), reg, 0, 0.6, ln, 0.9)
    mb.face([p(1, yB, zB - dB), p(1, yA, zA - dA), p(1, yA, zA), p(1, yB, zB)], [rw.uv(0, 0.2), rw.uv(ln, 0.2), rw.uv(ln, 0.9), rw.uv(0, 0.9)])
    mb.face([p(-1, yA, zA - dA), p(-1, yB, zB - dB), p(-1, yB, zB), p(-1, yA, zA)], [rw.uv(0, 0.2), rw.uv(ln, 0.2), rw.uv(ln, 0.9), rw.uv(0, 0.9)])
    mb.face([p(-1, yA, zA - dA), p(-1, yA, zA), p(1, yA, zA), p(1, yA, zA - dA)], [rw.uv(0, 0.2), rw.uv(0, 0.9), rw.uv(0.3, 0.9), rw.uv(0.3, 0.2)])
    mb.face([p(1, yB, zB - dB), p(1, yB, zB), p(-1, yB, zB), p(-1, yB, zB - dB)], [rw.uv(0, 0.2), rw.uv(0, 0.9), rw.uv(0.3, 0.9), rw.uv(0.3, 0.2)])


def rail(mb, p0, p1, h, lod, step=2.0, reg="steel_dark"):
    a = Vector(p0)
    b = Vector(p1)
    rr = 0.025 if lod == 0 else 0.045
    mb.tube(tuple(a + ZV * h), tuple(b + ZV * h), rr, rr, 6 if lod == 0 else 4, reg, 0.3, 0.7, along_u=R[reg].u_m is not None, us=0.05)
    n = max(1, int(round((b - a).length / (step if lod == 0 else step * 3))))
    for k in range(n + 1):
        q = a.lerp(b, k / n)
        mb.box(q.x - 0.02, q.y - 0.02, q.z, q.x + 0.02, q.y + 0.02, q.z + h, reg, skip="z-z+")


def skirt_line(mb, a, b, n, w=0.6, z=0.03, ext=(0.0, 0.0)):
    cm = getattr(mb, "cm", None)
    if cm is None:
        return
    a = Vector((a[0], a[1], 0.0))
    b = Vector((b[0], b[1], 0.0))
    n = Vector((n[0], n[1], 0.0))
    d = (b - a).normalized()
    if d.cross(n).z < 0:
        a, b, d, ext = b, a, -d, (ext[1], ext[0])
    r = R["contact"]
    p0, p1 = a, b
    p2 = b + n * w + d * ext[1] * w
    p3 = a + n * w - d * ext[0] * w
    mb.face([(p0.x, p0.y, z), (p1.x, p1.y, z), (p2.x, p2.y, 0.004), (p3.x, p3.y, 0.004)], [r.uv(0, 1), r.uv(1, 1), r.uv(1, 0), r.uv(0, 0)], cm)


def skirt_rect(mb, x0, y0, x1, y1, w=0.6, z=0.03, sides="x-x+y-y+"):
    if "y-" in sides:
        skirt_line(mb, (x0, y0), (x1, y0), (0, -1), w, z, (1.0 if "x-" in sides else 0.0, 1.0 if "x+" in sides else 0.0))
    if "y+" in sides:
        skirt_line(mb, (x0, y1), (x1, y1), (0, 1), w, z, (1.0 if "x-" in sides else 0.0, 1.0 if "x+" in sides else 0.0))
    if "x-" in sides:
        skirt_line(mb, (x0, y0), (x0, y1), (-1, 0), w, z, (1.0 if "y-" in sides else 0.0, 1.0 if "y+" in sides else 0.0))
    if "x+" in sides:
        skirt_line(mb, (x1, y0), (x1, y1), (1, 0), w, z, (1.0 if "y-" in sides else 0.0, 1.0 if "y+" in sides else 0.0))


def garage_bay():
    mb = MB(6)
    x = 0.0
    xa, xb = x + 0.15, x + G - 0.15
    rc = R["contact"]
    zf = FZ + 0.006
    def shade(a, b, c, d):
        mb.face([a, b, c, d], [rc.uv(0, 1), rc.uv(1, 1), rc.uv(1, 0), rc.uv(0, 0)], 2)
    shade((xa, GD, zf), (xa, FW, zf), (xa + 0.55, FW, zf), (xa + 0.55, GD, zf))
    shade((xb, FW, zf), (xb, GD, zf), (xb - 0.55, GD, zf), (xb - 0.55, FW, zf))
    shade((xb, GD - 0.7, zf), (xa, GD - 0.7, zf), (xa, GD - 1.3, zf), (xb, GD - 1.3, zf))
    shade((xa + 0.004, GD, FZ), (xa + 0.004, GD, CH), (xa + 0.004, GD - 0.5, CH), (xa + 0.004, GD - 0.5, FZ))
    shade((xb - 0.004, GD, CH), (xb - 0.004, GD, FZ), (xb - 0.004, GD - 0.5, FZ), (xb - 0.004, GD - 0.5, CH))
    shade((xa, GD - 0.016, CH), (xa, GD - 0.016, FZ + 1.0), (xa + 0.45, GD - 0.016, FZ + 1.0), (xa + 0.45, GD - 0.016, CH))
    shade((xb, GD - 0.016, FZ + 1.0), (xb, GD - 0.016, CH), (xb - 0.45, GD - 0.016, CH), (xb - 0.45, GD - 0.016, FZ + 1.0))
    shade((xa + 0.004, FW, CH - 0.004), (xa + 0.004, GD, CH - 0.004), (xa + 0.004, GD, CH - 0.45), (xa + 0.004, FW, CH - 0.45))
    shade((xb - 0.004, GD, CH - 0.004), (xb - 0.004, FW, CH - 0.004), (xb - 0.004, FW, CH - 0.45), (xb - 0.004, GD, CH - 0.45))
    for wx, sk in ((xa, "x-"), (xb - 0.07, "x+")):
        mb.box(wx, FW + 0.5, 2.95, wx + 0.07, GD - 0.02, 3.07, "steel_white", skip=sk + "y+")
        for dy in (2.2, 6.0):
            mb.box(wx, dy, 1.3, wx + 0.05, dy + 0.06, 2.95, "steel_white", skip=sk + "z+z-")
            mb.box(wx, dy - 0.14, 1.05, wx + 0.1, dy + 0.2, 1.4, "galv", skip=sk, fit=True)
    mb.box(xa, 6.6, 1.5, xa + 0.16, 7.1, 2.3, "steel_dark", skip="x-")
    mb.box(xa + 0.16, 6.66, 1.9, xa + 0.17, 7.04, 2.24, "satin", skip="x-", fit=True)
    for gy in (2.9, 6.7):
        gx = x + 4.75
        mb.tube((gx, gy, FZ), (gx, gy, 0.85), 0.02, 0.02, 4, "satin", 0.2, 0.8, us=0.3)
        mb.box(gx - 0.2, gy - 0.2, FZ, gx + 0.2, gy + 0.2, FZ + 0.03, "steel_dark", skip="z-")
        mb.box(gx - 0.12, gy - 0.1, 0.85, gx + 0.12, gy + 0.1, 0.89, "steel_dark")
        mb.tube((gx - 0.1, gy, 0.96), (gx + 0.16, gy, 0.96), 0.045, 0.045, 6, "red", 0.2, 0.8, us=0.3, cap0=True, cap1=True)
        mb.box(gx - 0.08, gy - 0.025, 0.89, gx - 0.03, gy + 0.025, 0.96, "steel_dark", skip="z-z+")
        mb.tube((gx + 0.16, gy, 0.96), (gx + 0.24, gy, 0.96), 0.02, 0.02, 4, "satin", 0.3, 0.7, us=0.3, cap1=True)
        mb.tube((gx - 0.1, gy, 0.96), (gx - 0.4, gy - 0.1, 1.5), 0.014, 0.014, 4, "tyre", 0.2, 0.8, us=0.2)
        mb.tube((gx - 0.4, gy - 0.1, 1.5), (x + 3.9, gy - 0.3, 2.36), 0.014, 0.014, 4, "tyre", 0.2, 0.8, us=0.2)
    for jx, jy in ((x + 2.15, 3.0), (x + 3.85, 3.0), (x + 2.15, 6.3), (x + 3.85, 6.3)):
        mb.box(jx - 0.13, jy - 0.13, FZ, jx + 0.13, jy + 0.13, FZ + 0.02, "galv", skip="z-", fit=True)
        mb.tube((jx, jy, FZ + 0.02), (jx, jy, FZ + 0.2), 0.035, 0.035, 4, "galv", 0.3, 0.7, us=0.05)
        mb.box(jx - 0.07, jy - 0.07, FZ + 0.2, jx + 0.07, jy + 0.07, FZ + 0.225, "tyre", skip="z-", fit=True)
    grid_up(mb, xa, xb, FW, GD, FZ, "floor", 6, 9)
    mb.quad((x + DX0, 0.0, FZ), (x + DX1, 0.0, FZ), (x + DX1, FW, FZ), (x + DX0, FW, FZ), "steel_dark", x + DX0, 0.2, x + DX1, 0.8)
    down(mb, xa, xb, FW, GD, CH, "garage_wall", v0=0.3, v1=0.7)
    seg_wall(wall_r, mb, xa, FW, GD, FZ, CH, "garage_wall", 9)
    seg_wall(wall_l, mb, xb, FW, GD, FZ, CH, "garage_wall", 9, uoff=3.0)
    for i in range(6):
        wall_f(mb, xa + (xb - xa) * i / 6, xa + (xb - xa) * (i + 1) / 6, GD, FZ, CH, "garage_wall", uoff=1.0)
    wall_b(mb, xa, x + DX0, FW, FZ, CH, "garage_wall")
    wall_b(mb, x + DX1, xb, FW, FZ, CH, "garage_wall")
    mb.panel((0, FW, 0), NX, -(x + DX1), -(x + DX0), DH, CH, "garage_wall", 0.3, 0.7)
    zt = 3.42
    for rx in (x + 1.7, x + 4.3):
        for dz in (0.0, 0.3):
            mb.box(rx - 0.04, 1.0, zt - dz - 0.04, rx + 0.04, GD - 1.3, zt - dz + 0.04, "steel_dark")
        k = 0
        yy = 1.0
        while yy < GD - 1.35:
            y2 = min(yy + 0.7, GD - 1.3)
            za, zb2 = (zt - 0.3, zt) if k % 2 == 0 else (zt, zt - 0.3)
            mb.tube((rx, yy, za), (rx, y2, zb2), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7, along_u=True)
            yy = y2
            k += 1
        for hy in (1.6, 4.4, 7.2):
            mb.box(rx - 0.02, hy - 0.02, zt, rx + 0.02, hy + 0.02, CH, "steel_dark", skip="z-z+")
        mb.box(rx - 0.09, 1.3, zt - 0.4, rx + 0.09, GD - 1.6, zt - 0.34, "steel_dark", skip="z-")
        down(mb, rx - 0.07, rx + 0.07, 1.35, GD - 1.65, zt - 0.405, "white_led", mat=1)
    for cy in (1.2, 4.3, 7.4):
        for dz in (0.0, 0.3):
            mb.box(x + 1.7, cy - 0.03, zt - dz - 0.03, x + 4.3, cy + 0.03, zt - dz + 0.03, "steel_dark", skip="x-x+")
    mb.box(x + 2.3, 4.2, zt - 0.4, x + 3.7, 4.4, zt - 0.34, "steel_dark", skip="z-")
    down(mb, x + 2.35, x + 3.65, 4.22, 4.38, zt - 0.405, "white_led", mat=1)
    mb.tube((x + 2.2, 2.4, zt - 0.3), (x + 2.2, 2.4, 2.25), 0.025, 0.025, 6, "steel_dark", 0.2, 0.8)
    mb.box(x + 1.75, 2.36, 1.75, x + 2.65, 2.44, 2.28, "steel_dark")
    mb.panel((0, 2.355, 0), X, x + 1.79, x + 2.61, 1.79, 2.24, "screen_b", fit=True, mat=1)
    for ry in (5.6, 2.6):
        mb.tube((x + 3.9, ry, zt - 0.3), (x + 3.9, ry, 2.6), 0.03, 0.03, 6, "orange", 0.2, 0.8, us=0.2, uoff=0.1)
        mb.tube((x + 3.9, ry, 2.6), (x + 3.9, ry, 2.5), 0.06, 0.06, 8, "steel_dark", 0.3, 0.7, cap0=True)
    mb.box(xa, GD - 0.012, FZ, xb, GD, 1.1, "steel_dark", skip="z-y+x-x+", vr=(0, 1.1))
    for k in range(3):
        cx = x + 0.45 + k * 1.3
        mb.box(cx, GD - 0.68, FZ, cx + 1.25, GD - 0.012, 0.95, "steel_dark", skip="z-y+", vr=(0, 1))
        mb.box(cx - 0.02, GD - 0.71, 0.95, cx + 1.27, GD - 0.012, 0.99, "steel_white", skip="y+")
        for dz in (0.3, 0.55, 0.8):
            mb.box(cx + 0.2, GD - 0.695, dz - 0.012, cx + 1.05, GD - 0.68, dz + 0.012, "steel_white", skip="y+")
    mb.box(x + 4.45, GD - 0.05, FZ, x + 5.55, GD - 0.012, 2.25, "steel_white", skip="z-y+", vr=(0, 2.25))
    mb.panel((0, GD - 0.055, 0), X, x + 4.55, x + 5.45, FZ, 2.15, "steel_dark", 0.1, 0.9)
    mb.box(x + 5.3, GD - 0.09, 1.0, x + 5.34, GD - 0.055, 1.14, "steel_white")
    for sx, reg in ((x + 0.65, "screen"), (x + 2.45, "screen_c")):
        mb.box(sx - 0.04, GD - 0.07, 1.42, sx + 1.64, GD - 0.012, 2.4, "steel_dark", skip="y+")
        mb.panel((0, GD - 0.075, 0), X, sx, sx + 1.6, 1.46, 2.36, reg, fit=True, mat=1)
    for ty in (3.0, 5.4):
        mb.box(xa + 0.08, ty - 0.1, FZ + 0.12, xa + 0.5, ty + 1.5, FZ + 0.18, "steel_dark")
        for cx2, cy2 in ((xa + 0.1, ty - 0.08), (xa + 0.48, ty - 0.08), (xa + 0.1, ty + 1.48), (xa + 0.48, ty + 1.48)):
            mb.tube((cx2, cy2, FZ), (cx2, cy2, 1.0), 0.015, 0.015, 4, "steel_dark", 0.2, 0.8)
        mb.tube((xa + 0.1, ty - 0.08, 1.0), (xa + 0.1, ty + 1.48, 1.0), 0.015, 0.015, 4, "steel_dark", 0.3, 0.7, along_u=True)
        mb.tube((xa + 0.5, ty + 1.48, 1.0), (xa + 0.62, ty + 1.62, 1.05), 0.015, 0.015, 4, "steel_dark", 0.3, 0.7)
        mb.tube((xa + 0.1, ty + 1.62, 1.05), (xa + 0.62, ty + 1.62, 1.05), 0.018, 0.018, 6, "galv", 0.3, 0.7, us=0.05)
        for cx2, cy2 in ((xa + 0.12, ty - 0.06), (xa + 0.46, ty - 0.06), (xa + 0.12, ty + 1.46), (xa + 0.46, ty + 1.46)):
            mb.tube((cx2 - 0.02, cy2, FZ + 0.05), (cx2 + 0.02, cy2, FZ + 0.05), 0.05, 0.05, 8, "tyre", 0.3, 0.7, cap0=True, cap1=True, us=0.1)
        for k in range(4):
            yy = ty + 0.02 + k * 0.36
            cz = FZ + 0.52
            mb.tube((xa + 0.3, yy, cz), (xa + 0.3, yy + 0.31, cz), 0.33, 0.33, 14, "tyre", 0.05, 0.95, cap0=True, cap1=True, us=0.1)
            q = "quilt_red" if ty < 4 else "quilt_blue"
            mb.tube((xa + 0.3, yy - 0.012, cz), (xa + 0.3, yy + 0.322, cz), 0.365, 0.365, 14, q, 0.0, 1.0, us=1.0 / (2 * math.pi * 0.365) * 3.0, uoff=0.0)
            mb.tube((xa + 0.3, yy - 0.03, cz), (xa + 0.3, yy - 0.012, cz), 0.25, 0.365, 14, q, 0.0, 0.5, us=0.3)
            mb.tube((xa + 0.3, yy + 0.322, cz), (xa + 0.3, yy + 0.34, cz), 0.365, 0.25, 14, q, 0.0, 0.5, us=0.3)
            mb.tube((xa + 0.3, yy - 0.012, cz), (xa + 0.3, yy - 0.002, cz), 0.19, 0.19, 10, "satin", 0.3, 0.7, cap0=True, us=0.1)
            mb.tube((xa + 0.3, yy + 0.312, cz), (xa + 0.3, yy + 0.322, cz), 0.19, 0.19, 10, "satin", 0.3, 0.7, cap1=True, us=0.1)
    dx0, dy0 = xb - 0.95, 1.2
    mb.box(dx0, dy0, 0.98, xb - 0.1, dy0 + 1.8, 1.03, "steel_white")
    mb.box(dx0 + 0.03, dy0 + 0.03, FZ, dx0 + 0.08, dy0 + 1.77, 0.98, "steel_dark", skip="z-z+")
    mb.box(xb - 0.18, dy0 + 0.03, FZ, xb - 0.13, dy0 + 1.77, 0.98, "steel_dark", skip="z-z+")
    for k, reg in enumerate(("screen_b", "screen", "screen_c")):
        ya = dy0 + 0.1 + k * 0.56
        mb.box(xb - 0.22, ya, 1.1, xb - 0.18, ya + 0.52, 1.44, "steel_dark")
        mb.panel((xb - 0.225, 0, 0), NY, -(ya + 0.5), -(ya + 0.02), 1.12, 1.42, reg, fit=True, mat=1)
        mb.box(xb - 0.21, ya + 0.24, 1.03, xb - 0.19, ya + 0.28, 1.1, "steel_dark", skip="z-z+")
    for sy in (dy0 + 0.5, dy0 + 1.3):
        mb.tube((dx0 - 0.35, sy, FZ), (dx0 - 0.35, sy, 0.62), 0.025, 0.025, 6, "satin", 0.2, 0.8, us=0.3)
        mb.tube((dx0 - 0.35, sy, 0.62), (dx0 - 0.35, sy, 0.68), 0.18, 0.18, 10, "steel_dark", 0.4, 0.6, cap1=True, cap0=True)
    for k, cy3 in enumerate((6.3, 7.25)):
        bx = xb - 0.85
        mb.box(bx, cy3, FZ + 0.1, xb - 0.2, cy3 + 0.8, 0.95, "red" if k == 0 else "steel_dark", skip="z-", fit=k == 0, vr=(0, 1))
        mb.box(bx - 0.02, cy3 - 0.02, 0.95, xb - 0.18, cy3 + 0.82, 0.99, "steel_dark")
        for dz in (0.3, 0.55, 0.8):
            mb.box(bx - 0.012, cy3 + 0.1, dz - 0.01, bx, cy3 + 0.7, dz + 0.01, "satin", skip="x+", fit=True)
        for wy in (cy3 + 0.08, cy3 + 0.72):
            mb.tube((bx + 0.08, wy - 0.02, FZ + 0.05), (bx + 0.08, wy + 0.02, FZ + 0.05), 0.05, 0.05, 8, "tyre", 0.3, 0.7, cap0=True, cap1=True, us=0.1)
            mb.tube((xb - 0.28, wy - 0.02, FZ + 0.05), (xb - 0.28, wy + 0.02, FZ + 0.05), 0.05, 0.05, 8, "tyre", 0.3, 0.7, cap0=True, cap1=True, us=0.1)
    mb.box(xa + 0.15, 7.5, FZ, xa + 0.4, 8.4, FZ + 0.13, "red", skip="z-", fit=True)
    mb.tube((xa + 0.28, 7.5, FZ + 0.1), (xa + 0.28, 6.6, FZ + 0.75), 0.018, 0.018, 6, "galv", 0.3, 0.7, us=0.05)
    mb.tube((xb - 0.12, FW + 0.35, FZ), (xb - 0.12, FW + 0.35, FZ + 0.5), 0.07, 0.07, 8, "red", 0.1, 0.9, uoff=0.1, us=0.3, cap1=True)
    mb.tube((xb - 0.12, FW + 0.35, FZ + 0.5), (xb - 0.12, FW + 0.35, FZ + 0.58), 0.022, 0.018, 6, "steel_dark", 0.4, 0.6, cap1=True)
    for rx2, ry2 in ((x + 1.7, 3.2), (x + 4.3, 6.4)):
        mb.tube((rx2 - 0.07, ry2, 3.0), (rx2 + 0.07, ry2, 3.0), 0.17, 0.17, 10, "steel_dark", 0.3, 0.7, cap0=True, cap1=True)
        mb.tube((rx2 - 0.05, ry2, 3.0), (rx2 + 0.05, ry2, 3.0), 0.176, 0.176, 10, "orange", 0.3, 0.7, us=0.1, uoff=0.1)
    for ry in (5.6, 2.6):
        mb.box(x + 3.86, ry - 0.1, 2.3, x + 3.94, ry + 0.1, 2.5, "steel_dark")
        mb.tube((x + 3.9, ry - 0.1, 2.36), (x + 3.9, ry - 0.3, 2.36), 0.022, 0.022, 6, "satin", 0.3, 0.7, us=0.1, cap1=True)
    up(mb, x + DX0 + 0.1, x + DX1 - 0.1, FW + 0.04, FW + 0.16, FZ + 0.004, "steel_dark")
    mb.box(x + 2.8, 7.6, FZ, x + 3.2, 8.3, FZ + 0.14, "red", skip="z-", fit=True)
    mb.tube((x + 3.0, 8.25, FZ + 0.1), (x + 3.0, 8.55, FZ + 0.9), 0.02, 0.02, 6, "satin", 0.3, 0.7, us=0.3)
    mb.box(xa + 0.1, 1.2, FZ, xa + 0.55, 1.75, 1.15, "steel_dark", skip="z-", vr=(0, 1))
    mb.panel((xa + 0.555, 0, 0), Y, 1.25, 1.7, 0.75, 1.1, "screen_b", fit=True, mat=1)
    for cy in (3.9, 5.0):
        mb.box(xa, cy, FZ, x + 1.4, cy + 0.14, FZ + 0.035, "steel_dark", skip="z-")
        mb.box(xa + 0.3, cy + 0.045, FZ + 0.035, x + 1.3, cy + 0.095, FZ + 0.04, "orange", skip="z-", fit=True)
    for rx in (x + 1.7, x + 4.3):
        mb.quad((rx - 0.45, 1.0, FZ + 0.003), (rx + 0.45, 1.0, FZ + 0.003), (rx + 0.45, GD - 1.4, FZ + 0.003), (rx - 0.45, GD - 1.4, FZ + 0.003), "floor_glow", 0, 0, 1, 1, 1)
        mb.uv[-1] = [R["floor_glow"].uv(0, 0), R["floor_glow"].uv(0, 1), R["floor_glow"].uv(1, 1), R["floor_glow"].uv(1, 0)]
    for wy0, wx, sgn in ((2.9, xa + 0.012, 1), (2.9, xb - 0.012, -1)):
        pts = [(wx, wy0, 1.25), (wx, wy0 + 4.6, 1.25), (wx, wy0 + 4.6, 2.65), (wx, wy0, 2.65)]
        if sgn > 0:
            pts = [pts[1], pts[0], pts[3], pts[2]]
        mb.quad(pts[0], pts[1], pts[2], pts[3], "blue", 0, 0, 1, 1)
        s2 = [(wx + sgn * 0.004, p[1], 1.9 if p[2] < 2 else 2.02) for p in pts]
        mb.quad(s2[0], s2[1], s2[2], s2[3], "steel_white", 0, 0.3, 1, 0.7)
    mb.box(xb - 0.06, 8.2, 1.3, xb - 0.012, 9.1, 1.9, "steel_dark", skip="x+")
    for k in range(4):
        hy = 8.3 + k * 0.22
        mb.box(xb - 0.16, hy, 1.5, xb - 0.06, hy + 0.14, 1.72, "tyre", skip="x+", fit=True)
        mb.box(xb - 0.12, hy + 0.03, 1.72, xb - 0.07, hy + 0.11, 1.8, "orange", skip="x+", fit=True)
    cxm, hw2 = x + 3.0, 1.05
    y0m, y1m = 2.2, 7.0
    m = lambda xa2, ya2, xb3, yb3: up(mb, xa2, xb3, ya2, yb3, FZ + 0.004, "steel_white")
    for sx in (-1, 1):
        ex = cxm + sx * hw2
        for ya2, yb3 in ((y0m, y0m + 0.8), (y1m - 0.8, y1m)):
            m(min(ex, ex - sx * 0.07), ya2, max(ex, ex - sx * 0.07), yb3)
        m(min(ex, ex - sx * 0.6), y0m, max(ex, ex - sx * 0.6), y0m + 0.07)
        m(min(ex, ex - sx * 0.6), y1m - 0.07, max(ex, ex - sx * 0.6), y1m)
    up(mb, x + DX0 + 0.3, x + DX1 - 0.3, FW + 0.25, FW + 0.37, FZ + 0.004, "red")
    for sx in (xa, xb - 0.05):
        mb.box(sx, FW + 0.6, 0.9, sx + 0.05, 2.6 if sx == xa else 1.1, 1.0, "steel_dark", skip="x-" if sx == xa else "x+")
    return mb


def bay_extras(m_b, m_e, m_c):
    return {"pit_building_bay": (garage_bay(), [m_b, m_e, m_c], None, dict(dist=1.6, samples=24, strength=0.85, floor_z=-5.0))}


def door_frame(mb, x, lod):
    mb.panel((x + DX0, 0, 0), Y, 0, FW, FZ, DH, "steel_dark", 0.2, 0.8)
    mb.panel((x + DX1, 0, 0), NY, -FW, 0, FZ, DH, "steel_dark", 0.2, 0.8)
    down(mb, x + DX0, x + DX1, 0.0, FW, DH, "steel_dark")
    if lod < 2:
        mb.box(x + DX0 - 0.16, -0.26, DH - 0.02, x + DX1 + 0.16, 0.0, DH + 0.4, "galv", skip="y+", fit=True)
        mb.box(x + DX0 - 0.18, -0.275, DH - 0.035, x + DX1 + 0.18, 0.0, DH - 0.02, "steel_dark", skip="y+z+")
    if lod == 0:
        for ex in (x + DX0 - 0.18, x + DX1 + 0.14):
            mb.box(ex, -0.275, DH - 0.02, ex + 0.04, 0.0, DH + 0.415, "steel_dark", skip="y+z-")
    if lod == 0:
        for gx, sk in ((x + DX0, "x-"), (x + DX1 - 0.07, "x+")):
            mb.box(gx, 0.05, FZ, gx + 0.07, 0.25, DH, "steel_dark", skip="z-z+" + sk, vr=(0, 1))


def door_extras(mb_mat):
    mb = MB()
    r = R["door"]
    xa, xb = DX0 - 0.04, DX1 + 0.04
    n = 31
    z0 = FZ + 0.12
    for k in range(n):
        za = z0 + (DH - z0) * k / n
        zc = z0 + (DH - z0) * (k + 1) / n
        zm = za + (zc - za) * 0.5
        zg = za + (zc - za) * 0.88
        va, vb = (k + 1) / 32.0, (k + 2) / 32.0
        vm, vg = va + (vb - va) * 0.5, va + (vb - va) * 0.88
        mb.face([(xa, 0.15, za), (xb, 0.15, za), (xb, 0.118, zm), (xa, 0.118, zm)], [r.uv(0, va), r.uv(1, va), r.uv(1, vm), r.uv(0, vm)])
        mb.face([(xa, 0.118, zm), (xb, 0.118, zm), (xb, 0.132, zg), (xa, 0.132, zg)], [r.uv(0, vm), r.uv(1, vm), r.uv(1, vg), r.uv(0, vg)])
        mb.face([(xa, 0.132, zg), (xb, 0.132, zg), (xb, 0.15, zc), (xa, 0.15, zc)], [r.uv(0, vg), r.uv(1, vg), r.uv(1, vb), r.uv(0, vb)])
    mb.box(xa, 0.1, FZ, xb, 0.2, z0, "steel_dark", skip="x-x+")
    mb.face([(xb, 0.18, z0), (xa, 0.18, z0), (xa, 0.18, DH), (xb, 0.18, DH)], [r.uv(1, 0.06), r.uv(0, 0.06), r.uv(0, 0.96), r.uv(1, 0.96)])
    mb.box(xa, 0.125, FZ - 0.02, xb, 0.175, FZ + 0.01, "tyre", skip="x-x+", fit=True)
    for hx in (DX0 + 1.2, DX1 - 1.3):
        mb.box(hx, 0.085, FZ + 0.03, hx + 0.1, 0.1, FZ + 0.09, "satin", skip="y+", fit=True)
    return {"pit_building_door": (mb, [mb_mat], None)}


def visor(mb, lod, x0, x1, y, z, depth, rise, mat, span=1, rim="steel_white"):
    """Fold the edge of a flat roof up into a continuous, swept sunshade.

    The roof still bears on straight rafters. Only its nose changes height and
    projection across a span. The underside, recessed light and upper lip share
    vertices, including where the slope reverses.
    """
    count = (24, 12, 6)[lod] * span
    rows = []
    for i in range(count + 1):
        t = i / count
        x = x0 + (x1 - x0) * t
        wave = 0.5 + 0.5 * math.cos(math.tau * t * span)
        nose = y - depth * (0.67 + 0.33 * wave)
        high = z + rise * wave
        # Cross section from the ceiling, around the tip, back to the roof.
        profile = [(y + 0.04, z - 0.36), (nose + 0.35, high - 0.40),
                   (nose + 0.11, high - 0.32), (nose + 0.08, high - 0.23),
                   (nose, high - 0.19), (nose, high + 0.12),
                   (nose + 0.17, high + 0.22), (y + 0.04, z + 0.05)]
        if lod == 2:
            profile = [profile[j] for j in (0, 1, 5, 7)]
        rows.append([(x, yy, zz) for yy, zz in profile])
    surfaces = ("steel_dark", rim, "roof") if lod == 2 else ("steel_dark", "cladding", "white_led", "steel_dark", rim, rim, "roof")
    for a, b in zip(rows, rows[1:]):
        for j, reg in enumerate(surfaces):
            lit = reg == "white_led"
            u, v = (0.05, 0.95) if lit else (a[j][0], b[j][0])
            mb.quad(a[j], b[j], b[j + 1], a[j + 1], reg, u, 0.1, v, 0.9, mat if lit else 0)
    if lod == 0 and depth > 2.0:
        # Joint covers at the soffit seams. Their positions follow the exact
        # tessellation so the strips stay against the underside of the shell.
        pitch = max(1, round(2.5 * count / (x1 - x0)))
        for row in rows[1:-1:pitch]:
            (x, ya, za), (_, yb, zb) = row[:2]
            taper_beam(mb, x, ya, yb, za + 0.04, zb + 0.04, 0.16, 0.08, 0.028, "cladding")
    for row in (rows[0], rows[-1][::-1]):
        mb.poly(row, rim, lambda p: (p[1], 0.2 + (p[2] - z + 0.4) * 0.6 / (rise + 0.62)))


def blade(mb, a, b, w, depth, reg="steel_white"):
    """Rectangular raking strut with horizontal feet."""
    x, y, z = a
    dx, dy, dz = Vector(b) - Vector(a)
    mb.push(Matrix(((1, 0, dx / dz, x), (0, 1, dy / dz, y), (0, 0, 1, z), (0, 0, 0, 1))))
    mb.box(-w / 2, -depth / 2, 0, w / 2, depth / 2, dz, reg, skip="z-z+")
    mb.pop()


def pit_front(mb, lod, n, y, z):
    # Enamelled number plates set in a dark cassette. Red reveals at each
    # garage interrupt the long white apron and mark the bay boundaries.
    for g in range(n):
        x = g * G
        mb.panel((0, y - 0.068, 0), X, x + 2.58, x + 3.42, z, z + 0.78, "garage_%d" % (g + 1), fit=True)
        if lod < 2:
            mb.box(x + 2.47, y - 0.06, z - 0.05, x + 3.53, y, z + 0.83, "steel_dark", skip="y+")
            mb.panel((0, y - 0.07, 0), X, x + 2.48, x + 2.56, z, z + 0.78, "red", fit=True)
            mb.box(x + 0.02, -0.09, FZ, x + 0.26, 0.0, DH, "steel_dark", skip="y+z-")
            mb.panel((0, -0.10, 0), X, x + 0.05, x + 0.23, 0.4, 2.7, "red", fit=True)
            # Rear numbers double as wayfinding from the hospitality walk.
            mb.panel((0, D + 1.66, 0), NX, -(x + 3.4), -(x + 2.6), 3.17, 3.91, "garage_%d" % (g + 1), fit=True)
            mb.box(x + 2.56, D + 1.49, 3.13, x + 3.44, D + 1.65, 3.95, "steel_dark")
            mb.panel((0, D + 1.66, 0), NX, -(x + 3.4), -(x + 2.6), 3.13, 3.17, "red", fit=True)
    if lod < 2:
        mb.box(0.0, y - 0.025, z + 0.16, n * G, y, z + 0.28, "red", skip="y+", fit=True)


def pit_trusses(mb, lod, n, base, tip, front):
    # Paired outriggers on a two-garage rhythm, planted on the outer edge of
    # the balcony. Each branch meets the next bay's roof beam.
    for pair in range(n // 2):
        x = (2 * pair + 1) * G
        for direction in (-1, 1):
            end = x + direction * (G - 0.22)
            blade(mb, (x + direction * 0.24, front, base), (end, front - 0.95, tip), 0.43, 0.36)
        if lod < 2:
            mb.box(x - 0.55, front - 0.28, base, x + 0.55, front + 0.28, base + 0.34, "steel_dark", skip="z-")
            mb.box(x - 0.45, front - 0.29, base + 0.12, x + 0.45, front - 0.28, base + 0.2, "red", skip="y+", fit=True)


def control_trim(mb, lod, x0, base, top, left, right, y, back):
    # Wraparound observation deck, deep corner reveals and the service core.
    visor(mb, lod, left, right, y, top, 1.45, 0.38, 1)
    for sign, x in ((-1, left), (1, right)):
        mb.box(x - 0.04, y, top - 0.37, x + 0.04, back, top + 0.04, "steel_dark")
        if lod < 2:
            mb.panel((x + sign * 0.05, 0, 0), (0, sign, 0), min(sign * y, sign * back),
                     max(sign * y, sign * back), top - 0.31, top - 0.22, "white_led", fit=True, mat=1)
    if base == CR0:
        # The tower's solid face looks directly up the start straight.
        mb.panel((x0 - 0.03, 0, 0), NY, -10.6, -1.8, 17.9, 19.0, "text_control", fit=True)
        if lod < 2:
            for k in range(22):
                yy = 0.25 + k * 0.56
                mb.box(x0 - 0.45, yy, H2, x0, yy + 0.11, 17.6, "cladding", skip="x+z-")
    if lod < 2:
        for i in range(5):
            yy = D - 3.4 + 0.65 * i
            blade(mb, (x0 + TW + 0.23, yy, 0.0), (x0 + TW + 0.50, yy - 1.8, base),
                  0.46, 0.19, "steel_dark" if i else "red")


def pit_building(lod):
    mb = MB(6 if lod == 0 else 0)
    mb.gm = 2
    if lod < 2:
        mb.cm = 4
    for g in range(N):
        x = g * G
        door_frame(mb, x, lod)
        a = x - DX0 if g else 0.0
        wall_f(mb, a, x + DX0, 0.0, 0.0, DH, "wall")
        skirt_line(mb, (a, 0.0), (x + DX0, 0.0), (0, -1), 0.45, FZ + 0.03)
        if lod == 0 and g % 4 == 0:
            mb.box(x - 0.05, -0.32, 3.7, x + 0.05, 0.0, 3.76, "steel_dark", skip="y+")
            mb.box(x - 0.07, -0.5, 3.6, x + 0.07, -0.26, 3.72, "steel_white")
    pit_front(mb, lod, N, -2.0, 4.31)
    wall_f(mb, L - DX0, L, 0.0, 0.0, DH, "wall")
    skirt_line(mb, (L - DX0, 0.0), (XT, 0.0), (0, -1), 0.45, FZ + 0.03)
    skirt_line(mb, (0.0, 0.0), (0.0, D), (-1, 0), 0.8, 0.035)
    skirt_line(mb, (XT, 0.0), (XT, D), (1, 0), 0.8, 0.035)
    skirt_line(mb, (0.0, D), (XT, D), (0, 1), 0.8, 0.035)
    mb.panel((0, 0, 0), X, 0, L, DH, H0 - 0.2, "steel_dark", 0.1, 0.9)
    mb.box(-1.0, -1.5, -0.1, XT + 1.0, 0.0, FZ, "precast", skip="z-y+", vr=(-0.5, 0.5), vtop=(0.1, 0.85))

    mb.box(0.0, -2.0, H0 - 0.2, L, -1.82, H0 + 0.4, "steel_dark")
    down(mb, 0.0, L, -1.82, 0.0, H0 - 0.18, "wall", v0=0.0, v1=0.5)
    mb.deck(0.0, L, -1.82, 1.0, H0 + 0.05, "paving", step=1.0, v0=0.1, v1=0.9)
    mb.panel((0, 0, 0), NY, 0, 1.82, H0 - 0.18, H0 + 0.05, "steel_white", 0.3, 0.7)
    mb.panel((L, -1.82, 0), Y, 0, 1.82, H0 - 0.18, H0 + 0.05, "steel_white", 0.3, 0.7)
    if lod < 2:
        down(mb, 0.3, L - 0.3, -1.7, -1.58, H0 - 0.185, "white_led", mat=1)
        mb.panel((0, -1.9, 0), X, 0.05, L - 0.05, H0 + 0.4, H0 + 1.12, "glass", 0.1, 0.5, mat=5)
        mb.panel((0, -1.89, 0), NX, -(L - 0.05), -0.05, H0 + 0.4, H0 + 1.12, "glass", 0.1, 0.5, mat=5)
        rr = 0.028 if lod == 0 else 0.05
        mb.tube((0.05, -1.895, H0 + 1.14), (L - 0.05, -1.895, H0 + 1.14), rr, rr, 6 if lod == 0 else 4, "cladding", 0.3, 0.7, along_u=True)
    glass_f(mb, 0.0, L, 1.0, H0 + 0.05, H1 - 0.4, lod)

    zb, zt = H1 - 0.4, H2
    down(mb, 0.0, L, -1.0, 1.0, zb, "wall", v0=0.0, v1=0.5)
    if lod < 2:
        for g in range(N):
            down(mb, g * G + 2.85, g * G + 3.15, 0.0, 0.3, zb - 0.006, "white_led", mat=1)
    for put_band, put_glass, args in ((band_f, glass_f, (0.0, L, -1.0)), (band_l, glass_l, (0.0, -1.0, D))):
        put_band(mb, *args, zb, zb + 0.7)
        put_glass(mb, *args, zb + 0.7, zt - 0.5, lod)
        put_band(mb, *args, zt - 0.5, zt)
    if lod < 2:
        for bz in (zt - 0.62, zt - 1.05):
            mb.box(0.0, -1.5, bz, L, -1.0, bz + 0.05, "cladding", skip="y+", vr=(0.2, 0.8))
        if lod == 0:
            for g in range(N + 1):
                bx = min(max(g * G, 0.05), L - 0.05)
                mb.box(bx - 0.03, -1.48, zt - 1.05, bx + 0.03, -1.0, zt - 0.5, "steel_dark", skip="y+z+")
    band_r(mb, L, -1.0, 0.0, zb, zt)
    wall_l(mb, 0.0, 0.0, D, 0.0, H0, "wall")
    band_l(mb, 0.0, 1.0, D, H0, H0 + 0.05 + 0.6)
    glass_l(mb, 0.0, 1.0, D, H0 + 0.65, zb, lod)
    if lod < 2:
        mb.panel((-0.03, 0, 0), NY, -9.85, -2.65, 3.3, 4.2, "text_pitlane", fit=True)
        mb.box(-0.03, 2.6, 3.25, 0.0, 9.9, 4.25, "steel_dark", skip="x-x+")
        mb.box(-0.05, 10.4, 0.0, 0.0, 11.5, 2.2, "steel_dark", skip="x+z-", vr=(0, 2.2))
        mb.panel((-0.03, 0, 0), NY, -2.3, -0.9, 0.5, 2.3, "door", fit=True)
        mb.box(-0.04, 0.82, 0.42, 0.0, 2.38, 2.38, "steel_dark", skip="x+x-")
    wall_b(mb, 0.0, L, D, 0.0, H0, "wall")
    for z0 in (H0, H1):
        z1 = H1 if z0 == H0 else H2
        mb.panel((0, D, 0), NX, -L, 0.0, z0, z0 + 1.0, "cladding", 0.02, 0.98)
        glass_b(mb, 0.0, L, D, z0 + 1.0, z1 - 0.8, lod)
        mb.panel((0, D, 0), NX, -L, 0.0, z1 - 0.8, z1, "cladding", 0.1, 0.9)
    mb.deck(0.2, L, -0.8, D - 0.2, H2 + 0.02, "roof", step=1.0)
    mb.box(0.0, -1.0, H2, L, -0.8, H2 + 0.3, "steel_white", skip="z-x+")
    mb.box(0.0, D - 0.2, H2, L, D, H2 + 0.3, "steel_white", skip="z-x+")
    mb.box(0.0, -0.8, H2, 0.2, D - 0.2, H2 + 0.3, "steel_white", skip="z-y-y+")
    for g in range(N):
        x = g * G
        if g % 5 == 2:
            mb.panel((0, D + 0.03, 0), NX, -(x + 4.5), -(x + 1.5), 0.0, 3.0, "glass", 0.05, 0.95, mat=2)
            if lod < 2:
                mb.box(x + 2.96, D + 0.03, 0.0, x + 3.04, D + 0.07, 3.0, "steel_dark", skip="y-z-")
                mb.box(x + 1.5, D + 0.03, 2.2, x + 4.5, D + 0.07, 2.28, "steel_dark", skip="y-")
                mb.box(x + 1.3, D, 2.5, x + 4.7, D + 1.5, 2.6, "steel_dark", skip="y-")
        else:
            mb.panel((0, D + 0.03, 0), NX, -(x + 4.5), -(x + 1.5), 0.0, 3.0, "door", fit=True)
        if lod < 2:
            mb.box(x + 5.25, D + 0.05, 2.46, x + 5.65, D + 0.09, 2.6, "green", skip="y-", fit=True)
            mb.box(x + 4.9, D, 2.66, x + 6.0, D + 0.8, 2.72, "steel_dark", skip="y-")
            if g % 4 == 3:
                mb.panel((0, D + 0.03, 0), NX, -(x + 1.2), -(x + 0.2), 3.6, 4.3, "door", fit=True)
                mb.box(x + 0.15, D, 3.55, x + 1.25, D + 0.05, 4.35, "steel_dark", skip="y-")
            if g % 4 == 1:
                mb.box(x + 0.5, D + 0.1, 0.0, x + 3.3, D + 1.9, 0.12, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
                hvac(mb, x + 0.8, D + 0.35, 0.27, lod, "galv")
                mb.tube((x + 1.2, D + 0.05, 1.0), (x + 1.2, D + 0.35, 1.0), 0.04, 0.04, 4, "steel_dark", 0.3, 0.7)
                mb.tube((x + 1.2, D + 0.05, 1.0), (x + 1.2, D + 0.05, 3.12), 0.04, 0.04, 4, "steel_dark", 0.3, 0.7)
            if g % 5 == 0:
                mb.box(x + 0.4, D, 3.2, x + 0.7, D + 0.07, H2, "galv", skip="y-z-z+", fit=True)
                for cz in (5.0, 7.0, 9.0, 11.0):
                    mb.box(x + 0.37, D, cz, x + 0.73, D + 0.09, cz + 0.06, "steel_dark", skip="y-")
            if g % 4 == 0:
                for cx in (x + 3.0, x + 4.3):
                    mb.box(cx, D + 0.12, 3.7, cx + 0.95, D + 0.5, 4.4, "galv", fit=True)
                    mb.panel((0, D + 0.505, 0), NX, -(cx + 0.88), -(cx + 0.07), 3.77, 4.33, "door", fit=True)
                    mb.box(cx + 0.1, D, 3.62, cx + 0.85, D + 0.5, 3.7, "steel_dark", skip="y-")
            mb.box(x + 1.3, D, 3.0, x + 4.7, D + 0.24, 3.28, "cladding", skip="y-", vr=(3.0, 4.0))
            for jx in (x + 1.38, x + 4.5):
                mb.box(jx, D, 0, jx + 0.12, D + 0.1, 3.0, "steel_dark", skip="z-y-z+", vr=(0, 1))
            mb.box(x + 5.0, D, 0, x + 5.9, D + 0.05, 2.1, "steel_dark", skip="z-y-", vr=(0, 2.1))
        if lod == 0:
            mb.box(x + 5.08, D + 0.05, 1.0, x + 5.12, D + 0.1, 1.14, "satin", fit=True)
            mb.box(x + 5.02, D + 0.05, 0.02, x + 5.88, D + 0.058, 0.3, "satin", skip="y-", fit=True)
            for tx in (x + 1.4, x + 4.53):
                mb.box(tx, D + 0.07, 0.0, tx + 0.07, D + 0.11, 3.05, "satin", skip="z-y-", fit=True)
            mb.box(x + 5.3, D + 0.02, 2.3, x + 5.6, D + 0.12, 2.38, "steel_dark")
            down(mb, x + 5.32, x + 5.58, D + 0.04, D + 0.11, 2.296, "white_led", mat=1)
        if lod < 2 and g % 2 == 0:
            mb.tube((x + 0.12, D + 0.14, 0.0), (x + 0.12, D + 0.14, H2 + 0.2), 0.11, 0.11, 8 if lod == 0 else 5, "steel_dark", 0.05, 0.95)
    if lod < 2:
        mb.box(0.0, D, 3.3, L, D + 1.6, 3.42, "steel_white", skip="y-")
        mb.box(0.3, D + 0.02, 3.12, L - 0.3, D + 0.22, 3.2, "galv", skip="y-", fit=True)
    mb.box(-0.03, -0.03, 0.0, 0.0, D + 0.03, 0.35, "steel_dark", skip="x+z-", vr=(0, 1))
    for px0, px1 in ((18.0, 44.0), (74.0, 98.0)):
        mb.box(px0, 7.0, H2 + 0.02, px1, 11.3, H2 + 2.7, "cladding", skip="z-", vtop=(0.1, 0.9))
        if lod < 2:
            k = px0 + 1.0
            while k < px1 - 3.0:
                mb.panel((0, 6.98, 0), X, k, k + 2.4, H2 + 0.5, H2 + 2.2, "door", fit=True)
                k += 4.0
    if lod < 2:
        for hx in (4.0, 9.0, 48.0, 54.0, 60.0, 66.0, 102.0, 108.0, 114.0):
            hvac(mb, hx, 8.2, H2 + 0.14, lod)
        mb.tube((2.0, 7.4, H2 + 0.25), (L - 2.0, 7.4, H2 + 0.25), 0.09, 0.09, 6 if lod == 0 else 4, "galv", 0.2, 0.8, us=0.02)

    cz0, cz1 = 14.2, 13.7
    cy0, cy1 = -4.5, 6.0
    cx0 = -3.0
    th = 0.24
    mb.slab(cx0, L, cy0, cy1, cz0, cz1, th, "roof", "wall", "steel_white", step=1.0 if lod < 2 else 10.5, vb=(0.0, 0.5))

    def under(yy):
        return cz0 + (cz1 - cz0) * (yy - cy0) / (cy1 - cy0) - th

    visor(mb, lod, cx0, L, cy0, cz0, 4.2, 2.65, 1, span=2)
    pit_trusses(mb, lod, N, H0 + 0.05, under(-2.45), -1.5)
    mb.box(cx0 - 0.1, cy1, cz1 - 0.72, L, cy1 + 0.12, cz1 + 0.06, "steel_white", skip="y-x+")
    mb.box(cx0 - 0.14, cy0, min(cz0, cz1) - 0.95, cx0, cy1, max(cz0, cz1) + 0.06, "steel_dark", skip="x+y-y+", vr=(0, 1))
    for g in range(N + 1):
        cx = min(max(g * G, 0.25), L - 0.25)
        cr = [0.12, 0.14, 0.2][lod]
        mb.tube((cx, 4.6, H2 + 0.02), (cx, 4.6, under(4.6) - 0.5), cr * 0.9, cr * 0.9, [10, 6, 4][lod], "steel_white", 0.05, 0.95)
        if lod < 2:
            taper_beam(mb, cx, -1.4, cy0 + 0.15, under(-1.4), under(cy0 + 0.15), 0.55, 0.14, 0.09)
            taper_beam(mb, cx, 4.6, -1.4, under(4.6), under(-1.4), 0.55, 0.55, 0.09)
            taper_beam(mb, cx, cy1 - 0.1, 4.6, under(cy1 - 0.1), under(4.6), 0.2, 0.55, 0.09)
            if g < N:
                down(mb, cx + 2.8, cx + 3.2, -3.4, -3.0, under(-3.2) - 0.006, "white_led", mat=1)
        if lod == 0:
            mb.tube((cx, 4.6, H2 + 0.02), (cx, 4.6, H2 + 0.06), 0.22, 0.22, 10, "steel_dark", 0.4, 0.6, cap1=True)

    wall_f(mb, L, L + 1.5, 0.0, 0.0, H0 - 0.6, "wall")
    wall_f(mb, XT - 1.5, XT, 0.0, 0.0, H0 - 0.6, "wall")
    glass_f(mb, L + 1.5, XT - 1.5, 0.0, 0.0, H0 - 0.6, lod, sb=0.3)
    if lod < 2:
        mb.box(L + 1.0, -2.6, 3.3, XT - 1.0, 0.0, 3.5, "steel_dark", skip="y+")
        down(mb, L + 1.4, XT - 1.4, -2.2, -2.05, 3.295, "white_led", mat=1)
        for k in range(5):
            bx = L + 1.6 + k * 1.7
            mb.tube((bx, -3.0, FZ), (bx, -3.0, 0.95), 0.08, 0.08, 8 if lod == 0 else 5, "satin", 0.1, 0.9, cap1=True, us=0.3)
        mb.box(L + 4.0, 0.27, FZ, L + 6.0, 0.3, 2.45, "steel_dark", skip="y+z-", vr=(0, 2.45))
        mb.panel((0, 0.262, 0), X, L + 4.08, L + 4.98, FZ + 0.03, 2.38, "glass", 0.1, 0.9, mat=2)
        mb.panel((0, 0.262, 0), X, L + 5.02, L + 5.92, FZ + 0.03, 2.38, "glass", 0.1, 0.9, mat=2)
        for hx in (L + 4.9, L + 5.06):
            mb.box(hx, 0.2, 0.9, hx + 0.04, 0.26, 1.5, "satin", skip="y+", fit=True)
    wall_r(mb, XT, 0.0, D, 0.0, H0 - 0.6, "wall")
    wall_b(mb, L, XT, D, 0.0, H0 - 0.6, "wall")
    levels = [(H0 - 0.6, TOWER_Z[1])] + [(TOWER_Z[i], TOWER_Z[i + 1]) for i in range(1, len(TOWER_Z) - 1)]
    for z0, z1 in levels:
        for put_band, put_glass, args in ((band_f, glass_f, (L, XT, 0.0)), (band_r, glass_r, (XT, 0.0, D)), (band_b, glass_b, (L, XT, D))):
            put_band(mb, *args, z0, z0 + 0.9, "cladding")
            put_glass(mb, *args, z0 + 0.9, z1 - (0.04 if z1 == CR0 else 0.0), lod)
        if z0 > H0:
            mb.box(L + 0.02, -0.4, z0 - 0.02, XT + 0.4, D + 0.4, z0 + 0.24, "steel_white", vr=(z0 - 0.3, z0 + 0.7))
    wall_l(mb, L, 0.0, 1.0, H0, H1 - 0.4, "wall")
    wall_l(mb, L, 0.0, D, H2, CR0, "steel_dark")
    o = 1.0
    e = 0.6
    rx0, rx1, ry0, ry1 = L - o, XT + o, -o, D + o
    zg0, zg1 = CR0 + 0.55, CR1 - 0.45
    down(mb, rx0, rx1, ry0, ry1, CR0, "wall", v0=0.0, v1=0.5)
    for put_band, args in ((band_f, (rx0, rx1, ry0)), (band_r, (rx1, ry0, ry1)), (band_b, (rx0, rx1, ry1)), (band_l, (rx0, ry0, ry1))):
        put_band(mb, *args, CR0, zg0, "cladding")
    tx0, tx1, ty0, ty1 = rx0 - e, rx1 + e, ry0 - e, ry1 + e
    rg = R["glass"]
    corners_b = [(rx0, ry0), (rx1, ry0), (rx1, ry1), (rx0, ry1)]
    corners_t = [(tx0, ty0), (tx1, ty0), (tx1, ty1), (tx0, ty1)]
    for k in range(4):
        b0, b1 = corners_b[k], corners_b[(k + 1) % 4]
        t0, t1 = corners_t[k], corners_t[(k + 1) % 4]
        ln = math.hypot(b1[0] - b0[0], b1[1] - b0[1])
        mb.face([(b0[0], b0[1], zg0), (b1[0], b1[1], zg0), (t1[0], t1[1], zg1), (t0[0], t0[1], zg1)], [rg.uv(0, 0), rg.uv(ln, 0), rg.uv(ln + e, 1), rg.uv(-e, 1)], 3)
        if lod < 2:
            mb.tube((b0[0], b0[1], zg0), (t0[0], t0[1], zg1), 0.07, 0.07, 6 if lod == 0 else 4, "steel_dark", 0.2, 0.8)
        if lod == 0:
            nfin = int(ln // 2)
            for j in range(1, nfin + 1):
                f = j * 2.0 / ln
                if f > 0.97:
                    break
                pb = (b0[0] + (b1[0] - b0[0]) * f, b0[1] + (b1[1] - b0[1]) * f, zg0)
                pt = (t0[0] + (t1[0] - t0[0]) * f, t0[1] + (t1[1] - t0[1]) * f, zg1)
                mb.tube(pb, pt, 0.035, 0.035, 4, "steel_dark", 0.2, 0.8)
    for put_band, args in ((band_f, (tx0, tx1, ty0)), (band_r, (tx1, ty0, ty1)), (band_b, (tx0, tx1, ty1)), (band_l, (tx0, ty0, ty1))):
        put_band(mb, *args, zg1, CR1, "cladding")
    mb.box(tx0 - 0.7, ty0 - 0.7, CR1, tx1 + 0.7, ty1 + 0.7, CR1 + 0.32, "steel_white", skip="z+")
    mb.deck(tx0 - 0.7, tx1 + 0.7, ty0 - 0.7, ty1 + 0.7, CR1 + 0.32, "roof", step=1.0 if lod < 2 else 16.0)
    zr = CR1 + 0.32
    control_trim(mb, lod, L, CR0, zr, tx0 - 0.7, tx1 + 0.7, ty0 - 0.7, ty1 + 0.7)
    if lod < 2:
        mb.panel((0, -0.03, 0), X, L + 0.6, L + 9.4, 18.6, 19.7, "text_control", fit=True)
        hvac(mb, L + 4, 6, zr + 0.12, lod)
        mb.box(L + 1.0, 8.5, zr, L + 4.0, 11.0, zr + 2.0, "cladding", skip="z-", vtop=(0.1, 0.9))
        for (xa, ya, xb, yb2) in ((tx0 - 0.5, ty0 - 0.5, tx1 + 0.5, ty0 - 0.5), (tx1 + 0.5, ty0 - 0.5, tx1 + 0.5, ty1 + 0.5), (tx1 + 0.5, ty1 + 0.5, tx0 - 0.5, ty1 + 0.5), (tx0 - 0.5, ty1 + 0.5, tx0 - 0.5, ty0 - 0.5)):
            rail(mb, (xa, ya, zr), (xb, yb2, zr), 1.1, lod, step=2.5)
    if lod == 0:
        for ax, ay, h in ((L + 2, 2, 6.0), (L + 8, 9, 4.0), (L + 7, 1.5, 2.5)):
            mb.tube((ax, ay, zr), (ax, ay, zr + h), 0.05, 0.02, 6, "galv", 0.1, 0.9, us=0.1)
        mb.tube((L + 6, 3.5, zr), (L + 6, 3.5, zr + 1.0), 0.05, 0.05, 6, "galv", 0.1, 0.9, us=0.1)
        mb.truss((L + 8.5, 4.0, zr), (L + 8.5, 4.0, zr + 7.0), 0.5, 0.5, 8, 0, reg="steel_white", rc=0.025, rd=0.014)
        mb.tube((L + 8.5, 4.0, zr + 7.0), (L + 8.5, 4.0, zr + 7.25), 0.12, 0.12, 8, "orange", 0.2, 0.8, cap1=True, us=0.2, uoff=0.1)
        prof = [(0.05, 0.0), (0.45, 0.12), (0.75, 0.38)]
        mb.push(trans(L + 6, 3.5, zr + 1.0) @ Matrix.Rotation(math.radians(-50), 4, "X"))
        mb.lathe((0, 0, 0), prof, 12, "steel_white", [0.3, 0.5, 0.7])
        mb.lathe((0, 0, 0.012), list(reversed(prof)), 12, "steel_white", [0.7, 0.5, 0.3])
        mb.pop()
    return mb


def pit_building_boxes():
    out = []
    for g in range(N + 1):
        a = max(g * G - DX0, 0.0)
        b = min(g * G + DX0, L)
        out.append((a, 0.0, 0.0, b, FW, H0))
        a = max(g * G - 0.15, 0.0)
        b = min(g * G + 0.15, L)
        out.append((a, FW, 0.0, b, GD - 0.7, H0))
    out.append((0.0, GD - 0.7, 0.0, L, D, H0))
    out.append((L, 0.0, 0.0, XT, D, CR0))
    return out


def seat_strip(mb, x0, x1, y, z):
    # Merge adjacent seats of the same colour in the long-distance mesh.
    yb = y + 0.70
    while x0 < x1 - 1e-5:
        finish = seat_finish(x0, y)
        end = x0 + 0.5
        while end < x1 - 1e-5 and seat_finish(end, y) == finish:
            end += 0.5
        mb.quad((x0, yb, z + 0.44), (end, yb, z + 0.44), (end, yb + 0.04, z + 0.85), (x0, yb + 0.04, z + 0.85), finish, x0, 0.5, end, 0.97)
        mb.quad((x0, y + 0.30, z + 0.44), (end, y + 0.30, z + 0.44), (end, y + 0.70, z + 0.44), (x0, y + 0.70, z + 0.44), finish, x0, 0.05, end, 0.45)
        x0 = end


VOMS = (13.85, 26.2)
VOM_ROWS = (6, 10)


def grandstand(lod):
    mb = MB(6 if lod == 0 else 0)
    mb.gm = 2
    mb.cm = 4 if lod < 2 else None
    GL, ROWS, RISE, TREAD, Z0, Y0, GDp = 40.0, 16, 0.42, 0.8, 2.0, 0.6, 18.0
    skirt_rect(mb, 0.0, 0.0, GL, GDp, 0.9, 0.035)
    top = Z0 + ROWS * RISE
    yb = Y0 + ROWS * TREAD
    yg = yb + 0.9
    bz0, bz1 = top + 0.3, 12.4
    wall_f(mb, 0, GL, 0.0, 0.0, Z0, "wall")
    mb.box(0, 0, Z0, GL, 0.2, Z0 + 1.0, "wall", skip="z-", vr=(Z0 - 0.06, Z0 + 2.2), vtop=(0.05, 0.2))
    mb.box(0.3, -0.05, Z0 + 0.08, GL - 0.3, 0.0, Z0 + 0.92, "steel_dark", skip="y+")
    if lod < 2:
        for hz in (Z0 + 1.0, Z0 + 1.1):
            mb.tube((0.0, 0.1, hz), (GL, 0.1, hz), 0.025, 0.025, 4, "galv", 0.3, 0.7, us=0.05)
    mb.panel((0, -0.056, 0), X, 0.4, GL - 0.4, Z0 + 0.14, Z0 + 0.86, "led_band", mat=3)
    if lod < 2:
        for gx in (6.0, 20.0, 34.0):
            mb.box(gx - 1.3, -0.06, 0.0, gx + 1.3, 0.0, 1.9, "steel_dark", skip="y+z-", vr=(0, 1.9))
            if lod == 0:
                for k in range(9):
                    mb.box(gx - 1.2 + k * 0.3 - 0.015, -0.09, 0.1, gx - 1.2 + k * 0.3 + 0.015, -0.06, 1.8, "galv", skip="y+", fit=True)
    mb.deck(0, GL, 0.2, Y0, Z0, "precast", step=1, v0=0.1, v1=0.5)
    blocks = [(1.2, 24), (14.5, 22), (26.8, 24)]

    def in_vom(sx, i):
        return VOM_ROWS[0] <= i < VOM_ROWS[1] and any(abs(sx + 0.25 - c) < 1.45 for c in VOMS)

    if lod < 2:
        for i in range(ROWS):
            ya = Y0 + i * TREAD
            z = Z0 + i * RISE
            mb.panel((0, ya, 0), X, 0, GL, z, z + RISE, "precast", 0.0, 0.5)
            mb.quad((0, ya, z + RISE), (GL, ya, z + RISE), (GL, ya + TREAD, z + RISE), (0, ya + TREAD, z + RISE), "precast", 0, 1.0, GL, 0.55)
    else:
        mb.quad((0, Y0, Z0 + RISE), (GL, Y0, Z0 + RISE), (GL, yb, top + RISE * 0.5), (0, yb, top + RISE * 0.5), "precast", 0, 0.1, GL, 0.5)
    for i in range(ROWS):
        ya = Y0 + i * TREAD
        zt = Z0 + (i + 1) * RISE
        k = i * 2
        for bx, n in blocks:
            if lod == 2:
                seat_strip(mb, bx, bx + n * 0.5, ya, zt)
                continue
            for s in range(n):
                if not in_vom(bx + s * 0.5, i):
                    seat(mb, bx + s * 0.5, ya, zt, 0 if lod == 0 else 2, (k * 11 + i * 17 + (k * i) % 7 + (k // 3) * 5) % 32)
                k += 1
    if lod < 2:
        vy0 = Y0 + VOM_ROWS[0] * TREAD
        vy1 = Y0 + VOM_ROWS[1] * TREAD
        vz0 = Z0 + VOM_ROWS[0] * RISE
        vz1 = vz0 + 2.5
        for c in VOMS:
            mb.box(c - 1.4, vy0 + 0.3, vz0, c + 1.4, vy1, vz1, "precast", skip="z-", vr=(vz0, vz0 + 2.5), vtop=(0.1, 0.5))
            mb.panel((0, vy0 + 0.29, 0), X, c - 1.0, c + 1.0, vz0 + 0.02, vz0 + 2.1, "steel_dark", 0.1, 0.9)
            mb.panel((0, vy0 + 0.285, 0), X, c - 0.2, c + 0.2, vz0 + 2.12, vz0 + 2.48, "garage_%d" % (VOMS.index(c) + 1), fit=True)
            rail(mb, (c - 1.4, vy0 + 0.3, vz1), (c + 1.4, vy0 + 0.3, vz1), 0.9, lod, step=1.4)
    mb.deck(0, GL, yb, yg, top, "precast", step=1, v0=0.1, v1=0.5)
    band_f(mb, 0, GL, yg, top, bz0, "cladding")
    glass_f(mb, 0, GL, yg, bz0, bz1 - 0.6, lod)
    band_f(mb, 0, GL, yg, bz1 - 0.6, bz1, "cladding")
    mb.deck(0, GL, yg, GDp, bz1, "roof", step=1.0)
    wall_b(mb, 0, GL, GDp, 0.0, 4.0, "wall")
    glass_b(mb, 0, GL, GDp, 4.0, 6.6, lod)
    mb.panel((0, GDp, 0), NX, -GL, 0, 6.6, bz0, "wall", 0.03, 0.47)
    glass_b(mb, 0, GL, GDp, bz0, bz1 - 0.6, lod)
    band_b(mb, 0, GL, GDp, bz1 - 0.6, bz1, "cladding")
    for sx in (0.0, GL):
        left = sx == 0.0
        (wall_l if left else wall_r)(mb, sx, 0.0, GDp, 0.0, Z0, "wall")
        ix = sx + (0.006 if left else -0.006)
        pts = [(ix, Y0, Z0), (ix, yb, top), (ix, GDp, top), (ix, GDp, Z0)]
        if not left:
            pts.reverse()
        mb.poly(pts, "wall", lambda p: (p[1], 0.04 + 0.44 * (p[2] - Z0) / (top - Z0)))
        (band_l if left else band_r)(mb, sx, yg, GDp, top, bz0, "cladding")
        (glass_l if left else glass_r)(mb, sx, yg, GDp, bz0, bz1 - 0.6, lod)
        (band_l if left else band_r)(mb, sx, yg, GDp, bz1 - 0.6, bz1, "cladding")
        if lod < 2:
            for i in range(ROWS):
                ya = Y0 + i * TREAD
                z = Z0 + i * RISE
                tri = [(sx, ya, z), (sx, ya, z + RISE), (sx, ya + TREAD, z + RISE)]
                if not left:
                    tri.reverse()
                mb.poly(tri, "precast", lambda p: (p[1], 0.3))
    cols = [0.4, 8.2, 16.1, 23.9, 31.8, 39.6]
    yA, yB = GDp + 0.6, 2.6
    zA, zB = 14.5, 15.53
    dA, dB = 1.8, 0.3
    slope = (zA - zB) / (yA - yB)
    mast = zA + 3.4
    for cx in cols:
        mb.box(cx - 0.22, GDp, 0, cx + 0.22, GDp + 0.57, mast, "steel_white", skip="z-y-" if lod else "z-")
        taper_beam(mb, cx, yA, yB, zA, zB, dA, dB, 0.15)
        if lod < 2:
            ty = yB + 4.5
            mb.tube((cx, GDp + 0.28, mast - 0.15), (cx, ty, zB + (ty - yB) * slope + 0.3), 0.045 if lod == 0 else 0.07, 0.045 if lod == 0 else 0.07, 6 if lod == 0 else 4, "galv", 0.2, 0.8, us=0.1)
            mb.tube((cx, GDp + 0.28, mast - 0.15), (cx, GDp + 3.0, 0.4), 0.045 if lod == 0 else 0.07, 0.045 if lod == 0 else 0.07, 6 if lod == 0 else 4, "galv", 0.2, 0.8, us=0.1)
            mb.box(cx - 0.4, GDp + 2.6, 0.0, cx + 0.4, GDp + 3.4, 0.45, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
            ys = 9.0
            mb.tube((cx, yg + 0.5, bz1 + 0.05), (cx, ys, zB + (ys - yB) * slope - (dA + (dB - dA) * (yA - ys) / (yA - yB)) + 0.1), 0.09 if lod == 0 else 0.12, 0.09 if lod == 0 else 0.12, 8 if lod == 0 else 4, "steel_white", 0.05, 0.95)
        if lod == 0:
            mb.box(cx - 0.3, GDp - 0.02, 0.0, cx + 0.3, GDp + 0.65, 0.06, "steel_dark", skip="z-")
    mb.box(-0.3, yg + 0.25, bz1 + 0.02, GL + 0.3, yg + 0.75, bz1 + 0.75, "steel_white", skip="z-", vr=(bz1, bz1 + 1.0))
    rt = 0.42
    mb.slab(-0.6, GL + 0.6, yB - 0.2, yA + 0.4, zB + rt + 0.02 - 0.2 * slope, zA + rt + 0.02 + 0.4 * slope, rt, "roof", "roof", "steel_white", step=1.0 if lod < 2 else 22.0, vb=(0.0, 1.0))
    visor(mb, lod, -0.6, GL + 0.6, yB - 0.2, zB + rt, 2.55, 1.7, 3)
    mb.box(-0.6, yA + 0.4, zA + 0.4 * slope - 0.12, GL + 0.6, yA + 0.62, zA + 0.4 * slope + 0.16, "galv", skip="y-", fit=True)
    if lod < 2:
        for k in range(6):
            yy = yB + 1.0 + k * 2.9
            zz = zB + (yy - yB) * slope
            mb.box(-0.4, yy - 0.09, zz - 0.42, GL + 0.4, yy + 0.09, zz + 0.0, "cladding", skip="z+", vr=(zz - 0.5, zz + 0.5))
        rail(mb, (0.02, 0.1, Z0 + 1.0), (GL - 0.02, 0.1, Z0 + 1.0), 0.25, lod, step=2.0)
        mb.tube((0, yg - 0.12, top + 1.05), (GL, yg - 0.12, top + 1.05), 0.025, 0.025, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7, along_u=True)
        for ax in (0.6, 13.85, 26.2, 39.4):
            segs = [(0, ROWS)] if ax not in VOMS else [(0, VOM_ROWS[0]), (VOM_ROWS[1], ROWS)]
            for i0, i1 in segs:
                ya2, yb3 = Y0 + 0.4 + i0 * TREAD, min(Y0 + 0.4 + i1 * TREAD, yb - 0.4)
                za2 = Z0 + RISE + i0 * RISE
                zb3 = Z0 + RISE + (yb3 - Y0 - 0.4) * RISE / TREAD
                mb.tube((ax, ya2, za2 + 0.95), (ax, yb3, zb3 + 0.95), 0.025, 0.025, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7, along_u=True)
                n = max(1, int((i1 - i0) / (3 if lod == 0 else 5)))
                for k in range(n + 1):
                    yy = ya2 + (yb3 - ya2) * k / n
                    zz = za2 + (zb3 - za2) * k / n
                    mb.tube((ax, yy, zz - 0.05), (ax, yy, zz + 0.95), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7)
        for i in range(len(cols) - 1):
            xa, xb2 = cols[i] + 0.2, cols[i + 1] - 0.2
            if i % 2 == 1:
                mb.box(xa + 2.3, GDp, 0, xa + 5.1, GDp + 0.06, 2.4, "steel_dark", skip="z-y-", vr=(0, 2.4))
                mb.box(xa + 1.9, GDp, 2.6, xa + 5.5, GDp + 1.4, 2.76, "steel_white", skip="y-")
        for sx, sgn in ((0.0, -1), (GL, 1)):
            for k in range(7):
                ya2 = 6.0 - k * 0.6
                zt = (k + 1) * (Z0 / 7.0)
                x0, x1 = (sx - 1.4, sx) if sgn < 0 else (sx, sx + 1.4)
                mb.box(x0, ya2 - 0.6, zt - (0.29 if lod == 0 else zt), x1, ya2, zt, "precast", skip="z-", vr=(zt - 1, zt), vtop=(0.6, 1.0))
            xo = sx + sgn * 1.4
            mb.tube((xo, 6.0, 1.0), (xo, 1.8, Z0 + 1.0), 0.025, 0.025, 4, "steel_dark", 0.3, 0.7, along_u=True)
            mb.tube((xo, 1.8, Z0 + 1.0), (xo, 0.2, Z0 + 1.0), 0.025, 0.025, 4, "steel_dark", 0.3, 0.7, along_u=True)
            for yy, zz in ((6.0, 0.0), (3.9, 1.0), (1.8, Z0), (0.2, Z0)):
                mb.tube((xo, yy, zz), (xo, yy, zz + 1.0), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7)
            x0, x1 = (sx - 1.4, sx) if sgn < 0 else (sx, sx + 1.4)
            mb.box(x0, 0.2, Z0 - 0.15, x1, 1.8, Z0, "precast", vtop=(0.2, 0.6))
        for k in range(6):
            fx = 3.5 + k * 6.6
            zz = zB + 1.2 * slope - dB - 0.06
            for yl in (yB + 1.6, yB + 7.5):
                zl = zz + (yl - yB - 1.0) * slope - (0.75 if yl > yB + 2 else 0.1)
                mb.box(fx - 0.62, yl, zl - 0.07, fx + 0.62, yl + 0.5, zl, "steel_white", skip="z+")
                down(mb, fx - 0.56, fx + 0.56, yl + 0.05, yl + 0.45, zl - 0.075, "flood_led", mat=1)
    return mb


def floodlight(lod):
    mb = MB(6 if lod == 0 else 0)
    n = [12, 8, 6][lod]
    mb.box(-1.3, -1.3, -0.7, 1.3, 1.3, 0.12, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
    mb.cm = 2 if lod < 2 else None
    skirt_rect(mb, -1.3, -1.3, 1.3, 1.3, 0.7, 0.1)
    segs = [(0.17, 10.5, 0.56, 0.42), (9.7, 20.5, 0.455, 0.305), (19.8, 28.4, 0.335, 0.2)]
    for i, (z0, z1, r0, r1) in enumerate(segs):
        mb.tube((0, 0, z0), (0, 0, z1), r0, r1, n, "galv", 0.05, 0.95, us=0.25, cap0=i > 0)
    if lod < 2:
        mb.tube((0, 0, 0.12), (0, 0, 0.2), 0.9, 0.9, n, "steel_dark", 0.4, 0.6, cap1=True)
        mb.box(2.2, -0.6, 0.0, 3.5, 0.3, 2.0, "cladding", skip="z-", vr=(0, 1))
        mb.box(2.15, -0.65, 2.0, 3.55, 0.35, 2.08, "steel_dark")
        mb.box(2.0, -0.8, -0.7, 3.7, 0.5, 0.1, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
        skirt_rect(mb, 2.0, -0.8, 3.7, 0.5, 0.5, 0.08)
    if lod == 0:
        for k in range(12):
            a = k * math.pi / 6
            mb.tube((0.76 * math.cos(a), 0.76 * math.sin(a), 0.2), (0.76 * math.cos(a), 0.76 * math.sin(a), 0.31), 0.05, 0.05, 6, "satin", 0.4, 0.6, cap1=True, us=0.3)
        mb.box(2.83, -0.61, 0.2, 2.87, -0.6, 1.9, "steel_dark", skip="y+")
    zc = 30.8
    hw, hh = 3.7, 2.4
    rows, colsn = 6, 10
    if lod < 2:
        for sx in (-3.72, -1.9, 1.9, 3.72):
            mb.box(sx - 0.07, 0.1, zc - hh - 0.5, sx + 0.07, 0.24, zc + hh + 0.1, "galv", fit=True)
        mb.box(-3.79, -0.05, zc - hh - 0.5, 3.79, 0.3, zc - hh - 0.36, "galv", fit=True)
        mb.box(-3.79, 0.08, zc + hh + 0.1, 3.79, 0.26, zc + hh + 0.22, "galv", fit=True)
        mb.tube((0, 0, 28.4), (0, 0, zc - hh - 0.4), 0.23, 0.2, n, "galv", 0.1, 0.9, us=0.3)
    for j in range(rows):
        z = zc - hh + 0.4 + j * 0.8
        mb.push(trans(0, 0.0, z) @ Matrix.Rotation(math.radians(10 + 3 * j), 4, "X"))
        if lod < 2:
            mb.box(-hw, 0.0, -0.05, hw, 0.1, 0.05, "galv", fit=True)
        if lod == 2:
            mb.box(-hw, -0.3, -0.27, hw, 0.0, 0.27, "steel_dark", skip="y-")
            mb.panel((0, -0.3, 0), X, -hw, hw, -0.25, 0.25, "flood_led", fit=True, mat=1)
        else:
            for i in range(colsn):
                x = -hw + 0.5 + i * (2 * hw - 1.0) / (colsn - 1) + (0.1 if j % 2 else -0.1)
                yo = -0.2 - 0.14 * (j % 2)
                hsh = (i * 37 + j * 53) % 11
                yaw = math.radians((hsh - 5) * 1.6 + (x / hw) * 7.0)
                pit = math.radians(((i * 5 + j * 3) % 7 - 3) * 1.8)
                if lod == 0:
                    mb.box(x - 0.02, yo, -0.03, x + 0.02, 0.0, 0.03, "galv", skip="y-", fit=True)
                mb.push(trans(x, yo, 0) @ Matrix.Rotation(yaw, 4, "Z") @ Matrix.Rotation(pit, 4, "X"))
                if lod == 0:
                    mb.box(-0.31, -0.07, -0.175, 0.31, 0.0, 0.175, "steel_dark", skip="y-")
                    for fx in (-0.1, 0.1):
                        mb.box(fx - 0.01, 0.0, -0.14, fx + 0.01, 0.07, 0.14, "satin", skip="y-", fit=True)
                else:
                    mb.box(-0.31, -0.07, -0.175, 0.31, 0.0, 0.175, "steel_dark", skip="y-")
                mb.panel((0, -0.07, 0), X, -0.31, 0.31, -0.175, 0.175, "flood_led", fit=True, mat=1)
                mb.pop()
        mb.pop()
    if lod == 2:
        mb.tube((0, 0, 28.4), (0, 0, zc + hh), 0.2, 0.2, 4, "galv", 0.1, 0.9, us=0.3)
    if lod < 2:
        pz = zc - hh - 0.5
        mb.box(-2.2, 0.3, pz - 0.05, 2.2, 1.5, pz, "galv", fit=True)
        for sx in (-2.2, 2.14):
            mb.box(sx, 0.3, pz - 0.16, sx + 0.06, 1.5, pz - 0.05, "galv", skip="z+", fit=True)

        for (xa, ya, xb, yb2) in ((-2.2, 1.5, 2.2, 1.5), (-2.2, 0.3, -2.2, 1.5), (2.2, 0.3, 2.2, 1.5)):
            rail(mb, (xa, ya, pz), (xb, yb2, pz), 1.1, lod, step=1.1)
        for sx in (-0.22, 0.22):
            mb.tube((sx, 0.62, 2.6), (sx, 0.62, pz), 0.03 if lod == 0 else 0.05, 0.03 if lod == 0 else 0.05, 4, "satin", 0.2, 0.8, us=0.3)
    if lod == 0:
        pz = zc - hh - 0.5
        for pzz in (10.5, 20.5):
            mb.box(-0.6, 0.5, pzz - 0.06, 0.6, 1.5, pzz, "galv", fit=True)
        for k in range(0, 34):
            z = 3.2 + k * 0.72
            ring = [(0.42 * math.sin(a), 0.62 + 0.42 - 0.42 * math.cos(a), z) for a in [math.pi * 2 * j / 8 for j in range(1, 8)]]
            mb.loft([[(p[0], p[1], p[2]), (p[0], p[1], p[2] + 0.1)] for p in ring], [j * 0.1 for j in range(7)], "satin", [0.4, 0.6], both=True)
        for a in (math.pi * 0.6, math.pi, math.pi * 1.4):
            mb.tube((0.42 * math.sin(a), 0.62 + 0.42 - 0.42 * math.cos(a), 3.2), (0.42 * math.sin(a), 0.62 + 0.42 - 0.42 * math.cos(a), pz), 0.025, 0.025, 4, "satin", 0.2, 0.8, us=0.3)
        for k in range(18):
            z = 3.0 + k * 1.5
            mb.box(-0.24, 0.3, z, 0.24, 0.62, z + 0.02, "galv", skip="y-y+", fit=True)
        for k in range(0, 60):
            z = 2.8 + k * 0.4
            mb.tube((-0.22, 0.62, z), (0.22, 0.62, z), 0.018, 0.018, 4, "satin", 0.3, 0.7, us=0.3)
    return mb


LIGHT_Y = [1.9 - 0.95 * i for i in range(5)]
LIGHT_Z = (5.48, 5.82)


def start_gantry(lod):
    mb = MB(6 if lod == 0 else 0)
    hw = SPAN / 2
    zb0, zb1 = 5.95, 7.4
    for sy in (-1, 1):
        y = sy * hw
        mb.box(-0.75, y - 0.75, 0, 0.75, y + 0.75, 0.3, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
        mb.cm = 2 if lod < 2 else None
        skirt_rect(mb, -0.75, y - 0.75, 0.75, y + 0.75, 0.45)
        mb.box(-0.3, y - 0.25, 0.34, 0.3, y + 0.25, zb1, "steel_white", skip="z-", vr=(0.3, 1.3))
        if lod < 2:
            mb.box(-0.36, y - 0.31, zb0 - 0.22, 0.36, y + 0.31, zb0 - 0.16, "galv", skip="", fit=True)
        if lod == 0:
            for bx in (-0.33, 0.33):
                for by in (-0.28, 0.0, 0.28):
                    mb.tube((bx, y + by, zb0 - 0.26), (bx, y + by, zb0 - 0.12), 0.02, 0.02, 6, "steel_dark", 0.4, 0.6, cap0=True, cap1=True)
            mb.box(0.3, y - 0.06, 1.1, 0.34, y + 0.06, zb0, "galv", skip="x-", fit=True)
        if lod < 2:
            mb.box(-0.5, y - 0.45, 0.3, 0.5, y + 0.45, 0.34, "galv", fit=True)
            for k in range(2):
                zz = 2.6 + k * 2.2
                mb.box(-0.32, y - 0.27, zz, 0.32, y + 0.27, zz + 0.05, "galv", skip="z-z+", fit=True)
        if lod == 0:
            for bx in (-0.42, 0.42):
                for by in (-0.37, 0.37):
                    mb.tube((bx, y + by, 0.34), (bx, y + by, 0.4), 0.025, 0.025, 6, "steel_dark", 0.4, 0.6, cap1=True)
    yl = hw - 0.25
    mb.truss((0, -yl, (zb0 + zb1) / 2), (0, yl, (zb0 + zb1) / 2), 1.0, zb1 - zb0 - 0.1, 14, lod, rc=0.055, rd=0.03)
    mb.box(-0.42, -yl, zb0 + 0.06, 0.42, yl, zb0 + 0.1, "steel_dark")
    mb.box(-0.56, -yl + 0.6, zb0 + 0.75, -0.52, yl - 0.6, zb1 - 0.02, "cladding", skip="x+", vr=(zb0 + 0.6, zb0 + 1.6))
    mb.box(0.52, -yl + 0.6, zb0 + 0.75, 0.56, yl - 0.6, zb1 - 0.02, "cladding", skip="x-", vr=(zb0 + 0.6, zb0 + 1.6))
    if lod < 2:
        mb.box(0.3, -yl, zb1 + 0.02, 0.5, yl, zb1 + 0.1, "steel_dark")
        zg = zb1 + 0.11
        mb.loft([[(-0.45, -yl, zg), (0.3, -yl, zg)], [(-0.45, yl, zg), (0.3, yl, zg)]], [0, 2 * yl * 3.0], "fence", [0, 2.25], mat=3, tile_v=True, both=True)
        mb.box(-0.47, -yl, zb1 + 0.05, -0.45, yl, zb1 + 0.22, "galv", skip="y-y+", fit=True)
        for k in range(8):
            cy = -yl + 0.2 + k * (2 * yl - 0.4) / 7
            mb.box(-0.47, cy - 0.03, zb1 + 0.04, 0.5, cy + 0.03, zb1 + 0.1, "galv", skip="z-", fit=True)
        mb.box(0.52, -yl + 0.5, zb0 + 0.5, 0.6, yl - 0.5, zb0 + 0.56, "galv", skip="x-", fit=True)
        mb.box(0.52, -yl + 0.5, zb0 + 0.56, 0.535, yl - 0.5, zb0 + 0.64, "galv", skip="x-z-", fit=True)
        for sy in (-1, 1):
            for cz in (zb0 + 0.02, zb1 - 0.14):
                for cx in (-0.56, 0.44):
                    mb.box(cx, sy * 4.0 - 0.18, cz, cx + 0.12, sy * 4.0 + 0.18, cz + 0.12, "galv", skip="", fit=True)
                    if lod == 0:
                        ox = cx - 0.012 if cx < 0 else cx + 0.132
                        for by in (-0.12, 0.12):
                            mb.box(min(cx, ox), sy * 4.0 + by - 0.02, cz + 0.04, max(cx, ox), sy * 4.0 + by + 0.02, cz + 0.08, "steel_dark", skip="x+" if cx < 0 else "x-")
        mb.box(0.22, -yl + 0.3, zb0 + 0.12, 0.4, yl - 0.3, zb0 + 0.2, "galv", skip="z+", fit=True)
        for by in (-2.4, -0.9, 0.9, 2.4):
            mb.box(-0.56, by - 0.05, 5.3, -0.42, by + 0.05, 6.0, "galv", skip="x-", fit=True)
        rail(mb, (0.5, -yl, zb1 + 0.04), (0.5, yl, zb1 + 0.04), 1.0, lod, step=1.5, reg="galv")
        for sy in (-1, 1):
            ya, yb2 = sorted((sy * 3.4, sy * (yl - 1.0)))
            down(mb, -0.1, 0.1, ya, yb2, zb0 - 0.03, "flood_led", mat=1)
    if lod == 0:
        y = -hw - 0.27
        for sxx in (-0.2, 0.2):
            mb.tube((sxx, y, 0.6), (sxx, y, zb1 + 1.0), 0.02, 0.02, 4, "galv", 0.2, 0.8, us=0.05)
        for k in range(24):
            mb.tube((-0.2, y, 0.9 + k * 0.3), (0.2, y, 0.9 + k * 0.3), 0.012, 0.012, 4, "galv", 0.3, 0.7)
        for k in range(7):
            z = 3.0 + k * 0.75
            ring = [(0.36 * math.sin(a), y - 0.36 + 0.36 * math.cos(a), z) for a in [math.pi * 2 * j / 8 for j in range(1, 8)]]
            mb.loft([[(p[0], p[1], p[2]), (p[0], p[1], p[2] + 0.05)] for p in ring], [j * 0.2 for j in range(7)], "steel_dark", [0.4, 0.6], both=True)
    mb.box(-0.68, -2.75, 5.15, -0.56, 2.75, 6.75, "steel_dark")
    for i, yc in enumerate(LIGHT_Y):
        if lod < 2:
            mb.box(-0.705, yc - 0.36, 5.22, -0.68, yc + 0.36, 6.68, "steel_dark", skip="x+")
        for zl in (6.16, 6.5):
            disc(mb, -0.709 if lod < 2 else -0.684, yc, zl, 0.135, [14, 8, 6][lod], "start_led", 1)
        if lod < 2:
            for zl in LIGHT_Z + (6.16, 6.5):
                ns = 14 if lod == 0 else 8
                mb.tube((-0.705, yc, zl), (-0.73, yc, zl), 0.16, 0.155, ns, "steel_dark", 0.3, 0.7)
                mb.tube((-0.73, yc, zl), (-0.712, yc, zl), 0.15, 0.138, ns, "steel_dark", 0.3, 0.7)
                na = 8 if lod == 0 else 4
                arc = [math.radians(-15 + 210 * q / na) for q in range(na + 1)]
                mb.loft([[(-0.725, yc + 0.158 * math.cos(t), zl + 0.158 * math.sin(t)), (-0.725 - 0.2 * max(0.25, math.sin(t)), yc + 0.165 * math.cos(t), zl + 0.165 * math.sin(t))] for t in arc], [q * 0.1 for q in range(na + 1)], "steel_dark", [0.3, 0.7], both=True)
    for sy in (-1, 1):
        y = sy * hw
        mb.box(-0.36, y - 0.2, 2.6, -0.3, y + 0.2, 3.5, "steel_dark", skip="x+")
        for zl in (2.85, 3.25):
            disc(mb, -0.364, y, zl, 0.12, [12, 8, 6][lod], "start_led", 1)
        if lod < 2:
            mb.box(0.3, y - 0.2, 0.5, 0.42, y + 0.2, 1.1, "galv", skip="x-", fit=True)
    x0, y0, z0, z1 = SCREEN
    mb.box(x0 + 0.005, -y0 - 0.05, z0 - 0.05, -0.2, y0 + 0.05, z1 + 0.05, "steel_dark")
    if lod < 2:
        mb.box(x0 - 0.035, -y0 - 0.09, z0 - 0.09, x0 + 0.005, y0 + 0.09, z0, "steel_dark", skip="x+")
        mb.box(x0 - 0.035, -y0 - 0.09, z1, x0 + 0.005, y0 + 0.09, z1 + 0.09, "steel_dark", skip="x+")
        for sy in (-1, 1):
            ya, yb2 = (sy * y0, sy * (y0 + 0.09)) if sy > 0 else (sy * (y0 + 0.09), sy * y0)
            mb.box(x0 - 0.035, ya, z0, x0 + 0.005, yb2, z1, "steel_dark", skip="x+z-z+")
        for y in (-1.6, 0.0, 1.6):
            mb.box(-0.38, y - 0.06, zb1 - 0.05, -0.24, y + 0.06, z0 - 0.05, "steel_dark", skip="z-z+")
            mb.tube((-0.22, y, z1 - 0.3), (0.4, y, zb1), 0.03, 0.03, 4, "galv", 0.2, 0.8, us=0.05)
    return mb


def gantry_extras(ms, mscreen):
    out = {}
    for i, yc in enumerate(LIGHT_Y):
        mb = MB()
        for z in LIGHT_Z:
            disc(mb, -0.709, yc, z, 0.135, 16, "start_led")
        out["start_light_%d" % (i + 1)] = (mb, [ms], None)
    mb = MB()
    x0, y0, z0, z1 = SCREEN
    mb.face([(x0, y0, z0), (x0, -y0, z0), (x0, -y0, z1), (x0, y0, z1)], [(0, 0), (1, 0), (1, 1), (0, 1)])
    out["start_gantry_screen"] = (mb, [mscreen], None)
    return out


MP_W, MP_D, MP_P, MP_Y = 2.6, 1.8, 1.6, 0.7


def marshal_post(lod):
    mb = MB(6 if lod == 0 else 0)
    mb.gm = 2
    mb.cm = 4 if lod < 2 else None
    W, Dp, P, y0 = MP_W, MP_D, MP_P, MP_Y
    y1 = y0 + Dp
    zt_roof = P + 2.1
    skirt_rect(mb, -0.9, 0.0, W + 2.2, y1 + 1.6, 0.45)
    mb.box(-0.5, 0.0, 0.0, W + 1.6, 0.25, 0.8, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
    mb.box(-0.5, -0.03, 0.02, W + 1.6, 0.0, 0.74, "tyre", skip="y+z-", fit=True)
    if lod < 2:
        nst = 7
        for k in range(nst):
            sx = -0.3 + k * (W + 1.7) / (nst - 1)
            mb.box(sx - 0.04, -0.04, 0.02, sx + 0.04, -0.03, 0.8, "satin", skip="y+z-", fit=True)
            mb.box(sx - 0.04, -0.04, 0.8, sx + 0.04, 0.1, 0.81, "satin", skip="z-", fit=True)
    FT = P + 2.2
    mb.loft([[(-0.5, 0.12, 0.8), (-0.5, 0.12, FT)], [(W + 1.6, 0.12, 0.8), (W + 1.6, 0.12, FT)]], [0, W + 2.1], "fence", [0, FT - 0.8], mat=1, tile_v=True)
    for k in range(4):
        px = -0.5 + k * (W + 2.1) / 3
        px = min(max(px, -0.45), W + 1.55)
        mb.box(px - 0.04, 0.14, 0.8, px + 0.04, 0.22, FT + 0.02, "galv", skip="z-", fit=True)
    mb.tube((-0.5, 0.18, FT), (W + 1.6, 0.18, FT), 0.03, 0.03, 6 if lod == 0 else 4, "galv", 0.3, 0.7, us=0.05)
    if lod < 2:
        for fx in (-0.46, W + 1.56):
            mb.tube((fx, 0.18, FT - 0.3), (fx + (0.5 if fx < 0 else -0.5), y0, zt_roof), 0.025, 0.025, 4, "galv", 0.3, 0.7, us=0.05)
    mb.box(-0.02, y0 - 0.02, 0.0, W + 0.02, y0, P - 0.14, "steel_dark", skip="y+z-z+", vr=(0, 1))
    mb.box(-0.02, y0, 0.0, 0.0, y1, P - 0.14, "steel_dark", skip="x+z-z+", vr=(0, 1))
    mb.box(-0.9, 0.25, -0.5, W + 2.2, y1 + 1.6, 0.07, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
    mb.box(-0.06, y0 - 0.06, 0.07, W + 0.06, y1 + 0.06, P - 0.14, "precast", skip="z-z+", vr=(0, 1))
    mb.box(0.0, y0, P - 0.14, W, y1, P, "steel_dark", vr=(P - 1, P), vtop=(0.2, 0.8))
    mb.deck(0.03, W - 0.03, y0 + 0.03, y1 - 0.03, P + 0.004, "floor", step=1.8, v0=0.1, v1=0.6)
    for (px, py) in ((0.04, y0 + 0.04), (W - 0.12, y0 + 0.04), (0.04, y1 - 0.12), (W - 0.12, y1 - 0.12)):
        mb.box(px, py, 0, px + 0.08, py + 0.08, P - 0.14, "galv", skip="z-z+", fit=True)
    if lod < 2:
        for dy in (y0 + 0.25, y1 - 0.25 - 0.07):
            mb.box(W - 0.075, dy, P, W + 0.005, dy + 0.07, P + 2.0, "steel_dark", skip="z-z+x-")
        mb.box(W - 0.075, y0 + 0.25, P + 2.0, W + 0.005, y1 - 0.25, P + 2.07, "steel_dark", skip="x-z+")
        mb.box(-0.5, 0.1, FT - 0.06, W + 1.6, 0.16, FT, "galv", skip="x-x+", fit=True)
    T = 0.07
    zt = P + 2.1
    zo = P + 1.05
    mb.box(0.0, y1 - T, P, W, y1, zo, "orange", skip="z-z+", fit=True)
    mb.box(0.0, y1 - T, zo, W, y1, zt, "steel_white", skip="z-", vr=(0.2, 0.8))
    mb.box(0.0, y0, P, T, y1 - T, zo, "orange", skip="z-y+z+", fit=True)
    mb.box(0.0, y0, zo, T, y0 + T, zt, "steel_white", skip="z-", vr=(0.2, 0.8))
    mb.box(0.0, y0 + T, zo, T, y1 - T, zo + 0.05, "steel_white", skip="z-y+y-", vr=(0.2, 0.8))
    mb.box(W - T, y0, P, W, y1 - T, zo, "orange", skip="z-y+", fit=True)
    mb.box(T, y0, P, W - T, y0 + T, zo, "orange", skip="z-x-x+", fit=True)
    mb.box(-0.01, y0 - 0.01, zo - 0.16, W + 0.01, y1 + 0.01, zo - 0.04, "steel_white", skip="z-z+", vr=(0.2, 0.8))
    mb.box(-0.05, y0 - 0.05, zt - 0.02, W + 0.05, y1 + 0.05, zt + 0.06, "steel_dark")
    down(mb, 0.9, W - 0.9, y0 + 0.5, y0 + 0.62, zt - 0.03, "flood_led", mat=3)
    mb.box(W - T, y0, P + 1.05, W, y0 + T, zt, "steel_dark", skip="z-", vr=(0, 1))
    mb.box(T, y0, zt - 0.06, W - T, y0 + 0.06, zt, "steel_dark", skip="x-x+")
    mb.box(-0.03, y0 - 0.05, P + 1.05, W + 0.03, y0 + 0.2, P + 1.1, "steel_dark")
    mb.slab(-0.12, W + 0.3, y0 - 0.7, y1 + 0.3, zt + 0.52, zt + 0.1, 0.1, "roof", "steel_white", "steel_white", step=1.35)
    if lod < 2:
        for k, reg in enumerate(("red", "green", "blue")):
            fx = W - 0.25 - k * 0.14
            mb.tube((fx, y0 - 0.06, P + 0.7), (fx + 0.1, y0 - 0.5, P + 1.75), 0.014, 0.014, 4, "galv", 0.3, 0.7, us=0.05)
            mb.tube((fx + 0.062, y0 - 0.33, P + 1.35), (fx + 0.1, y0 - 0.5, P + 1.75), 0.04, 0.035, 5, reg, 0.2, 0.8, us=0.3, cap1=True)
            mb.box(fx - 0.03, y0 - 0.09, P + 0.62, fx + 0.03, y0 - 0.05, P + 0.82, "steel_dark", skip="y+")
        mb.box(0.3, y1 - T - 0.14, P + 1.2, 0.75, y1 - T, P + 1.75, "steel_dark", skip="y+")
        mb.tube((0.68, y1 - T - 0.07, P + 1.75), (0.68, y1 - T - 0.07, P + 2.0), 0.008, 0.008, 3, "satin", 0.3, 0.7, us=0.3)
        mb.box(0.36, y1 - T - 0.15, P + 1.3, 0.6, y1 - T - 0.14, P + 1.5, "satin", skip="y+", fit=True)
    for rx in (0.02, W - 0.1):
        mb.box(rx, y0, zt, rx + 0.08, y0 + 0.08, zt + 0.36, "steel_white", skip="z-z+", vr=(0.2, 0.8))
    mb.tube((-0.25, y0 + 0.3, 0.0), (-0.25, y0 + 0.3, 4.5), 0.05, 0.05, 8 if lod == 0 else 4, "galv", 0.1, 0.9, us=0.1)
    mb.box(-0.3, y0 - 0.1, 3.72, -0.2, y0 + 0.7, 4.52, "steel_dark")
    mb.box(-0.5, y0 - 0.13, 4.52, 0.0, y0 + 0.73, 4.56, "tyre", fit=True)
    if lod < 2:
        for k in range(8):
            zs = P - 0.2 * (k + 1)
            xa = W + 0.26 * k
            mb.box(xa, y0 + 0.3, zs + 0.15, xa + 0.28, y0 + 1.3, zs + 0.2, "galv", fit=True)
        for yy in (y0 + 0.3, y0 + 1.3):
            mb.tube((W + 0.02, yy, P + 1.0), (W + 2.08, yy, 0.95), 0.022, 0.022, 6 if lod == 0 else 4, "galv", 0.3, 0.7, us=0.05)
            mb.tube((W + 2.06, yy, 0.0), (W + 2.06, yy, 0.95), 0.022, 0.022, 6 if lod == 0 else 4, "galv", 0.3, 0.7, us=0.05)
            mb.tube((W + 0.04, yy, P - 0.1), (W + 2.08, yy, -0.05), 0.03, 0.03, 4, "galv", 0.3, 0.7, us=0.05)
            mb.tube((W + 0.04, yy, P), (W + 0.04, yy, P + 1.0), 0.022, 0.022, 6 if lod == 0 else 4, "galv", 0.3, 0.7, us=0.05)
            mb.tube((W + 1.04, yy, P * 0.5), (W + 1.04, yy, P * 0.5 + 0.97), 0.018, 0.018, 4, "galv", 0.3, 0.7, us=0.05)
        mb.box(W + 1.4, y0 + 0.1, 0.0, W + 2.2, y1 + 1.2, 0.05, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
        mb.box(-0.3, y1, 0.0, W + 1.4, y1 + 1.2, 0.05, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
        mb.box(0.2, y1 - 0.62, P, 1.4, y1 - T, P + 0.45, "steel_dark", skip="z-y+", vr=(P, P + 1))
    if lod < 2:
        mb.box(0.35, y0 - 0.09, 0.45, 1.05, y0 - 0.06, 1.25, "steel_white", skip="y+")
        for k in range(2):
            ex = 0.55 + k * 0.3
            mb.tube((ex, y0 - 0.18, 0.52), (ex, y0 - 0.18, 1.02), 0.075, 0.075, 8 if lod == 0 else 5, "red", 0.1, 0.9, uoff=0.1, us=0.3, cap1=True)
            mb.tube((ex, y0 - 0.18, 1.02), (ex, y0 - 0.18, 1.12), 0.025, 0.02, 4, "steel_dark", 0.4, 0.6, cap1=True)
        mb.box(0.45, y0 - 0.27, 0.48, 1.0, y0 - 0.09, 0.52, "steel_dark")
    return mb


def marshal_extras(ml, m_b):
    out = {}
    for k in range(8):
        nb = MB()
        nb.box(1.85, 0.07, 1.25, 2.75, 0.11, 2.15, "steel_dark", skip="y-")
        nb.panel((0, 0.068, 0), X, 1.87, 2.73, 1.27, 2.13, "garage_%d" % (k + 1), fit=True)
        out["marshal_post_num_%d" % (k + 1)] = (nb, [m_b], None)
    mb = MB()
    ya, yb = MP_Y - 0.04, MP_Y + 0.64
    mb.quad((-0.302, yb, 3.78), (-0.302, ya, 3.78), (-0.302, ya, 4.46), (-0.302, yb, 4.46), "panel_off")
    mb.quad((-0.198, ya, 3.78), (-0.198, yb, 3.78), (-0.198, yb, 4.46), (-0.198, ya, 4.46), "panel_off")
    out["marshal_light_panel"] = (mb, [ml], None)
    return out


PW_L = 126.0
PW_PITCH = 14.0


def pit_deck(mb, x0, x1, lod, kk=0):
    zd = 0.38
    mb.box(x0, 0.34, 0.0, x1, 2.3, zd, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
    zr = 2.75
    mb.slab(x0 - 0.3, x1 + 0.3, 0.1, 2.6, zr + 0.3, zr + 0.14, 0.12, "roof", "wall", "steel_dark", step=2.5, vb=(0.02, 0.48))
    mb.box(x0 - 0.32, 0.04, zr - 0.02, x1 + 0.32, 0.1, zr + 0.36, "satin", skip="y+", fit=True)
    if lod < 2:
        mb.box(x0 - 0.3, 2.56, zr - 0.04, x1 + 0.3, 2.6, zr + 0.02, "steel_dark", skip="z+")
        mb.box(x0, 2.3, zd - 0.05, x1, 2.34, zd + 0.01, "galv", skip="y-", fit=True)
        mb.box(x0 + 0.3, 0.9, zd + 0.82, x1 - 0.3, 0.98, zd + 0.9, "galv", skip="z+", fit=True)
        mb.box(x0 + 0.2, 0.44, zd + 1.0, x1 - 0.2, 0.47, zd + 1.06, "galv", skip="y+", fit=True)
    mb.box(x0 - 0.32, 2.6, zr - 0.16, x1 + 0.32, 2.72, zr + 0.2, "galv", skip="y-", fit=True)
    pw = [0.04, 0.05, 0.09][lod]
    n = 4
    for k in range(n + 1):
        px = x0 + 0.1 + (x1 - x0 - 0.2) * k / n
        mb.box(px - pw, 0.42 - pw, zd, px + pw, 0.42 + pw, zr + 0.2, "satin", skip="z-z+", fit=True)
        mb.box(px - pw, 2.2 - pw, zd, px + pw, 2.2 + pw, zr + 0.05, "satin", skip="z-z+", fit=True)
    kreg = ("steel_dark", "satin", "garage_wall", "cladding", "steel_dark", "galv", "satin", "garage_wall", "cladding")[kk % 9]
    if lod < 2:
        mb.loft([[(x0 + 0.1, 2.2, zd), (x0 + 0.1, 2.2, zd + 1.07)], [(x1 - 0.1, 2.2, zd), (x1 - 0.1, 2.2, zd + 1.07)]], [0, x1 - x0 - 0.2], "fence", [0, 1.07], mat=1, tile_v=True, both=True)
    else:
        mb.box(x0 + 0.1, 2.18, zd, x1 - 0.1, 2.22, zd + 0.62, kreg, skip="z-", vr=(0, 1), fit=R[kreg].u_m is None)
    pitch = (1.0, 1.3, 1.0, 1.6, 1.3, 1.0, 1.6, 1.0, 1.3)[kk % 9]
    mb.box(x0 + 0.2, 0.46, zd + 0.95, x1 - 0.2, 1.0, zd + 1.0, "steel_white")
    mb.box(x0 + 0.22, 0.48, zd, x1 - 0.22, 0.52, zd + 0.95, "steel_dark", skip="z-z+y-", vr=(0, 1))
    if lod < 2:
        rail(mb, (x0 + 0.1, 2.2, zd), (x1 - 0.1, 2.2, zd), 1.07, lod, step=3.0, reg="galv")
        mb.box(x0 + 0.2, 0.46, zd + 1.1, x1 - 0.2, 0.5, zd + 1.5, "steel_dark", skip="y+")
        regs = ("screen", "screen_b", "screen_c")
        k = 0
        sx = x0 + 0.45
        while sx < x1 - 0.9:
            for j in range(2):
                xa = sx + j * 0.46
                rr = R[regs[(k + j) % 3]]
                mb.face([(xa + 0.43, 0.56, zd + 1.11), (xa, 0.56, zd + 1.11), (xa, 0.505, zd + 1.47), (xa + 0.43, 0.505, zd + 1.47)], [rr.uv(0, 0), rr.uv(1, 0), rr.uv(1, 1), rr.uv(0, 1)], 2)
            if lod == 0:
                mb.box(sx + 0.2, 0.62, zd + 1.0, sx + 0.66, 0.8, zd + 1.015, "steel_dark")
                mb.tube((sx + 0.43, 1.35, zd), (sx + 0.43, 1.35, zd + 0.7), 0.03, 0.03, 4, "satin", 0.2, 0.8, us=0.2)
                star = []
                for q in range(10):
                    rr = 0.27 if q % 2 == 0 else 0.07
                    star.append((sx + 0.43 + rr * math.cos(q * math.pi / 5), 1.35 + rr * math.sin(q * math.pi / 5), zd + 0.035))
                mb.poly(star, "steel_dark", lambda p_: (0.5, 0.5))
                mb.box(sx + 0.41, 0.5, zd + 1.0, sx + 0.45, 0.56, zd + 1.13, "satin", skip="z-z+y-", fit=True)
                mb.box(sx + 0.24, 1.17, zd + 0.7, sx + 0.62, 1.53, zd + 0.76, "steel_dark")
                mb.box(sx + 0.24, 1.49, zd + 0.76, sx + 0.62, 1.53, zd + 1.05, "steel_dark")
            if kk % 2 == 1 and k % 2 == 0:
                mb.box(sx + 0.05, 0.47, zd + 1.52, sx + 0.9, 0.5, zd + 1.92, "steel_dark", skip="y+")
                mb.panel((sx + 0.88, 0.505, 0), NX, 0, 0.8, zd + 1.55, zd + 1.89, regs[(k + 2) % 3], fit=True, mat=2)
            sx += pitch
            k += 1
        for lx in (x0 + 2.0, (x0 + x1) * 0.5, x1 - 2.0):
            down(mb, lx - 0.5, lx + 0.5, 1.2, 1.3, zr + 0.06, "white_led", mat=2)
        for ex in (x0 - 0.6, x1):
            mb.box(ex, 1.0, 0.0, ex + 0.6, 2.0, 0.19, "galv", skip="z-", fit=True)
            hx = ex + (0.04 if ex < x0 else 0.56)
            mb.tube((hx, 1.0, 0.19), (hx, 1.0, 1.1), 0.02, 0.02, 4, "galv", 0.3, 0.7, us=0.05)
            mb.tube((hx, 1.0, 1.1), (x0 + 0.05 if ex < x0 else x1 - 0.05, 1.0, zd + 0.95), 0.02, 0.02, 4, "galv", 0.3, 0.7, us=0.05)
    else:
        mb.panel((x1 - 0.3, 0.505, 0), NX, 0, x1 - x0 - 0.6, zd + 1.13, zd + 1.47, "screen", fit=True, mat=2)


def pit_wall(lod):
    mb = MB(6 if lod == 0 else 0)
    Lw = PW_L
    mb.cm = 3 if lod < 2 else None
    skirt_line(mb, (0, 0), (Lw, 0), (0, -1), 0.35, 0.03)
    skirt_line(mb, (0, 0.3), (Lw, 0.3), (0, 1), 0.3, 0.03)
    mb.panel((0, 0, 0), X, 0, Lw, 0, 1.0, "wall", 0.03, 0.47)
    mb.panel((Lw, 0.3, 0), NX, 0, Lw, 0, 1.0, "wall", 0.03, 0.47, uoff=5)
    mb.deck(0, Lw, 0, 0.3, 1.0, "steel_white", step=1, v0=0.2, v1=0.6)
    mb.panel((0, 0.3, 0), NY, 0, 0.3, 0, 1.0, "wall", 0.03, 0.47)
    mb.panel((Lw, 0, 0), Y, 0, 0.3, 0, 1.0, "wall", 0.03, 0.47)
    mb.loft([[(0, 0.03, 1.0), (0, 0.03, 3.2)], [(Lw, 0.03, 1.0), (Lw, 0.03, 3.2)]], [0, Lw], "fence", [0, 2.2], mat=1, tile_v=True)
    pw = [0.035, 0.05, 0.09][lod]
    for k in range(0, int(Lw) + 1, 3 if lod < 2 else 6):
        x = min(max(k, pw), Lw - pw)
        mb.box(x - pw, 0.05, 1.0, x + pw, 0.05 + 2 * pw, 3.22, "galv", skip="z-", fit=True)
    tr = [0.03, 0.045, 0.07][lod]
    for z in ((1.03, 3.2) if lod == 0 else (3.2,)):
        mb.tube((0, 0.05 + tr, z), (Lw, 0.05 + tr, z), tr, tr, [6, 4, 3][lod], "galv", 0.3, 0.7, us=0.05)
    for g in range(int(Lw / PW_PITCH)):
        pit_deck(mb, g * PW_PITCH + 1.0, (g + 1) * PW_PITCH - 1.0, lod, g)
    return mb


PAD_D = 47.4
HOSP = [(4.0, 3, "wall", 2.6), (35.0, 2, "steel_dark", 1.6), (67.0, 3, "cladding", 3.4), (99.0, 2, "garage_wall", 2.2)]
HW, HY0, HD = 27.0, 23.0, 12.0
TRUCKS = [(8.0, 39.5), (30.0, 39.5), (70.0, 39.5), (92.0, 39.5), (50.0, 43.2)]


def blob(mb, c, r, n=8, reg="hedge", squash=0.8, full=False):
    a0 = -math.pi / 2 if full else 0.0
    steps = 5 if full else 3
    prof = [(r * math.cos(a0 + (math.pi / 2 - a0) * k / steps), r * squash * math.sin(a0 + (math.pi / 2 - a0) * k / steps)) for k in range(steps + 1)]
    prof[-1] = (0.001, prof[-1][1])
    if full:
        prof[0] = (0.001, prof[0][1])
    mb.lathe(c, prof, n, reg, [0.1 + 0.8 * k / steps for k in range(steps + 1)])


def shrubs(mb, x0, x1, y, z, lod, seed):
    rng = random.Random(seed)
    xx = x0 + 0.35
    while xx < x1 - 0.3:
        r = rng.uniform(0.34, 0.5)
        blob(mb, (xx, y + rng.uniform(-0.08, 0.08), z), r, 8 if lod == 0 else 5, squash=rng.uniform(0.9, 1.3))
        xx += r * 1.35


def tree(mb, x, y, lod, seed):
    rng = random.Random(seed)
    h = rng.uniform(6.0, 9.5)
    lean = rng.uniform(-0.6, 0.6)
    la = rng.uniform(0, 6.28)
    pts = [(x + lean * math.cos(la) * t * t, y + lean * math.sin(la) * t * t, FZ + h * t) for t in (0.0, 0.25, 0.5, 0.75, 1.0)]
    mb.pipe(pts, 0.21, 10 if lod == 0 else 6, "bark", 0.0, 1.0)
    mb.tube((x, y, FZ), (x, y, FZ + 0.9), 0.36, 0.22, 10 if lod == 0 else 6, "bark", 0.0, 1.0, us=0.5)
    mb.box(x - 0.9, y - 0.9, FZ, x + 0.9, y + 0.9, 0.45, "steel_dark", skip="z-", vr=(0, 1))
    mb.box(x - 0.8, y - 0.8, 0.45, x + 0.8, y + 0.8, 0.47, "hedge", skip="z-", fit=True)
    tx, ty, tz = pts[-1]
    rot = rng.uniform(0, 6.28)
    spec = []
    n_out = rng.randint(16, 21) if lod == 0 else 9
    for k in range(n_out):
        spec.append((rot + 2.4 * k, rng.uniform(2.6, 4.2), rng.uniform(-0.9, 2.1), rng.uniform(1.2, 2.3), False))
    for k in range(6 if lod == 0 else 3):
        spec.append((rot + 1.05 * k, rng.uniform(2.0, 2.8), rng.uniform(2.2, 3.0), 0.9, False))
    for k in range(4 if lod == 0 else 0):
        spec.append((rot + 1.57 * k, rng.uniform(1.5, 2.0), -1.7, 0.5, True))
    ns = 5 if lod == 0 else 3
    for a, ln, up0, droop, dead in spec:
        rg = R["frond_dead" if dead else "frond_green"]
        ca, sa = math.cos(a), math.sin(a)
        rows = []
        for i in range(ns + 1):
            t = i / ns
            r = ln * (t - 0.12 * t * t) * (0.45 if dead else 1.0)
            z = tz - (0.5 if dead else 0.0) + up0 * t - (max(up0, 0.0) * 0.7 + droop) * t * t
            w = 0.28 if dead else 0.48
            c = (tx + ca * r, ty + sa * r, z)
            rows.append(((c[0] - sa * w, c[1] + ca * w, z - 0.34), c, (c[0] + sa * w, c[1] - ca * w, z - 0.34)))
        for i in range(ns):
            u0, u1 = i / ns, (i + 1) / ns
            mb.face([rows[i][0], rows[i][1], rows[i + 1][1], rows[i + 1][0]], [rg.uv(u0, 0), rg.uv(u0, 0.5), rg.uv(u1, 0.5), rg.uv(u1, 0)], 4)
            mb.face([rows[i][1], rows[i][2], rows[i + 1][2], rows[i + 1][1]], [rg.uv(u0, 0.5), rg.uv(u0, 1), rg.uv(u1, 1), rg.uv(u1, 0.5)], 4)
    blob(mb, (tx, ty, tz - 0.35), 0.33, 6, reg="bark", squash=1.5, full=True)


def umbrella(mb, x, y, z, lod):
    if lod > 0:
        return
    mb.tube((x, y, z), (x, y, z + 2.4), 0.025, 0.025, 6 if lod == 0 else 4, "satin", 0.2, 0.8, us=0.2)
    prof = [(1.5, 2.05), (0.02, 2.5)]
    mb.lathe((x, y, z), prof, 8, "steel_white", [0.3, 0.7])
    mb.lathe((x, y, z - 0.01), list(reversed(prof)), 8, "steel_white", [0.7, 0.3])
    if lod == 0:
        mb.tube((x, y, z), (x, y, z + 0.72), 0.03, 0.03, 6, "steel_dark", 0.2, 0.8)
        mb.tube((x, y, z + 0.72), (x, y, z + 0.75), 0.45, 0.45, 10, "steel_white", 0.4, 0.6, cap1=True, cap0=True)


def boulevard(mb, x0, x1, lod):
    # Mark a service lane between the garage apron and the cafe terraces.
    # Break the long paving strips into panels near the buildings so the
    # vertex AO can actually pick up the planters, fences and shutters.
    for a, b, reg in ((0.0, 4.5, "paving"), (4.5, 5.1, "precast"),
                      (5.1, 11.0, "paving"), (11.0, 11.6, "precast"),
                      (11.6, 19.5, "paving"), (19.5, 20.0, "precast"), (20.0, PAD_D, "paving")):
        cells = max(1, int((x1 - x0) / 3.0)) if lod == 0 and a in (0.0, 11.6, 20.0) else 1
        for k in range(cells):
            xa = x0 + (x1 - x0) * k / cells
            xb = x0 + (x1 - x0) * (k + 1) / cells
            mb.deck(xa, xb, a, b, FZ, reg, step=1.0 if lod < 2 else 4.0)
    if lod < 2:
        for yy in (2.4, 4.35, 11.6, 20.0, 36.4):
            up(mb, x0, x1, yy, yy + 0.14, FZ + 0.012, "steel_dark")
        for yy in (5.15, 10.82):
            up(mb, x0, x1, yy, yy + 0.08, FZ + 0.014, "steel_white")
        for k in range(int((x1 - x0) / 5.0)):
            xx = x0 + k * 5.0
            up(mb, xx + 1.0, xx + 2.2, 8.0, 8.1, FZ + 0.014, "steel_white")


def cafe(mb, x, y, lod):
    umbrella(mb, x, y, FZ, lod)
    if lod > 0:
        return
    # Three folded aluminium chairs around each parasol table.
    for i in range(3):
        angle = i * math.tau / 3 + x * 1.2
        mb.push(trans(x, y, FZ) @ Matrix.Rotation(angle, 4, "Z"))
        mb.box(-0.23, 0.54, 0.4, 0.23, 0.96, 0.44, "steel_dark")
        mb.box(-0.23, 0.93, 0.44, 0.23, 0.97, 0.83, "steel_dark", skip="z-")
        for dx in (-0.21, 0.18):
            mb.box(dx, 0.58, 0.0, dx + 0.03, 0.92, 0.4, "cladding", skip="z-z+")
        mb.pop()


def service_front(mb, lod, x0, x1, top, floors, trim, accent):
    # The back of the paddock is seen on the approach to the infield corner.
    # Short buildings have an open roof terrace. Taller suites have a sun
    # screen returning down the back to the loading doors.
    y = HY0 + HD
    if floors < 3:
        a, b = x0 + 1.3, x1 - 2.6
        if floors == 1:
            a += 2.5
        mb.slab(a, b, y - 5.7, y + 0.8, top + 2.73, top + 3.92, 0.22, "roof", trim, trim, step=6.5)
        for x in (a + 1.0, b - 1.0):
            blade(mb, (x, y - 4.65, top + 0.22), (x, y - 5.1, top + 2.64), 0.19, 0.32, trim)
            blade(mb, (x, y - 0.45, top + 0.22), (x, y + 0.2, top + 3.68), 0.19, 0.32, trim)
        if lod < 2:
            mb.box(a - 0.02, y + 0.78, top + 3.48, b + 0.02, y + 0.91, top + 3.93, "steel_dark")
            mb.panel((0, y + 0.93, 0), NX, -b, -a, top + 3.51, top + 3.59, accent, fit=True)
    else:
        mb.push(trans(x1 + x0, 2 * y + 0.3, 0) @ Matrix.Rotation(math.pi, 4, "Z"))
        visor(mb, lod, x0 - 0.3, x1 + 0.3, y, top + 0.22, 1.85, 1.85, 1)
        mb.pop()
    # Exposed, inclined bracing and a return over the loading doors.
    for x in (x0 + 1.25, x1 - 5.0):
        blade(mb, (x, y + 0.2, FZ), (x + 2.6, y + 0.4, top + 0.12), 0.58, 0.65, trim)
    if lod == 2 or floors == 1:
        return
    mb.box(x0, y, 3.51, x1, y + 1.15, 3.95, "steel_dark", skip="y-")
    mb.panel((0, y + 1.16, 0), NX, -x1, -x0, 3.73, 3.9, accent, fit=True)
    for k in range(6):
        x = x1 - 8.8 + k * 0.56
        blade(mb, (x, y + 0.22, 3.94), (x + 1.4, y + 0.3, top), 0.12, 0.46, "steel_dark")
    for x in (x0 + 7.0, x1 - 9.0):
        mb.box(x - 2.0, y, FZ, x + 2.0, y + 0.12, 3.15, "steel_dark", skip="y-z-")
        mb.panel((0, y + 0.14, 0), NX, -x - 1.88, -x + 1.88, FZ, 2.99, "door", fit=True)


def pavilion_frame(mb, x0, x1, ter, top, floors, lod, number):
    # Each hospitality unit has its own livery, with a shared folded roof
    # and raked ends wrapping the balcony like a single structural frame.
    accent = ("red", "blue", "orange", "steel_white")[(number - 1) % 4]
    trim = "steel_dark" if number % 2 else "cladding"
    y = HY0 - ter
    service_front(mb, lod, x0, x1, top, floors, trim, accent)
    if floors > 1:
        visor(mb, lod, x0 - 0.3, x1 + 0.3, HY0 - 0.4, top + 0.22, ter + 0.85, 0.65, 1, rim=trim)
        for end, side in ((x0, 1), (x1, -1)):
            blade(mb, (end + side * 1.5, y + 0.3, FZ + 3.69),
                  (end + side * 0.22, y + 0.1, top + 0.32), 0.53, 0.55, trim)
            if lod < 2:
                for j in range(4):
                    yy = HY0 + 1.25 + j * 0.65
                    blade(mb, (end - side * 0.12, yy, FZ), (end - side * 0.31, yy + 2.0, top),
                          0.45, 0.14, trim if j else accent)
    if lod == 2:
        return
    # Recessed linear lights, steel fascia and matching suite numbers.
    mb.box(x0 + 0.29, y - 0.08, FZ + 3.22, x1 - 0.29, y + 0.14, FZ + 3.72, "steel_dark", skip="y+")
    mb.panel((0, y - 0.09, 0), X, x0 + 0.35, x1 - 0.35, FZ + 3.25, FZ + 3.39, accent, fit=True)
    sign = x0 + 0.5 * (x1 - x0) + 5.5
    mb.box(sign - 0.48, 15.8, FZ, sign + 0.48, 16.15, 3.2, "steel_dark", skip="z-")
    mb.panel((0, 15.785, 0), X, sign - 0.41, sign + 0.41, 2.23, 2.99, "garage_%d" % number, fit=True)
    mb.panel((0, 15.785, 0), X, sign - 0.42, sign + 0.42, 2.1, 2.18, accent, fit=True)
    for j in range(2):
        cafe(mb, x0 + 5.4 if j == 0 else x1 - 4.0, 14.2, lod)
    mid = (x0 + x1) / 2
    for j in range(7):
        yy = 5.45 + j * 0.8
        up(mb, mid - 1.5, mid + 1.5, yy, yy + 0.38, FZ + 0.018, "steel_white")
    for sx in (-1, 1):
        xx = mid + sx * 1.9
        mb.tube((xx, 11.25, FZ), (xx, 11.25, 0.87), 0.09, 0.09, 6, "steel_dark", 0.2, 0.8, cap1=True)
        mb.tube((xx, 11.25, 0.72), (xx, 11.25, 0.78), 0.094, 0.094, 6, "steel_white", 0.2, 0.8)


def hospitality(mb, x0, w, floors, reg, ter, lod, seed):
    x1, y0, y1 = x0 + w, HY0, HY0 + HD
    fh = 3.5
    top = FZ + floors * fh + 0.2
    pavilion_frame(mb, x0, x1, ter, top, floors, lod, seed)
    for put_wall, put_glass, put_band, args in ((wall_l, glass_l, band_l, (x0, y0, y1)), (wall_r, glass_r, band_r, (x1, y0, y1)), (wall_b, glass_b, band_b, (x0, x1, y1))):
        put_wall(mb, *args, 0.0, 0.25, "steel_dark")
        for f in range(floors):
            zf = FZ + f * fh
            put_band(mb, *args, max(zf, 0.25), zf + 1.0, reg)
            put_glass(mb, *args, zf + 1.0, zf + 2.9, lod)
            put_band(mb, *args, zf + 2.9, zf + fh, reg)
        put_band(mb, *args, FZ + floors * fh, top, reg)
    for xa, xb in ((x0, x0 + 0.5), (x1 - 0.5, x1)):
        z = 0.0
        while z < top - 0.01:
            band_f(mb, xa, xb, y0, z, min(z + 2.0, top), reg)
            z += 2.0
    for f in range(floors):
        zf = FZ + f * fh
        last = f == floors - 1 and floors == 3
        yf = y0 + (1.2 if f == 0 else (4.0 if last else 0.0))
        glass_f(mb, x0 + 0.5, x1 - 0.5, yf, zf + (0.0 if f == 0 else 0.25), zf + fh - 0.4, lod, sb=0.1)
        band_f(mb, x0 + 0.5, x1 - 0.5, yf, zf + fh - 0.4, zf + fh + (0.25 if f < floors - 1 else 0.2), "cladding")
        if f == 0:
            mb.panel((x0 + 0.5, 0, 0), Y, y0, yf, 0.0, fh + 0.3, reg, 0.03, 0.47)
            mb.panel((x1 - 0.5, 0, 0), NY, -yf, -y0, 0.0, fh + 0.3, reg, 0.03, 0.47)
            down(mb, x0 + 0.5, x1 - 0.5, y0, yf, zf + fh - 0.4, "wall", v0=0.0, v1=0.5)
        if last:
            mb.deck(x0 + 0.5, x1 - 0.5, y0, yf, zf + 0.25, "paving", step=1.0, v0=0.1, v1=0.9)
            mb.panel((x0 + 0.5, 0, 0), Y, y0, yf, zf + 0.25, top, reg, 0.03, 0.47)
            mb.panel((x1 - 0.5, 0, 0), NY, -yf, -y0, zf + 0.25, top, reg, 0.03, 0.47)
            if lod < 2:
                mb.panel((0, y0 + 0.02, 0), X, x0 + 0.5, x1 - 0.5, zf + 0.25, zf + 1.3, "glass", 0.1, 0.6, mat=2)
                mb.panel((0, y0 + 0.03, 0), NX, -(x1 - 0.5), -(x0 + 0.5), zf + 0.25, zf + 1.3, "glass", 0.1, 0.6, mat=2)
                for k in range(3):
                    umbrella(mb, x0 + w * (0.19 + 0.31 * k), y0 + 2.0, zf + 0.25, lod)
    zt = FZ + fh
    if floors > 1:
        mb.box(x0 + 0.3, y0 - ter, zt - 0.05, x1 - 0.3, y0, zt + 0.25, "steel_white", skip="y+")
        mb.deck(x0 + 0.3, x1 - 0.3, y0 - ter, y0, zt + 0.255, "paving", step=1.0, v0=0.1, v1=0.9)
    else:
        mb.box(x0 + 0.3, y0 - ter, zt + 0.05, x1 - 0.3, y0 - 0.4, zt + 0.25, "steel_white", skip="y+")
    if lod < 2:
        if floors > 1:
            mb.panel((0, y0 - ter + 0.05, 0), X, x0 + 0.35, x1 - 0.35, zt + 0.25, zt + 1.3, "glass", 0.1, 0.6, mat=2)
            mb.panel((0, y0 - ter + 0.06, 0), NX, -(x1 - 0.35), -(x0 + 0.35), zt + 0.25, zt + 1.3, "glass", 0.1, 0.6, mat=2)
            mb.tube((x0 + 0.35, y0 - ter + 0.055, zt + 1.32), (x1 - 0.35, y0 - ter + 0.055, zt + 1.32), 0.03, 0.03, 6 if lod == 0 else 4, "cladding", 0.3, 0.7, along_u=True)
        zs = zt - 0.05 if floors > 1 else zt + 0.05
        down(mb, x0 + 1.0, x1 - 1.0, y0 - ter * 0.55, y0 - ter * 0.55 + 0.15, zs - 0.005, "flood_led", mat=1)
        for cx in (x0 + 1.0, x0 + w * 0.33, x0 + w * 0.67, x1 - 1.0):
            mb.tube((cx, y0 - ter + 0.3, FZ), (cx, y0 - ter + 0.3, zs), 0.08, 0.08, 8 if lod == 0 else 5, "steel_white", 0.05, 0.95)
        cxm = x0 + w * (0.5 if seed % 2 else 0.3)
        mb.box(cxm - 2.4, y0 - ter - 1.8, 2.9, cxm + 2.4, y0 + 1.2, 3.08, "steel_dark")
        for xx in (cxm - 2.28, cxm + 2.28):
            mb.box(xx - 0.1, y0 - ter - 1.75, FZ, xx + 0.1, y0 - ter - 1.1, 2.91, "steel_dark", skip="z-z+")
        down(mb, cxm - 2.0, cxm + 2.0, y0 - ter - 1.0, y0 - ter - 0.88, 2.895, "flood_led", mat=1)
        mb.box(cxm - 1.0, y0 + 1.17, FZ, cxm + 1.0, y0 + 1.2, 2.4, "steel_dark", skip="y+z-", vr=(0, 2.4))
        for dx in (-0.1, 0.1):
            mb.box(cxm + dx, y0 + 1.10, 0.72, cxm + dx + 0.04, y0 + 1.17, 1.72, "cladding", skip="y+")
        for px in (x0 + 2.0, x0 + 8.0, x1 - 11.0, x1 - 5.0):
            if abs(px + 1.5 - cxm) < 4.2:
                continue
            mb.box(px, y0 - ter - 1.0, FZ, px + 3.0, y0 - ter - 0.2, 0.5, "steel_dark", skip="z-", vr=(0, 1))
            if lod == 0:
                shrubs(mb, px, px + 3.0, y0 - ter - 0.6, 0.48, lod, seed * 31 + int(px))
            else:
                mb.box(px + 0.1, y0 - ter - 0.9, 0.5, px + 2.9, y0 - ter - 0.3, 0.95, "hedge", skip="z-", fit=True)
        if floors <= 2:
            for (xa, ya, xb, yb2) in ((x0, y0 - 0.2, x1, y0 - 0.2), (x1, y0 - 0.2, x1, y1), (x1, y1, x0, y1), (x0, y1, x0, y0 - 0.2)):
                rail(mb, (xa, ya, top + 0.22), (xb, yb2, top + 0.22), 1.1, lod, step=3.0, reg="satin")
            for k in range(int((w - 6.0) / 6.3) + 1):
                umbrella(mb, x0 + 4.0 + k * 6.3, y0 + 3.0, top + 0.22, lod)
    mb.box(x0 - 0.3, y0 - 0.4, top, x1 + 0.3, y1 + 0.3, top + 0.22, "steel_white", skip="z+")
    mb.deck(x0 - 0.3, x1 + 0.3, y0 - 0.4, y1 + 0.3, top + 0.22, "roof" if floors == 3 else "paving", step=1.0 if lod < 2 else HD)
    if lod < 2:
        hvac(mb, x0 + 4.0, y1 - 2.2, top + 0.34, lod)
        hvac(mb, x0 + 9.0, y1 - 2.2, top + 0.34, lod)


def truck(mb, x0, y0, lod):
    mb.box(x0, y0, 1.15, x0 + 13.6, y0 + 2.55, 4.0, "steel_white", vr=(1.15, 2.15), vtop=(0.1, 0.9))
    mb.box(x0 + 13.9, y0 + 0.05, 0.9, x0 + 16.2, y0 + 2.5, 3.6, "steel_dark", vr=(0.9, 1.9))
    mb.box(x0 + 13.6, y0 + 0.3, 0.9, x0 + 13.9, y0 + 2.25, 1.2, "steel_dark")
    if lod < 2:
        for side, yy in ((1, y0 + 2.565), (-1, y0 - 0.015)):
            def livery(xa, xb, za, zb, reg):
                u0, u1 = (xa, xb) if side < 0 else (-xb, -xa)
                mb.panel((x0, yy, 0), (-side, 0, 0), u0, u1, za, zb, reg, fit=True)
            livery(0.0, 13.6, 1.3, 1.64, "steel_dark")
            livery(0.0, 13.6, 1.64, 1.78, "red")
            for j in range(3):
                x = x0 + 0.25 + j * 0.8
                pts = [(x, yy, 1.78), (x + 0.55, yy, 1.78), (x + 2.5, yy, 4.0), (x + 1.95, yy, 4.0)]
                mb.quad(*(pts if side < 0 else pts[::-1]), "red" if j == 2 else "steel_dark")
        mb.box(x0 + 16.2, y0 + 0.25, 2.0, x0 + 16.22, y0 + 2.3, 3.1, "glass", skip="x-", mat=2, fit=True)
        mb.box(x0 + 0.3, y0 + 0.2, 0.75, x0 + 13.4, y0 + 2.35, 1.15, "steel_dark", skip="z+")
        mb.box(x0 - 0.04, y0 + 0.05, 1.15, x0, y0 + 2.5, 1.4, "satin", skip="x+", fit=True)
        for ly in (y0 + 0.15, y0 + 2.2):
            mb.box(x0 - 0.05, ly, 0.85, x0, ly + 0.2, 1.05, "red", skip="x+", fit=True)
            mb.box(x0 + 16.2, ly, 1.0, x0 + 16.24, ly + 0.2, 1.2, "steel_white", skip="x-")
        for k in range(3):
            mb.box(x0 + 6.0, y0 - 0.3 * (k + 1), 0.0, x0 + 7.2, y0 - 0.3 * k, 1.1 - 0.28 * (k + 1), "satin", skip="z-", fit=True)
        for sy2 in (y0 - 0.02, y0 + 2.53):
            mb.box(x0 + 4.7, sy2, 0.4, x0 + 11.6, sy2 + 0.04, 1.15, "steel_white")
            for wx0, wx1 in ((0.5, 4.5), (11.7, 13.1)):
                mb.box(x0 + wx0, sy2 - 0.02, 1.02, x0 + wx1, sy2 + 0.06, 1.15, "steel_dark")
            mb.box(x0 + 13.95, sy2, 0.9, x0 + 15.2, sy2 + 0.05, 1.25, "steel_dark")
        mb.box(x0 + 14.2, y0 + 0.02, 3.6, x0 + 16.0, y0 + 2.53, 3.95, "steel_white", skip="z-")
        mb.box(x0 - 0.5, y0 + 0.1, 0.9, x0 - 0.04, y0 + 2.45, 0.98, "satin", fit=True)
        for wx in (1.2, 2.5, 3.8, 14.5, 12.4):
            for wy in (y0 + 0.02, y0 + 2.18):
                mb.tube((x0 + wx, wy, 0.52), (x0 + wx, wy + 0.35, 0.52), 0.52, 0.52, 10 if lod == 0 else 6, "tyre", 0.05, 0.95, cap0=True, cap1=True, us=0.08)
                if lod == 0:
                    mb.tube((x0 + wx, wy - 0.006, 0.52), (x0 + wx, wy + 0.356, 0.52), 0.28, 0.28, 10, "satin", 0.3, 0.7, cap0=True, cap1=True, us=0.1)
    else:
        mb.box(x0 + 0.5, y0 + 0.1, 0.0, x0 + 15.5, y0 + 2.45, 1.0, "steel_dark", skip="z-z+")


def street_light(mb, px, py, lod, arm=-1.4):
    mb.tube((px, py, FZ), (px, py, 7.0), 0.09, 0.06, 8 if lod == 0 else 5, "galv", 0.05, 0.95, us=0.3)
    mb.box(px - 0.05, min(py, py + arm), 6.95, px + 0.05, max(py, py + arm), 7.03, "galv", fit=True)
    ya, yb = sorted((py + arm - 0.5, py + arm + 0.15))
    mb.box(px - 0.14, ya, 6.92, px + 0.14, yb, 7.02, "steel_dark")
    down(mb, px - 0.11, px + 0.11, ya + 0.04, yb - 0.04, 6.915, "flood_led", mat=1)
    if lod == 0:
        mb.tube((px, py, FZ), (px, py, FZ + 0.03), 0.18, 0.18, 8, "galv", 0.4, 0.6, cap1=True, us=0.2)


def gatehouse(mb, x0, x1, lod):
    y0, y1, h = 1.0, 5.5, 3.3
    for put_wall, put_glass, put_band, args in ((wall_l, glass_l, band_l, (x0, y0, y1)), (wall_r, glass_r, band_r, (x1, y0, y1)), (wall_b, glass_b, band_b, (x0, x1, y1)), (wall_f, glass_f, band_f, (x0, x1, y0))):
        put_wall(mb, *args, 0.0, 0.25, "steel_dark")
        put_band(mb, *args, 0.25, 1.0, "cladding")
        put_glass(mb, *args, 1.0, 2.6, lod)
        put_band(mb, *args, 2.6, h, "cladding")
    mb.box(x0 - 0.5, y0 - 0.5, h, x1 + 0.5, y1 + 2.5, h + 0.2, "steel_white", skip="z+")
    mb.deck(x0 - 0.5, x1 + 0.5, y0 - 0.5, y1 + 2.5, h + 0.2, "roof", step=1.0 if lod < 2 else 8.0)
    if lod < 2:
        for k in range(3):
            ty = y1 + 0.6 + k * 0.7
            mb.box(x0 + 0.5, ty, FZ, x1 - 0.5, ty + 0.08, 1.05, "satin", skip="z-", fit=True)


def paddock(lod):
    mb = MB(6 if lod == 0 else 0)
    mb.gm = 2
    x0p, x1p = -6.0, XT + 6.0
    boulevard(mb, x0p, x1p, lod)
    for k, (x0, floors, reg, ter) in enumerate(HOSP):
        hospitality(mb, x0, HW, floors, reg, ter, lod, k + 1)
    for tx, ty in TRUCKS:
        truck(mb, tx, ty, lod)
    gatehouse(mb, x0p + 0.6, x0p + 4.6, lod)
    gatehouse(mb, x1p - 4.6, x1p - 0.6, lod)
    fy = PAD_D - 0.2
    runs = [((x0p, fy, 0), (x1p, fy, 0)), ((x0p, 8.2, 0), (x0p, fy, 0)), ((x1p, fy, 0), (x1p, 8.2, 0))]
    for a, b in runs:
        a = Vector(a)
        b = Vector(b)
        ln = (b - a).length
        mb.loft([[tuple(b + ZV * FZ), tuple(b + ZV * 2.5)], [tuple(a + ZV * FZ), tuple(a + ZV * 2.5)]], [0, ln], "fence", [0, 2.5], mat=3, tile_v=True, both=True)
        n = int(ln / (3.0 if lod < 2 else 9.0))
        for k in range(n + 1):
            q = a.lerp(b, k / n)
            mb.box(q.x - 0.035, q.y - 0.035, FZ, q.x + 0.035, q.y + 0.035, 2.55, "galv", skip="z-", fit=True)
        if lod < 2:
            mb.tube(tuple(a + ZV * 2.5), tuple(b + ZV * 2.5), 0.03, 0.03, 4, "galv", 0.3, 0.7, us=0.05)
    if lod < 2:
        for k in range(9):
            street_light(mb, 2.0 + k * 15.75, 12.1 if k % 2 else 3.0, lod, arm=-1.4 if k % 2 else 1.4)
        for k in range(5):
            street_light(mb, 6.0 + k * 29.5, 36.2, lod, arm=1.4)
        for k in range(8):
            tree(mb, 9.0 + k * 16.0, 17.6, lod, 40 + k)
        for g in range(0, N, 2):
            bx = g * G + 0.3
            for j in range(2):
                mb.box(bx + j * 0.75, 0.25, FZ, bx + j * 0.75 + 0.65, 1.0, 1.05, "green" if j == 0 else "steel_dark", skip="z-", fit=True)
                mb.box(bx + j * 0.75 - 0.02, 0.22, 1.05, bx + j * 0.75 + 0.67, 1.03, 1.12, "steel_dark")
        for g in range(1, N, 4):
            bx = g * G + 0.4
            mb.box(bx, 0.2, FZ, bx + 1.0, 0.6, 0.9, "galv", skip="z-y-", fit=True)
            mb.tube((bx + 0.5, 0.4, 0.9), (bx + 0.5, 0.4, 0.94), 0.3, 0.3, 8, "steel_dark", 0.4, 0.6, cap1=True)
        for g in range(3, N if lod == 0 else 0, 5):
            bx = g * G + 1.6
            mb.box(bx, 1.3, FZ + 0.9, bx + 2.6, 1.36, FZ + 0.96, "satin", fit=True)
            for j in range(4):
                sx = bx + 0.3 + j * 0.65
                mb.box(sx - 0.12, 1.0, FZ + 0.3, sx + 0.12, 2.3, FZ + 0.75, "red" if j % 2 else "steel_dark", fit=j % 2 == 1)
                for wy in (1.05, 2.25):
                    mb.tube((sx - 0.04, wy, FZ + 0.17), (sx + 0.04, wy, FZ + 0.17), 0.17, 0.17, 8, "tyre", 0.3, 0.7, cap0=True, cap1=True, us=0.1)
                mb.tube((sx, 1.1, FZ + 0.6), (sx, 1.0, FZ + 1.0), 0.02, 0.02, 4, "satin", 0.3, 0.7, us=0.1)
        for i in range(len(HOSP) - 1):
            cx = (HOSP[i][0] + HW + HOSP[i + 1][0]) * 0.5
            mb.box(cx - 1.2, 18.6, FZ, cx + 1.2, 19.2, 0.42, "steel_dark", skip="z-", vr=(0, 1))
            mb.box(cx - 1.3, 18.52, 0.42, cx + 1.3, 19.28, 0.48, "steel_white")
    return mb


def paddock_boxes():
    out = [(x0, HY0 - 2.4, 0.0, x0 + HW, HY0 + HD, 7.2 if f == 2 else 10.7) for x0, f, _r, _t in HOSP]
    out += [(tx, ty, 0.0, tx + 16.2, ty + 2.55, 4.0) for tx, ty in TRUCKS]
    out += [(-5.4, 1.0, 0.0, -1.4, 5.5, 3.3), (XT + 1.4, 1.0, 0.0, XT + 5.4, 5.5, 3.3)]
    return out


def plain_material(name, color, rough=0.25):
    import bpy
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (color[0], color[1], color[2], 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    mat["two_sided"] = False
    mat["alpha_clip"] = False
    mat["alpha_blend"] = False
    mat["cutoff"] = 0.5
    return mat


def gd_boxes(boxes):
    rows = []
    for x0, y0, z0, x1, y1, z1 in boxes:
        rows.append("[Vector3(%s, %s, %s), Vector3(%s, %s, %s)]" % tuple("%.4g" % v for v in (x0, z0, -y1, x1 - x0, z1 - z0, y1 - y0)))
    return "[" + ", ".join(rows) + "]"


def main(render_only=None, do_render=True):
    fam = Family("buildings")
    mB = material("env_buildings", "buildings")
    mG = material("env_glass", "buildings", rough=0.1)
    mGR = material("env_glass_room", "buildings", rough=0.1)
    mGB = material("env_glass_rail", "buildings", rough=0.1)
    mFr = material("env_frond", "frond", alpha=True, two_sided=True, normal=False, orm=False, rough=0.8, cutoff=0.35, vcol=False)
    mF = material("env_fence", "fence", alpha=True, two_sided=True, normal=False, blend=True, vcol=False)
    mE = material("env_emissive", "emissive", emission=True, normal=False, vcol=False)
    mS = material("start_light", "emissive", normal=False, vcol=False)
    mL = material("lamp_lens", "emissive", normal=False, vcol=False)
    mFl = material("env_flag", "flag", two_sided=True, orm=False, rough=0.8, vcol=False)
    mScreen = plain_material("start_gantry_screen", (0.012, 0.013, 0.016))
    mC = material("env_contact", "contact", alpha=True, two_sided=False, normal=False, orm=False, rough=1.0, blend=True, vcol=False)
    hero = dict(pivot="start end on the ground, front on local Y=0 facing -Y (toward pit lane / track), body extends to +Y", tile="single building, +X along the track")
    big = dict(dist=2.5, samples=16, strength=0.7)
    hs = SPAN / 2
    cols = {}
    cols["pit_building"] = pit_building_boxes()
    cols["pit_wall"] = [(0, 0, 0, PW_L, 0.3, 1.0)]
    cols["grandstand"] = [(0, 0, 0, 40, 18, 3.0), (0, 3.8, 0, 40, 18, 4.5), (0, 7.0, 0, 40, 18, 6.2), (0, 10.2, 0, 40, 18.6, 12.4)]
    cols["floodlight"] = [(-1.3, -1.3, 0, 1.3, 1.3, 0.12), (-0.56, -0.56, 0.12, 0.56, 0.56, 30), (2.2, -0.6, 0, 3.5, 0.3, 2.0)]
    cols["start_gantry"] = [(-0.75, -hs - 0.75, 0, 0.75, -hs + 0.75, 7.4), (-0.75, hs - 0.75, 0, 0.75, hs + 0.75, 7.4)]
    cols["marshal_post"] = [(-0.5, 0, 0, MP_W + 1.6, 0.25, 0.8), (0, MP_Y, 0, MP_W, MP_Y + MP_D, MP_P + 2.1), (MP_W, MP_Y + 0.3, 0, MP_W + 1.1, MP_Y + 1.3, 1.1), (MP_W + 1.1, MP_Y + 0.3, 0, MP_W + 2.2, MP_Y + 1.3, 0.5)]
    cols["flag_pole"] = [(-0.35, -0.35, 0, 0.35, 0.35, 0.15), (-0.06, -0.06, 0.15, 0.06, 0.06, 8.0)]
    cols["paddock"] = paddock_boxes()
    fam.add("pit_building", pit_building, [mB, mE, mG, mGR, mC, mGB], col=cols["pit_building"], info=hero, ao=big, bevel=0.025, segments=2, extras=lambda: dict(**door_extras(mB), **bay_extras(mB, mE, mC)))
    fam.add("pit_wall", pit_wall, [mB, mF, mE, mC], col=cols["pit_wall"],
            ao=dict(dist=1.0), bevel=0.015,
            info=dict(pivot="start end on the ground; -Y face of the wall (with the fence) faces the track, team stands on +Y (pit lane) side; decks are 12 m long with 2 m gaps centred on multiples of 14 m", tile="single 126 m piece"))
    fam.add("grandstand", grandstand, [mB, mL, mG, mE, mC], col=cols["grandstand"], info=hero, ao=dict(dist=1.2, samples=12, strength=0.45), bevel=0.02)
    fam.add("paddock", paddock, [mB, mL, mG, mF, mFr], col=cols["paddock"], ao=big, bevel=0.02,
            info=dict(pivot="pit_building pivot moved 12.5 m back (local Y=0 is the building's rear face); boulevard, hospitality row, truck yard and fence extend to +Y 47.4 m", tile="single piece behind pit_building"))
    fam.add("floodlight", floodlight, [mB, mL, mC], ao=dict(dist=0.8), bevel=0.012, col=cols["floodlight"],
            info=dict(pivot="pole base centre on the ground; lamp bank aims toward -Y", tile="single prop"))
    fam.add("start_gantry", start_gantry, [mB, mL, mC, mF], col=cols["start_gantry"],
            extras=lambda: gantry_extras(mS, mScreen), ao=dict(dist=0.8), bevel=0.012,
            info=dict(pivot="track centre on the ground under the beam; beam spans local Y (%.1f m between leg centres); lights and the screen face -X toward cars approaching in +X" % SPAN, tile="single prop; span set by SPAN in build_buildings.py"))
    fam.add("marshal_post", marshal_post, [mB, mF, mG, mL, mC], col=cols["marshal_post"], extras=lambda: marshal_extras(mL, mB), ao=dict(dist=1.0), bevel=0.012,
            info=dict(pivot="front-left corner on the ground; the debris fence on local Y=0 faces -Y (track); the light panel on its mast at the -X end is two-sided along X", tile="single prop"))
    fam.add("flag_pole", flag_pole, [mB], ao=dict(dist=0.5), bevel=0.01, bevel1=False, col=cols["flag_pole"], extras=lambda: flag_cloth(mFl),
            info=dict(pivot="pole base centre on the ground; flag flies toward +X", tile="single prop"))
    st = fam.stats()
    for k, v in st.items():
        print("STAT", k, v["tris"], v["dims"], v["extras"])
    for k, v in cols.items():
        print('CATALOG\t"%s": %s,' % (k, gd_boxes(v)))
    fam.export()
    if do_render:
        shots = {
            "pit_building": dict(car=(22, -7, 0), cam=(-28, -48, 9), target=(44, 4, 7), lens=28, verge=False, **{"with": [("pit_wall", (0, -16, 0)), ("paddock", (0, D, 0))]},
                                 close_cam=(3, -10, 1.8), close_target=(13, 0, 3.4), close_lens=28),
            "pit_building_rear": dict(car=(50, 17, 0), cam=(10, 62, 16), target=(60, 20, 4), lens=24, verge=False, **{"with": [("paddock", (0, D, 0))]}),
            "pit_building_garage": dict(car=(2.0, 3.0, 0.065), car_rot=math.pi / 2, cam=(3, -8, 1.7), target=(3, 6, 1.6), lens=22, verge=False),
            "pit_wall": dict(car=(9, 4.0, 0), cam=(-1.5, 8.5, 2.2), target=(12, 0.5, 1.5), lens=28,
                             close_cam=(5.4, 4.0, 1.9), close_target=(3.2, 0.6, 1.55), close_lens=35),
            "grandstand": dict(car=(10, -6, 0), cam=(-16, -30, 4), target=(20, 6, 7.5), lens=26,
                               close_cam=(3.5, -0.5, 7.5), close_target=(9, 6, 5.5), close_lens=30),
            "grandstand_rear": dict(car=(10, 24, 0), cam=(-10, 44, 5), target=(22, 14, 7), lens=26, verge=False),
            "floodlight": dict(car=(3, -4, 0), cam=(-20, -40, 1.8), target=(0, 0, 16), lens=30,
                               close_cam=(-7, -12, 24), close_target=(0, -0.5, 30.5), close_lens=40),
            "start_gantry": dict(car=(-10, 1.5, 0), cam=(-24, -4, 1.6), target=(0, 0, 4.6), lens=28,
                                 close_cam=(-7, 1.2, 3.6), close_target=(-0.6, 0, 6.6), close_lens=40),
            "marshal_post": dict(car=(4.2, -4.5, 0), cam=(-4.8, -7.2, 1.7), target=(1.5, 0.9, 1.6), lens=30,
                                 close_cam=(-1.9, 4.3, 2.4), close_target=(1.2, 1.5, 1.7), close_lens=30),
            "flag_pole": dict(car=(2.5, -3.5, 0), cam=(-6, -15, 1.7), target=(1.0, 0, 4.2), lens=30),
        }
        render_family(fam, shots, render_only)
    fam.save()


if __name__ == "__main__":
    main(do_render=os.environ.get("ENV_RENDER", "1") != "0", render_only=(os.environ.get("ENV_ONLY") or "").split(",") if os.environ.get("ENV_ONLY") else None)
