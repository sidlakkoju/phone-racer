import os
import sys
import math

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib
import envlib
importlib.reload(envlib)
from envlib import MB, Family, material, render_family, trans
from atlas_layout import R
from mathutils import Matrix

X = (1, 0, 0)
NX = (-1, 0, 0)
Y = (0, 1, 0)
NY = (0, -1, 0)
SPAN = 16.0
FLOOR = [(1.1, "cladding", 0.0, 0.55), (2.5, "glass", 0.0, 1.0)]


def bands(mb, o, d, a, b, z0, spec, uoff=0.0):
    z = z0
    for h, reg, v0, v1 in spec:
        mb.panel(o, d, a, b, z, z + h, reg, v0, v1, uoff)
        z += h
    return z


def garage_interior(mb, x, lod):
    xa, xb, ya, yb, zc = x + 0.3, x + 5.7, 0.25, 7.5, 4.2
    mb.deck(xa, xb, ya, yb, 0.01, "floor", step=3.7, v0=0.1, v1=0.9)
    mb.deck(xa, xb, ya, yb, zc, "cladding", step=3.7, up=False)
    mb.panel((0, yb, 0), X, xa, xb, 0, zc, "wall", 0.3, 1.0)
    mb.panel((xa, 0, 0), Y, ya, yb, 0, zc, "wall", 0.3, 1.0)
    mb.panel((xb, yb, 0), NY, 0, yb - ya, 0, zc, "wall", 0.3, 1.0)
    mb.panel((0, 0.25, 0), NX, -(x + 0.7), -xa, 0, zc, "wall", 0.3, 1.0)
    mb.panel((0, 0.25, 0), NX, -xb, -(x + 5.3), 0, zc, "wall", 0.3, 1.0)
    for yy in (2.2, 5.2):
        mb.quad((xa + 0.8, yy + 0.18, zc - 0.04), (xb - 0.8, yy + 0.18, zc - 0.04), (xb - 0.8, yy, zc - 0.04), (xa + 0.8, yy, zc - 0.04), "white_led", mat=1)
    if lod < 2:
        for k in range(3):
            cx = xa + 0.4 + k * 1.5
            ht = 1.0 if k != 1 else 1.9
            mb.box(cx, yb - 0.7, 0, cx + 1.3, yb - 0.04, ht, "steel_dark", skip="z-y+", vr=(0, 2))
            mb.box(cx - 0.03, yb - 0.74, ht, cx + 1.33, yb - 0.04, ht + 0.04, "steel_white", skip="y+")
        mb.box(xb - 1.5, yb - 0.06, 0, xb - 0.5, yb, 2.1, "steel_dark", skip="z-y+", vr=(0, 2.1))
        mb.box(xa + 0.05, 2.5, 0, xa + 0.6, 4.3, 1.3, "steel_dark", skip="z-x-", vr=(0, 2))
        mb.box(xa + 0.3, ya + 0.1, 3.3, xb - 0.3, ya + 0.3, 3.5, "steel_white")


def hvac(mb, x, y, z, lod):
    mb.box(x, y, z, x + 2.2, y + 1.3, z + 1.1, "steel_white", skip="z-")
    if lod < 2:
        mb.panel((0, y - 0.01, 0), X, x + 0.15, x + 2.05, z + 0.15, z + 0.95, "door", fit=True)
        mb.panel((x + 2.2 + 0.01, 0, 0), Y, y + 0.15, y + 1.15, z + 0.15, z + 0.95, "door", fit=True)
        for fx in (0.55, 1.65):
            mb.tube((x + fx, y + 0.65, z + 1.1), (x + fx, y + 0.65, z + 1.2), 0.42, 0.42, 10 if lod == 0 else 6, "steel_dark", 0.3, 0.7, cap1=True)
        for fx in (0.2, 2.0):
            mb.box(x + fx - 0.1, y + 0.1, z - 0.15, x + fx + 0.1, y + 1.2, z, "steel_dark", skip="z-z+")


def pit_building(lod):
    mb = MB()
    G, N, TW, D, H0, T = 6.0, 12, 12.0, 14.0, 4.5, 2.5
    L = G * N
    XT = L + TW
    for g in range(N):
        x = g * G
        rc = 0.25 if lod < 2 else 0.0
        opened = {1: 3.3, 3: 1.7}.get(g % 4, 0.0) if lod < 2 else 0.0
        mb.panel((0, 0, 0), X, x, x + 0.7, 0, H0, "wall")
        mb.panel((0, 0, 0), X, x + 5.3, x + G, 0, H0, "wall")
        mb.panel((0, 0, 0), X, x + 0.7, x + 5.3, 3.6, H0, "wall", 0.8, 1.0)
        mb.panel((0, rc, 0), X, x + 0.7, x + 5.3, opened, 3.6, "door", 0.0, (3.6 - opened) / 3.6, fu=(0.0, 1.0))
        if opened:
            garage_interior(mb, x, lod)
            mb.box(x + 0.7, rc - 0.03, opened - 0.02, x + 5.3, rc + 0.03, opened + 0.06, "steel_dark")
        if lod < 2:
            mb.panel((x + 0.7, 0, 0), Y, 0, rc, 0, 3.6, "wall", 0, 0.8, uoff=3)
            mb.panel((x + 5.3, rc, 0), NY, 0, rc, 0, 3.6, "wall", 0, 0.8, uoff=5)
            mb.quad((x + 0.7, rc, 3.6), (x + 5.3, rc, 3.6), (x + 5.3, 0, 3.6), (x + 0.7, 0, 3.6), "wall", x + 0.7, 0.8, x + 5.3, 0.86)
            mb.panel((0, -0.05, 0), X, x + 2.65, x + 3.35, 3.72, 4.42, "garage_%d" % (g + 1), fit=True)
            mb.box(x + 2.62, -0.05, 3.69, x + 3.38, 0.0, 4.45, "steel_dark", skip="y-y+")
            mb.box(x - 0.13, -0.16, 0, x + 0.13, 0, H0, "wall", skip="z-y+", vr=(0, H0), uoff=1.0)
            mb.box(x + 0.62, -0.03, 0, x + 0.7, rc, 3.66, "steel_dark", skip="z-", vr=(0, 3.6))
            mb.box(x + 5.3, -0.03, 0, x + 5.38, rc, 3.66, "steel_dark", skip="z-", vr=(0, 3.6))
            mb.box(x + 0.62, -0.03, 3.6, x + 5.38, rc + 0.08, 3.9, "steel_dark", skip="y+" if not opened else "")
        if lod == 0:
            for lx in (0.38, 5.62):
                mb.box(x + lx - 0.14, -0.2, 3.95, x + lx + 0.14, -0.16 if lx < 1 else 0, 4.07, "steel_dark")
                mb.box(x + lx - 0.14, -0.2, 3.95, x + lx + 0.14, 0, 4.07, "steel_dark", skip="y+")
            mb.box(x - 0.05, -1.5, 4.2, x + 0.05, -0.16, 4.5, "steel_dark", skip="z+y+")
    mb.box(L - 0.13, -0.16, 0, L + 0.13, 0, H0, "wall", skip="z-y+", vr=(0, H0), uoff=1.0)
    mb.box(-0.3, -1.6, H0, L, 0.0, 4.72, "steel_white", skip="y+")
    mb.panel((0, 0, 0), X, L, L + 3, 0, H0, "wall")
    mb.panel((0, 0, 0), X, L + 9, XT, 0, H0, "wall")
    mb.panel((0, 0, 0), X, L + 3, L + 9, 3.0, H0, "wall", 0.67, 1.0)
    mb.panel((0, 0.2 if lod < 2 else 0, 0), X, L + 3, L + 9, 0, 3.0, "glass", uoff=1)
    if lod < 2:
        mb.box(L + 2.5, -1.8, 3.0, L + 9.5, 0, 3.18, "steel_dark", skip="y+")
        mb.panel((L + 3, 0, 0), Y, 0, 0.2, 0, 3.0, "wall", 0, 0.67)
        mb.panel((L + 9, 0.2, 0), NY, 0, 0.2, 0, 3.0, "wall", 0, 0.67)
        for cx in (L + 2.7, L + 9.3):
            mb.tube((cx, -1.6, 0), (cx, -1.6, 3.0), 0.07, 0.07, 8, "steel_dark", 0.05, 0.95)
    mb.box(-0.15, -0.15, 4.72, L, T, 4.9, "steel_dark", skip="z+y+x+z-")
    mb.deck(0, L, 0, T, 4.9, "floor", step=2.5)
    bands(mb, (0, T, 0), X, 0, L, 4.9, [(0.5, "cladding", 0, 0.25), (2.5, "glass", 0, 1), (1.4, "cladding", 0.3, 1.0)])
    if lod < 2:
        mb.box(0, T - 0.1, 5.32, L, T, 5.4, "steel_dark", skip="y+z-")
        mb.box(0, T - 0.14, 7.9, L, T, 8.02, "steel_dark", skip="y+")
        for k in range(0, int(L) + 1, 2 if lod == 0 else 6):
            mb.box(k - 0.04, T - 0.13, 5.4, k + 0.04, T, 7.9, "steel_dark", skip="y+z-z+")
        for z in (5.45, 6.0):
            mb.tube((0, 0.08, z), (L, 0.08, z), 0.025, 0.025, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7, along_u=True)
        for k in range(0, int(L) + 1, 2 if lod == 0 else 6):
            mb.box(k - 0.02, 0.06, 4.9, k + 0.02, 0.1, 6.0, "steel_dark", skip="z-z+")
    else:
        mb.tube((0, 0.08, 6.0), (L, 0.08, 6.0), 0.03, 0.03, 3, "steel_dark", 0.3, 0.7, along_u=True)
        for k in range(0, int(L) + 1, 6):
            mb.box(k - 0.13, -0.16, 0, k + 0.13, 0, H0, "wall", skip="z-y+z+", vr=(0, H0), uoff=1.0)
            mb.box(k - 0.04, T - 0.13, 5.4, k + 0.04, T, 7.9, "steel_dark", skip="y+z-z+")
        for k in range(6):
            mb.box(6 + k * 11, 8.5, 9.7, 8.2 + k * 11, 9.8, 10.95, "steel_white", skip="z-")
        mb.box(-0.6, -1.0, 9.7, L, -0.82, 10.15, "steel_white", skip="z-x+")
        for k in range(4):
            z = H0 + 3.6 * k
            mb.box(L - 0.12, -0.12, z - 0.15, XT + 0.12, D + 0.12, z + 0.15, "steel_dark", skip="z+z-")
    for g in range(N + 1):
        cx = max(0.2, g * G - (0.2 if g == N else 0))
        mb.tube((cx, 0.4, 4.9), (cx, 0.4, 9.3), 0.11, 0.11, [10, 6, 4][lod], "steel_white", 0.05, 0.95)
        if lod == 0:
            mb.tube((cx, 0.4, 4.9), (cx, 0.4, 4.96), 0.18, 0.18, 10, "steel_dark", 0.4, 0.6, cap1=True)
            mb.tube((cx, 0.4, 9.2), (cx, 0.4, 9.3), 0.18, 0.18, 10, "steel_dark", 0.4, 0.6, cap0=True)
    mb.box(-0.6, -1.0, 9.3, L, D + 0.5, 9.7, "steel_white", skip="z+z-x+")
    mb.deck(-0.6, L, -1.0, D + 0.5, 9.7, "roof", step=2.0)
    mb.deck(-0.6, L, -1.0, T, 9.3, "cladding", up=False, step=3.5)
    if lod < 2:
        mb.box(-0.6, -1.0, 9.7, L, -0.82, 10.15, "steel_white", skip="z-x+")
        mb.box(-0.6, D + 0.32, 9.7, L, D + 0.5, 10.15, "steel_white", skip="z-x+")
        mb.box(-0.6, -0.82, 9.7, -0.42, D + 0.32, 10.15, "steel_white", skip="z-y-y+")
        for k in range(6):
            hvac(mb, 6 + k * 11, 8.5, 9.85, lod)
        mb.box(7, 10.0, 9.8, 63, 10.5, 10.25, "steel_white", skip="z-")
    mb.panel((0, D, 0), NY, 0, D, 0, H0, "wall")
    bands(mb, (0, D, 0), NY, 0, D - T, H0, [(2.4, "cladding", 0, 1), (2.4, "cladding", 0, 1)])
    if lod < 2:
        mb.panel((-0.06, D, 0), NY, 3, 11, 6.0, 7.0, "text_pitlane", fit=True)
        mb.box(-0.06, 2.95, 5.95, 0.0, 11.05, 7.05, "steel_dark", skip="x-x+")
        mb.box(-0.05, 5.0, 0, 0.0, 6.1, 2.2, "steel_dark", skip="x+z-", vr=(0, 2.2))
        mb.panel((-0.02, 0, 0), NY, -10.5, -8.0, 0.4, 2.2, "door", fit=True)
    mb.panel((XT, D, 0), NX, 0, XT, 0, H0, "wall", uoff=3)
    bands(mb, (XT, D, 0), NX, TW, XT, H0, [(0.9, "cladding", 0, 0.45), (2.5, "glass", 0, 1), (1.4, "cladding", 0.3, 1)])
    for g in range(N):
        x = g * G
        mb.panel((0, D + 0.04, 0), NX, -(x + 4.6), -(x + 1.2), 0, 3.3, "door", fit=True)
        if lod < 2:
            mb.box(x + 1.1, D, 0, x + 4.7, D + 0.1, 3.42, "steel_dark", skip="z-y-y+" if lod else "z-y-", vr=(0, 3.4))
            mb.box(x + 4.95, D, 0, x + 5.85, D + 0.05, 2.1, "steel_dark", skip="z-y-", vr=(0, 2.1))
            mb.box(x + 5.0, D + 0.05, 2.25, x + 5.8, D + 0.25, 2.4, "steel_dark")
            mb.tube((x + 0.5, D + 0.1, 0.0), (x + 0.5, D + 0.1, 9.3), 0.06, 0.06, 8 if lod == 0 else 5, "steel_white", 0.02, 0.98)
        if lod == 0:
            mb.box(x + 0.4, D, 9.0, x + 0.6, D + 0.2, 9.3, "steel_white")
            mb.box(x + 0.43, D, 3.0, x + 0.57, D + 0.12, 3.06, "steel_dark")
            mb.box(x + 0.43, D, 6.0, x + 0.57, D + 0.12, 6.06, "steel_dark")
    if lod < 2:
        sx0, n = 62.0, 16
        for k in range(n):
            xa = sx0 + k * 0.3
            if lod == 0:
                mb.box(xa, D + 0.1, 0.3 * k + 0.26, xa + 0.32, D + 1.3, 0.3 * (k + 1), "steel_dark")
        if lod:
            mb.quad((sx0, D + 0.1, 0.0), (sx0, D + 1.3, 0.0), (sx0 + n * 0.3, D + 1.3, n * 0.3), (sx0 + n * 0.3, D + 0.1, n * 0.3), "steel_dark", 0, 0.2, 6.8, 0.8)
        mb.box(sx0 + n * 0.3, D + 0.1, 4.72, sx0 + n * 0.3 + 2.0, D + 1.3, 4.8, "steel_dark")
        for yy in (D + 0.1, D + 1.3):
            mb.tube((sx0, yy, 0.0), (sx0 + n * 0.3, yy, n * 0.3), 0.06, 0.06, 4, "steel_dark", 0.3, 0.7, along_u=True)
        mb.tube((sx0, D + 1.3, 1.05), (sx0 + n * 0.3, D + 1.3, n * 0.3 + 1.05), 0.025, 0.025, 4, "steel_dark", 0.3, 0.7, along_u=True)
        mb.tube((sx0 + n * 0.3, D + 1.3, n * 0.3 + 1.05), (sx0 + n * 0.3 + 2.0, D + 1.3, n * 0.3 + 1.05), 0.025, 0.025, 4, "steel_dark", 0.3, 0.7, along_u=True)
        for k in range(0, n + 1, 4):
            mb.tube((sx0 + k * 0.3, D + 1.3, k * 0.3), (sx0 + k * 0.3, D + 1.3, k * 0.3 + 1.05), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7)
        for xx in (sx0 + n * 0.3 + 0.1, sx0 + n * 0.3 + 1.9):
            mb.tube((xx, D + 1.2, 0.0), (xx, D + 1.2, 4.72), 0.05, 0.05, 6, "steel_dark", 0.05, 0.95)
        mb.box(sx0 + n * 0.3 + 0.5, D, 4.9, sx0 + n * 0.3 + 1.5, D + 0.05, 7.0, "steel_dark", skip="y-", vr=(4.9, 7.0))
    mb.panel((XT, 0, 0), Y, 0, D, 0, H0, "wall", uoff=7)
    faces = (((0, 0, 0), X, L, XT), ((XT, 0, 0), Y, 0, D), ((XT, D, 0), NX, 0, TW))
    for o, d, a, b in faces:
        bands(mb, o, d, a, b, H0, FLOOR * 3)
    bands(mb, (L, D, 0), NY, 0, D, 9.7, [(2.0, "cladding", 0, 1), (1.1, "cladding", 0, 0.55), (2.5, "glass", 0, 1)])
    if lod < 2:
        for k in range(4):
            z = H0 + 3.6 * k
            mb.box(L - 0.12, -0.12, z - 0.15, XT + 0.12, D + 0.12, z + 0.15, "steel_dark", skip="z+z-" if lod else "")
        step = 2 if lod == 0 else 4
        for k in range(0, 13, step):
            mb.box(L + k - 0.05, -0.2, H0 + 0.15, L + k + 0.05, 0, 15.15, "steel_dark", skip="y+z-z+")
            mb.box(L + k - 0.05, D, H0 + 0.15, L + k + 0.05, D + 0.2, 15.15, "steel_dark", skip="y-z-z+")
        for k in range(0, 15, step):
            mb.box(XT, k - 0.05, H0 + 0.15, XT + 0.2, k + 0.05, 15.15, "steel_dark", skip="x-z-z+")
    tx0, tx1, ty0, ty1 = L - 1.2, XT + 1.2, -1.2, D
    mb.deck(tx0, tx1, ty0, ty1, 15.3, "cladding", up=False, step=3.8)
    top = [(0.6, "cladding", 0, 0.3), (2.5, "glass", 0, 1), (0.4, "cladding", 0.8, 1)]
    bands(mb, (0, ty0, 0), X, tx0, tx1, 15.3, top)
    bands(mb, (tx1, 0, 0), Y, ty0, ty1, 15.3, top)
    bands(mb, (tx1, ty1, 0), NX, 0, tx1 - tx0, 15.3, top)
    bands(mb, (tx0, ty1, 0), NY, 0, ty1 - ty0, 15.3, top)
    if lod == 0:
        k = tx0
        while k <= tx1 + 0.01:
            mb.box(k - 0.04, ty0 - 0.1, 15.9, k + 0.04, ty0, 18.4, "steel_dark", skip="y+z-z+")
            k += 2.4
    mb.box(tx0 - 0.8, ty0 - 0.8, 18.8, tx1 + 0.8, ty1 + 0.8, 19.1, "steel_white", skip="z+")
    mb.deck(tx0 - 0.8, tx1 + 0.8, ty0 - 0.8, ty1 + 0.8, 19.1, "roof", step=2.0)
    mb.panel((0, -0.08, 0), X, L + 1, L + 11, 13.95, 15.2, "text_control", fit=True)
    if lod < 2:
        mb.box(L + 0.95, -0.08, 13.9, L + 11.05, 0, 15.25, "steel_dark", skip="y-y+")
        for (xa, ya, xb, yb2) in ((tx0 - 0.6, ty0 - 0.6, tx1 + 0.6, ty0 - 0.6), (tx1 + 0.6, ty0 - 0.6, tx1 + 0.6, ty1 + 0.6), (tx1 + 0.6, ty1 + 0.6, tx0 - 0.6, ty1 + 0.6), (tx0 - 0.6, ty1 + 0.6, tx0 - 0.6, ty0 - 0.6)):
            for z in (19.6, 20.15):
                mb.tube((xa, ya, z), (xb, yb2, z), 0.025, 0.025, 4, "steel_dark", 0.3, 0.7, along_u=True)
            mb.tube((xa, ya, 19.1), (xa, ya, 20.15), 0.03, 0.03, 4, "steel_dark", 0.3, 0.7)
        hvac(mb, L + 5, 5, 19.25, lod)
    if lod == 0:
        for ax, h in ((L + 3, 6.0), (L + 9, 4.0)):
            mb.tube((ax, 9, 19.1), (ax, 9, 19.1 + h), 0.05, 0.025, 6, "steel_white", 0.1, 0.9)
        mb.tube((L + 10.5, 2, 19.1), (L + 10.5, 2, 20.0), 0.04, 0.04, 6, "steel_white", 0.1, 0.9)
        mb.tube((L + 10.5, 2, 20.0), (L + 10.9, 1.6, 20.5), 0.45, 0.05, 10, "steel_white", 0.4, 0.6, cap0=True)
    return mb


def pit_stand(mb, cx, lod):
    mb.box(cx - 2, 0.3, 0, cx + 2, 2.3, 0.35, "floor", skip="z-y-")
    mb.deck(cx - 2.2, cx + 2.2, 0.2, 2.5, 2.85, "roof", step=2.3, z1=2.6)
    mb.deck(cx - 2.2, cx + 2.2, 0.2, 2.5, 2.8, "steel_white", step=2.3, up=False, z1=2.55)
    if lod < 2:
        for px in (cx - 1.95, cx + 1.95):
            mb.box(px - 0.03, 0.36, 0.35, px + 0.03, 0.42, 2.8, "steel_dark", skip="z-z+")
            mb.box(px - 0.03, 2.2, 0.35, px + 0.03, 2.26, 2.58, "steel_dark", skip="z-z+")
        mb.box(cx - 2.2, 0.18, 2.78, cx + 2.2, 0.22, 2.9, "steel_dark")
        mb.box(cx - 1.8, 0.42, 1.3, cx + 1.8, 0.95, 1.36, "steel_dark")
        mb.box(cx - 1.75, 0.44, 1.5, cx + 1.75, 0.5, 1.9, "steel_dark", skip="y+")
        for k in range(4):
            xa = cx + 1.65 - k * 0.85
            mb.panel((xa, 0.505, 0), NX, 0, 0.75, 1.52, 1.88, "screen", fit=True, mat=2)
    else:
        mb.panel((cx + 1.65, 0.5, 0), NX, 0, 3.3, 1.5, 1.9, "screen", fit=True, mat=2)
        for px in (cx - 1.95, cx + 1.95):
            mb.box(px - 0.03, 0.36, 0.35, px + 0.03, 0.42, 2.8, "steel_dark", skip="z-z+")
            mb.box(px - 0.03, 2.2, 0.35, px + 0.03, 2.26, 2.58, "steel_dark", skip="z-z+")
        mb.box(cx - 1.8, 0.42, 1.3, cx + 1.8, 0.95, 1.36, "steel_dark")
    if lod == 0:
        mb.box(cx + 2, 0.8, 0, cx + 2.3, 1.8, 0.18, "floor", skip="z-")
        for k in range(3):
            sx = cx - 1.2 + k * 1.2
            mb.tube((sx, 1.3, 0.35), (sx, 1.3, 1.0), 0.03, 0.03, 6, "steel_dark", 0.2, 0.8)
            mb.tube((sx, 1.3, 1.0), (sx, 1.3, 1.05), 0.19, 0.19, 8, "steel_dark", 0.4, 0.6, cap1=True)


def pit_wall(lod):
    mb = MB()
    L = 84.0
    mb.panel((0, 0, 0), X, 0, L, 0, 1.0, "wall", 0, 0.25)
    mb.panel((L, 0.3, 0), NX, 0, L, 0, 1.0, "wall", 0, 0.25, uoff=5)
    mb.deck(0, L, 0, 0.3, 1.0, "floor", step=1, v0=0.2, v1=0.6)
    mb.panel((0, 0.3, 0), NY, 0, 0.3, 0, 1.0, "wall", 0, 0.25)
    mb.panel((L, 0, 0), Y, 0, 0.3, 0, 1.0, "wall", 0, 0.25)
    mb.loft([[(0, 0.04, 1.0), (0, 0.04, 3.2)], [(L, 0.04, 1.0), (L, 0.04, 3.2)]], [0, L], "fence", [0, 2.2], mat=1, tile_v=True)
    for k in range(0, 85, 3 if lod < 2 else 6):
        x = min(max(k, 0.03), L - 0.03)
        mb.box(x - 0.03, 0.05, 1.0, x + 0.03, 0.11, 3.22, "steel_dark", skip="z-")
    for z in ((1.03, 3.2) if lod < 2 else (3.2,)):
        mb.tube((0, 0.05, z), (L, 0.05, z), 0.02, 0.02, 4 if lod == 0 else 3, "steel_dark", 0.3, 0.7, along_u=True)
    for g in range(12):
        pit_stand(mb, 3 + 6 * g, lod)
    return mb


def seat(mb, x, y, z, lod, k):
    u0 = k * 0.5
    xa, xb = x + 0.03, x + 0.47
    if lod == 0:
        xs = [xa, xa + 0.147, xa + 0.293, xb]
        cy = [0.0, 0.018, 0.018, 0.0]
    elif lod == 1:
        xs = [xa, (xa + xb) / 2, xb]
        cy = [0.0, 0.02, 0.0]
    else:
        xs = [xa, xb]
        cy = [0.0, 0.0]
    yb = y + 0.70
    us = [u0 + (xx - x) for xx in xs]
    mb.loft([[(xx, yb + c, z + 0.44), (xx, yb + c + 0.04, z + 0.85)] for xx, c in zip(xs, cy)], us, "seats", [0.5, 0.97])
    mb.quad((xa, y + 0.30, z + 0.44), (xb, y + 0.30, z + 0.44), (xb, y + 0.70, z + 0.44), (xa, y + 0.70, z + 0.44), "seats", u0 + 0.03, 0.05, u0 + 0.47, 0.45)
    if lod < 2:
        rx = list(reversed(xs))
        rc = list(reversed(cy))
        mb.loft([[(xx, yb + c + 0.03, z + 0.44), (xx, yb + c + 0.07, z + 0.85)] for xx, c in zip(rx, rc)], list(reversed(us)), "seats", [0.5, 0.97])
        mb.loft([[(xx, yb + c + 0.04, z + 0.85), (xx, yb + c + 0.07, z + 0.85)] for xx, c in zip(xs, cy)], us, "seats", [0.97, 1.0])
        mb.quad((xa, y + 0.30, z + 0.40), (xb, y + 0.30, z + 0.40), (xb, y + 0.30, z + 0.44), (xa, y + 0.30, z + 0.44), "seats", u0 + 0.03, 0.0, u0 + 0.47, 0.05)
    if lod == 0:
        mb.quad((xb, yb, z + 0.44), (xb, yb + 0.03, z + 0.44), (xb, yb + 0.07, z + 0.85), (xb, yb + 0.04, z + 0.85), "seats", u0 + 0.47, 0.5, u0 + 0.49, 0.97)
        mb.quad((xa, yb + 0.03, z + 0.44), (xa, yb, z + 0.44), (xa, yb + 0.04, z + 0.85), (xa, yb + 0.07, z + 0.85), "seats", u0 + 0.01, 0.5, u0 + 0.03, 0.97)
        mb.quad((xb, y + 0.30, z + 0.40), (xb, y + 0.70, z + 0.40), (xb, y + 0.70, z + 0.44), (xb, y + 0.30, z + 0.44), "seats", u0 + 0.1, 0.0, u0 + 0.4, 0.05)
        mb.quad((xa, y + 0.70, z + 0.40), (xa, y + 0.30, z + 0.40), (xa, y + 0.30, z + 0.44), (xa, y + 0.70, z + 0.44), "seats", u0 + 0.1, 0.0, u0 + 0.4, 0.05)


def grandstand(lod):
    mb = MB()
    L, ROWS, RISE, TREAD, Z0, Y0, D = 40.0, 16, 0.42, 0.8, 2.0, 0.6, 14.0
    top = Z0 + ROWS * RISE
    yb = Y0 + ROWS * TREAD
    mb.panel((0, 0, 0), X, 0, L, 0, Z0 + 1.0, "wall", 0, 0.75)
    mb.deck(0, L, 0, 0.2, Z0 + 1.0, "floor", step=1, v0=0.2, v1=0.5)
    mb.panel((L, 0.2, 0), NX, 0, L, Z0, Z0 + 1.0, "wall", 0.5, 0.75)
    mb.deck(0, L, 0.2, Y0, Z0, "floor", step=1, v0=0.1, v1=0.5)
    blocks = [(1.2, 24), (14.5, 22), (26.8, 24)]
    if lod < 2:
        for i in range(ROWS):
            ya = Y0 + i * TREAD
            z = Z0 + i * RISE
            mb.panel((0, ya, 0), X, 0, L, z, z + RISE, "floor", 0.0, 0.5)
            mb.quad((0, ya, z + RISE), (L, ya, z + RISE), (L, ya + TREAD, z + RISE), (0, ya + TREAD, z + RISE), "floor", 0, 1.0, L, 0.55)
            for sx in (0.0, L):
                tri = [(sx, ya, z), (sx, ya, z + RISE), (sx, ya + TREAD, z + RISE)]
                if sx > 0:
                    tri.reverse()
                mb.poly(tri, "floor", lambda p: (p[1], 0.3))
    else:
        mb.quad((0, Y0, Z0 + RISE), (L, Y0, Z0 + RISE), (L, yb, top + RISE * 0.5), (0, yb, top + RISE * 0.5), "floor", 0, 0.1, L, 0.5)
    for i in range(ROWS):
        ya = Y0 + i * TREAD
        zt = Z0 + (i + 1) * RISE
        k = i * 7
        for bx, n in blocks:
            for s in range(n):
                seat(mb, bx + s * 0.5, ya, zt, lod, k)
                k += 1
    bands(mb, (L, D, 0), NX, 0, L, 0, [(4.0, "wall", 0, 1), (2, "cladding", 0, 1), (2, "glass", 0, 1), (2, "cladding", 0, 1), (1.5, "cladding", 0, 0.75)])
    mb.panel((0, yb, 0), X, 0, L, top, 11.5, "cladding", 0, 1)
    mb.deck(0, L, yb, D, 11.5, "steel_white", step=1, v0=0.3, v1=0.7)
    for sx in (0.0, L):
        o, d = ((0, D, 0), NY) if sx == 0 else ((L, 0, 0), Y)
        mb.panel(o, d, 0, D, 0, Z0, "wall", 0, 0.5)
        a0, a1 = (0, D - yb) if sx == 0 else (yb, D)
        mb.panel(o, d, a0, a1, top, 11.5, "cladding", 0, 1)
        pts = [(sx, Y0, Z0), (sx, yb, top), (sx, D, top), (sx, D, Z0)]
        if sx > 0:
            pts.reverse()
        mb.poly(pts, "cladding", lambda p: (p[1] / 16.0, (p[2] - Z0) / (top - Z0)))
    cols = [0.4, 8.2, 16.1, 23.9, 31.8, 39.6]
    for cx in cols:
        mb.box(cx - 0.2, D, 0, cx + 0.2, D + 0.5, 12.2, "steel_white", skip="z-y-" if lod else "z-")
        yA, yB = D + 0.5, -1.5
        zA, zB = 12.25, 13.6
        dA, dB = 1.3, 0.3
        hw = 0.15
        p = lambda sx, yy, zz: (cx + sx * hw, yy, zz)
        ln = yA - yB
        mb.quad(p(-1, yA, zA), p(-1, yB, zB), p(1, yB, zB), p(1, yA, zA), "steel_white", 0, 0.6, ln, 0.9)
        mb.quad(p(1, yA, zA - dA), p(1, yB, zB - dB), p(-1, yB, zB - dB), p(-1, yA, zA - dA), "steel_white", 0, 0.6, ln, 0.9)
        mb.face([p(1, yB, zB - dB), p(1, yA, zA - dA), p(1, yA, zA), p(1, yB, zB)], [R["steel_white"].uv(0, 0.2), R["steel_white"].uv(ln, 0.2), R["steel_white"].uv(ln, 0.9), R["steel_white"].uv(0, 0.9)])
        mb.face([p(-1, yA, zA - dA), p(-1, yB, zB - dB), p(-1, yB, zB), p(-1, yA, zA)], [R["steel_white"].uv(0, 0.2), R["steel_white"].uv(ln, 0.2), R["steel_white"].uv(ln, 0.9), R["steel_white"].uv(0, 0.9)])
    mb.deck(-0.5, L + 0.5, -1.6, D + 0.8, 13.68, "roof", step=2.0, z1=12.26)
    mb.deck(-0.5, L + 0.5, -1.6, D + 0.8, 13.62, "steel_white", step=4.0, up=False, z1=12.2, v0=0.3, v1=0.8)
    mb.box(-0.5, -1.7, 13.5, L + 0.5, -1.6, 13.8, "steel_white")
    if lod < 2:
        for k in range(5):
            yy = 0.5 + k * 3.0
            zz = 13.6 - (yy + 1.5) * (1.35 / 16.0)
            mb.box(-0.4, yy - 0.05, zz - 0.25, L + 0.4, yy + 0.05, zz - 0.02, "steel_white", skip="z+")
    if lod < 2:
        for k in range(0, 41, 2 if lod == 0 else 8):
            mb.box(k - 0.02 if k else 0.0, 0.08, Z0 + 1.0, k + 0.02 if k else 0.04, 0.12, Z0 + 1.25, "steel_dark", skip="z-")
        mb.tube((0, 0.1, Z0 + 1.25), (L, 0.1, Z0 + 1.25), 0.025, 0.025, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7, along_u=True)
        for ax in (0.6, 13.85, 26.2, 39.4):
            mb.tube((ax, Y0 + 0.4, Z0 + RISE + 0.95), (ax, yb - 0.4, top + 0.95), 0.025, 0.025, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7, along_u=True)
            for i in range(0, ROWS + 1, 3 if lod == 0 else 5):
                yy = min(Y0 + 0.4 + i * TREAD, yb - 0.4)
                zz = Z0 + RISE + (yy - Y0 - 0.4) * RISE / TREAD
                mb.tube((ax, yy, zz - 0.05), (ax, yy, zz + 0.95), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7)
        for i in range(len(cols) - 1):
            xa, xb2 = cols[i] + 0.2, cols[i + 1] - 0.2
            if i % 2 == 0:
                mb.tube((xa, D + 0.3, 0.3), (xb2, D + 0.3, 11.5), 0.05, 0.05, 4, "steel_white", 0.3, 0.7, along_u=True)
                mb.tube((xa, D + 0.3, 11.5), (xb2, D + 0.3, 0.3), 0.05, 0.05, 4, "steel_white", 0.3, 0.7, along_u=True)
            else:
                mb.box(xa + 2.7, D, 0, xa + 4.7, D + 0.06, 2.3, "steel_dark", skip="z-y-", vr=(0, 2.3))
                mb.box(xa + 2.3, D, 2.5, xa + 5.1, D + 1.2, 2.62, "steel_white")
            mb.box(xa, D + 0.15, 11.3, xb2, D + 0.35, 11.6, "steel_white", skip="x-x+")
        for sx, sgn in ((0.0, -1), (L, 1)):
            for k in range(7):
                ya2 = 6.0 - k * 0.6
                zt = (k + 1) * (Z0 / 7.0)
                x0, x1 = (sx - 1.4, sx) if sgn < 0 else (sx, sx + 1.4)
                mb.box(x0, ya2 - 0.6, zt - (0.29 if lod == 0 else zt), x1, ya2, zt, "floor", skip="z-", vr=(zt - 1, zt), vtop=(0.6, 1.0))
            xo = sx + sgn * 1.4
            mb.tube((xo, 6.0, 1.0), (xo, 1.8, Z0 + 1.0), 0.025, 0.025, 4, "steel_dark", 0.3, 0.7, along_u=True)
            mb.tube((xo, 1.8, Z0 + 1.0), (xo, 0.2, Z0 + 1.0), 0.025, 0.025, 4, "steel_dark", 0.3, 0.7, along_u=True)
            for yy, zz in ((6.0, 0.0), (3.9, 1.0), (1.8, Z0), (0.2, Z0)):
                mb.tube((xo, yy, zz), (xo, yy, zz + 1.0), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7)
            x0, x1 = (sx - 1.4, sx) if sgn < 0 else (sx, sx + 1.4)
            mb.box(x0, 0.2, Z0 - 0.15, x1, 1.8, Z0, "floor", vtop=(0.2, 0.6))
        for k in range(6):
            fx = 3.5 + k * 6.6
            mb.box(fx - 0.35, -1.55, 13.15, fx + 0.35, -1.3, 13.5, "steel_dark", skip="y-")
            mb.panel((0, -1.56, 0), X, fx - 0.33, fx + 0.33, 13.17, 13.48, "flood_led", fit=True, mat=1)
    return mb


def floodlight(lod):
    mb = MB()
    n = [12, 8, 6][lod]
    mb.box(-0.9, -0.9, 0, 0.9, 0.9, 0.5, "floor", skip="z-", vr=(0, 1))
    segs = [(0.5, 10, 0.42, 0.34), (10, 20, 0.34, 0.27), (20, 30.2, 0.27, 0.2)]
    for i, (z0, z1, r0, r1) in enumerate(segs):
        mb.tube((0, 0, z0), (0, 0, z1), r0, r1, n, "steel_white", 0.05 if i == 0 else 0.3, 0.95)
        if lod < 2 and i:
            mb.tube((0, 0, z0 - 0.06), (0, 0, z0 + 0.06), r0 + 0.07, r0 + 0.07, n, "steel_white", 0.4, 0.6, cap0=True, cap1=True)
    if lod < 2:
        mb.tube((0, 0, 0.5), (0, 0, 0.56), 0.6, 0.6, n, "steel_white", 0.4, 0.6, cap1=True)
    if lod == 0:
        for k in range(12):
            a = k * math.pi / 6
            mb.tube((0.52 * math.cos(a), 0.52 * math.sin(a), 0.56), (0.52 * math.cos(a), 0.52 * math.sin(a), 0.63), 0.03, 0.03, 6, "steel_dark", 0.4, 0.6, cap1=True)
    mb.push(trans(0, -0.45, 31.0) @ Matrix.Rotation(math.radians(20), 4, "X"))
    for i in range(5):
        for j in range(4):
            x = -2.0 + i * 1.0
            z = -1.2 + j * 0.8
            if lod < 2:
                mb.box(x - 0.42, 0, z - 0.32, x + 0.42, 0.22, z + 0.32, "steel_dark", skip="y-")
            if lod == 0:
                mb.box(x - 0.44, -0.12, z + 0.3, x + 0.44, 0.0, z + 0.33, "steel_dark")
                for fk in range(3):
                    mb.box(x - 0.3 + fk * 0.3 - 0.01, 0.22, z - 0.26, x - 0.3 + fk * 0.3 + 0.01, 0.3, z + 0.26, "steel_dark", skip="y-")
            mb.panel((0, 0, 0), X, x - 0.42, x + 0.42, z - 0.32, z + 0.32, "flood_led", fit=True, mat=1)
    if lod == 2:
        for i in range(5):
            mb.box(-2.42 + i * 1.0, 0.0, -1.52, -1.58 + i * 1.0, 0.22, 1.52, "steel_dark", skip="y-")
        mb.box(-1.3, -0.6 + 0.45, -3.58, 1.3, 1.5 + 0.45, -3.5, "steel_dark")
        for sx in (-0.2, 0.2):
            mb.tube((sx, 1.0, -28.0), (sx, 0.95, -3.6), 0.025, 0.025, 3, "steel_dark", 0.2, 0.8)
    for z in (-1.3, 0.0, 1.3):
        mb.box(-2.5, 0.22, z - 0.05, 2.5, 0.32, z + 0.05, "steel_dark")
    for x in (-1.5, 0.0, 1.5):
        mb.box(x - 0.05, 0.32, -1.6, x + 0.05, 0.42, 1.6, "steel_dark")
    mb.pop()
    if lod < 2:
        mb.box(-1.3, -0.6, 27.42, 1.3, 1.5, 27.5, "steel_dark")
        for (xa, ya, xb, yb2) in ((-1.3, 1.5, 1.3, 1.5), (-1.3, -0.6, -1.3, 1.5), (1.3, -0.6, 1.3, 1.5)):
            for z in (28.0, 28.6):
                mb.tube((xa, ya, z), (xb, yb2, z), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7, along_u=True)
        for (px, py) in ((-1.3, -0.6), (1.3, -0.6), (-1.3, 1.5), (1.3, 1.5), (0, 1.5)):
            mb.tube((px, py, 27.5), (px, py, 28.6), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7)
        for sx in (-0.2, 0.2):
            mb.tube((sx, 0.62, 2.5), (sx, 0.5, 27.42), 0.02, 0.02, 4, "steel_dark", 0.2, 0.8)
    if lod < 2:
        mb.tube((0.3, -0.3, 0.6), (0.14, -0.14, 30.0), 0.025, 0.025, 4, "steel_dark", 0.1, 0.9)
        mb.box(0.3, -0.55, 0.56, 0.65, -0.25, 1.4, "steel_dark", skip="z-")
        mb.tube((0, 0, 30.2), (0, 0, 33.0), 0.02, 0.01, 4, "steel_dark", 0.3, 0.7)
    if lod < 2:
        for k in range(0, 24, 1 if lod == 0 else 3):
            z = 4.0 + k * 1.0
            yy = 0.62 - 0.12 * (z - 2.5) / 24.9
            ring = [(0.36 * math.sin(a), yy + 0.36 - 0.36 * math.cos(a), z) for a in [math.pi * 2 * j / 10 for j in range(1, 10)]]
            mb.loft([[(p[0], p[1], p[2]), (p[0], p[1], p[2] + 0.05)] for p in ring], [j * 0.2 for j in range(9)], "steel_dark", [0.4, 0.6], both=True)
        for a in (math.pi * 0.6, math.pi, math.pi * 1.4):
            mb.tube((0.36 * math.sin(a), 0.62 + 0.36 - 0.36 * math.cos(a), 4.0), (0.36 * math.sin(a), 0.5 + 0.36 - 0.36 * math.cos(a), 27.0), 0.012, 0.012, 3, "steel_dark", 0.2, 0.8)
    if lod < 2:
        for k in range(0, 62, 1 if lod == 0 else 2):
            z = 2.7 + k * 0.4
            yy = 0.62 - 0.12 * (z - 2.5) / 24.9
            mb.tube((-0.2, yy, z), (0.2, yy, z), 0.012, 0.012, 4, "steel_dark", 0.3, 0.7, along_u=True)
    return mb


def hood(mb, yc, zc, r, n, x0, x1):
    a = [(x0, yc - r * math.cos(math.pi * (k / n * 1.3 - 0.15)), zc + r * math.sin(math.pi * (k / n * 1.3 - 0.15))) for k in range(n + 1)]
    b = [(x1 + 0.05 * abs(k / n - 0.5) * 2, p[1], p[2]) for k, p in enumerate(a)]
    us = [0.0, 0.2]
    vs = [0.3 + 0.4 * k / n for k in range(n + 1)]
    mb.loft([b, a], us, "steel_dark", vs)
    mb.loft([[(p[0], yc + (p[1] - yc) * 0.94, zc + (p[2] - zc) * 0.94) for p in a], [(p[0], yc + (p[1] - yc) * 0.94, zc + (p[2] - zc) * 0.94) for p in b]], us, "steel_dark", vs)


def disc(mb, x, yc, zc, r, n, reg, mat=0):
    pts = [(x, yc - r * math.cos(2 * math.pi * k / n), zc + r * math.sin(2 * math.pi * k / n)) for k in range(n)]
    mb.poly(pts, reg, lambda p: (0.5 + (yc - p[1]) / (2 * r) * 0.96, 0.5 + (p[2] - zc) / (2 * r) * 0.96), mat)


LIGHT_Y = [1.9 - 0.95 * i for i in range(5)]


def start_gantry(lod):
    mb = MB()
    hw = SPAN / 2
    zb0, zb1 = 6.3, 7.3
    for sy in (-1, 1):
        y = sy * hw
        mb.box(-0.7, y - 0.7, 0, 0.7, y + 0.7, 0.5, "floor", skip="z-", vr=(0, 1))
        mb.truss((0, y, 0.5), (0, y, zb1), 0.8, 0.8, 9, lod)
        if lod < 2:
            mb.box(-0.5, y - 0.5, 0.5, 0.5, y + 0.5, 0.54, "steel_dark", skip="z-")
    mb.truss((0, -hw - 0.4, (zb0 + zb1) / 2), (0, hw + 0.4, (zb0 + zb1) / 2), 0.8, 1.0, 21, lod)
    mb.box(-0.62, -2.7, 5.2, -0.5, 2.7, 6.65, "steel_dark")
    if lod < 2:
        for y in (-2.2, 2.2):
            mb.box(-0.58, y - 0.04, 6.65, -0.5, y + 0.04, zb1, "steel_dark", skip="z-z+")
    for i, yc in enumerate(LIGHT_Y):
        if lod < 2:
            mb.box(-0.74, yc - 0.3, 5.3, -0.62, yc + 0.3, 6.6, "steel_dark", skip="x+")
        for z in (6.1, 6.4):
            disc(mb, -0.745 if lod < 2 else -0.625, yc, z, 0.115, [14, 8, 6][lod], "start_led", 1)
        if lod < 2:
            for z in (5.5, 5.8, 6.1, 6.4):
                hood(mb, yc, z, 0.13, 8 if lod == 0 else 4, -0.74, -0.93)
                if lod == 0:
                    mb.tube((-0.74, yc, z), (-0.752, yc, z), 0.135, 0.125, 14, "steel_dark", 0.4, 0.6)
    mb.box(-0.42, -2.3, 7.45, -0.2, 2.3, 9.24, "steel_dark")
    if lod < 2:
        mb.box(-0.46, -2.34, 7.41, -0.42, 2.34, 7.5, "steel_dark")
        mb.box(-0.46, -2.34, 9.19, -0.42, 2.34, 9.28, "steel_dark")
        for sy in (-1, 1):
            mb.box(-0.46, sy * 2.3 - 0.04, 7.5, -0.42, sy * 2.3 + 0.04, 9.19, "steel_dark")
            mb.tube((0.0, sy * (SPAN / 2 - 0.6), zb1), (-0.3, sy * 2.2, 9.0), 0.03, 0.03, 4, "steel_white", 0.3, 0.7, along_u=True)
        mb.box(0.25, -SPAN / 2 + 0.4, zb0 - 0.02, 0.4, SPAN / 2 - 0.4, zb0 + 0.06, "steel_dark")
    if lod == 0:
        for sy in (-1, 1):
            y = sy * (SPAN / 2) + 0.47
            for sxx in (-0.2, 0.2):
                mb.tube((sxx, y, 0.6), (sxx, y, zb1 - 0.2), 0.018, 0.018, 4, "steel_dark", 0.2, 0.8)
            for k in range(20):
                mb.tube((-0.2, y, 0.9 + k * 0.3), (0.2, y, 0.9 + k * 0.3), 0.012, 0.012, 4, "steel_dark", 0.3, 0.7, along_u=True)
    if lod < 2:
        for y in (-1.6, 1.6):
            mb.box(-0.36, y - 0.05, zb1, -0.26, y + 0.05, 7.45, "steel_dark", skip="z-z+")
    for yc in (-5.3, 5.3):
        mb.quad((-0.47, yc + 2.4, 6.4), (-0.47, yc - 2.4, 6.4), (-0.47, yc - 2.4, 7.2), (-0.47, yc + 2.4, 7.2), "text_startfinish")
        if lod < 2:
            mb.box(-0.47, yc - 2.4, 6.4, -0.44, yc + 2.4, 7.2, "steel_dark", skip="x-")
    mb.quad((0.47, -3, 6.3), (0.47, 3, 6.3), (0.47, 3, 7.3), (0.47, -3, 7.3), "text_startfinish")
    if lod < 2:
        mb.box(0.44, -3, 6.3, 0.47, 3, 7.3, "steel_dark", skip="x+")
    return mb


def marshal_post(lod):
    mb = MB()
    W, Dp, P = 2.6, 1.8, 0.6
    mb.box(0, 0, P - 0.12, W, Dp, P, "steel_dark", vr=(P - 0.5, P + 0.5))
    mb.deck(0.02, W - 0.02, 0.02, Dp - 0.02, P + 0.004, "floor", step=1.8, v0=0.1, v1=0.6)
    for (px, py) in ((0.0, 0.0), (W - 0.08, 0.0), (0.0, Dp - 0.08), (W - 0.08, Dp - 0.08)):
        ztop = 2.86 if py < 0.5 else 2.66
        mb.box(px, py, 0, px + 0.08, py + 0.08, ztop, "steel_dark", skip="z-", vr=(0, 2.9))
        if lod < 2:
            mb.box(px - 0.06, py - 0.06, 0, px + 0.14, py + 0.14, 0.015, "steel_dark", skip="z-")
    if lod == 0:
        mb.tube((0.04, 0.04, 0.05), (W - 0.04, 0.04, P - 0.12), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7, along_u=True)
        mb.tube((0.04, Dp - 0.04, P - 0.12), (W - 0.04, Dp - 0.04, 0.05), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7, along_u=True)
    mb.panel((0, Dp - 0.05, 0), X, 0.08, W - 0.08, P, 2.6, "cladding", 0, 1)
    mb.panel((W, Dp - 0.01, 0), NX, 0.08, W - 0.08, P, 2.6, "cladding", 0, 1, uoff=2)
    mb.panel((0.01, Dp, 0), NY, 0.08, Dp - 0.08, P, 2.6, "cladding", 0, 1, uoff=4)
    mb.panel((0.05, 0, 0), Y, 0.08, Dp - 0.08, P, 2.6, "cladding", 0, 1, uoff=6)
    mb.panel((0, 0.01, 0), X, 0.08, W - 0.08, P, P + 1.05, "cladding", 0, 0.5, uoff=8)
    mb.panel((W, 0.05, 0), NX, 0.08, W - 0.08, P, P + 1.05, "cladding", 0, 0.5, uoff=10)
    mb.box(-0.02, -0.06, P + 1.05, W + 0.02, 0.14, P + 1.1, "steel_dark")
    mb.loft([[(0.08, 0.03, P + 1.1), (0.08, 0.03, 2.5)], [(1.55, 0.03, P + 1.1), (1.55, 0.03, 2.5)]], [0, 1.47], "fence", [0, 2.5 - P - 1.1], mat=1, tile_v=True)
    mb.box(1.55, 0.0, P + 1.1, 1.6, 0.06, 2.5, "steel_dark", skip="z-")
    mb.box(0.08, 0.0, 2.46, 1.6, 0.06, 2.52, "steel_dark")
    mb.deck(-0.3, W + 0.3, -0.5, Dp + 0.25, 2.95, "roof", step=2.6, z1=2.72)
    mb.deck(-0.3, W + 0.3, -0.5, Dp + 0.25, 2.9, "steel_white", step=2.6, up=False, z1=2.67, v0=0.3, v1=0.8)
    mb.box(-0.3, -0.53, 2.86, W + 0.3, -0.5, 2.97, "steel_white")
    mb.box(-0.3, Dp + 0.25, 2.63, W + 0.3, Dp + 0.28, 2.74, "steel_white")
    for sx in (-0.3, W + 0.27):
        mb.quad((sx, -0.5, 2.9), (sx, Dp + 0.25, 2.67), (sx, Dp + 0.25, 2.72), (sx, -0.5, 2.95), "steel_white", 0, 0.3, 2.2, 0.4)
        mb.quad((sx + 0.03, Dp + 0.25, 2.67), (sx + 0.03, -0.5, 2.9), (sx + 0.03, -0.5, 2.95), (sx + 0.03, Dp + 0.25, 2.72), "steel_white", 0, 0.3, 2.2, 0.4)
    mb.panel((0, -0.012, 0), X, 0.75, 1.65, P + 0.3, P + 0.75, "text_post", fit=True)
    mb.box(-0.16, -0.38, 2.0, -0.06, 0.38, 2.76, "steel_dark")
    if lod < 2:
        mb.box(-0.06, -0.05, 2.3, 0.0, 0.05, 2.4, "steel_dark")
        mb.tube((W + 0.05, Dp + 0.3, 2.66), (W + 0.05, Dp + 0.3, 0.1), 0.035, 0.035, 6, "steel_white", 0.95, 0.05)
        mb.tube((-0.3, Dp + 0.3, 2.64), (W + 0.3, Dp + 0.3, 2.62), 0.05, 0.05, 6, "steel_white", 0.3, 0.7, along_u=True)
        for k in range(3):
            if lod == 0:
                mb.box(W, 0.3, P - 0.2 * (k + 1), W + 0.28 * (k + 1), 1.3, P - 0.2 * (k + 1) + 0.04, "steel_dark")
            else:
                mb.box(W + 0.28 * k, 0.3, P - 0.2 * (k + 1), W + 0.28 * (k + 1), 1.3, P - 0.2 * (k + 1) + 0.04, "steel_dark", skip="z-")
        for yy in (0.3, 1.3):
            mb.tube((W, yy, P - 0.06), (W + 0.86, yy, 0.0), 0.03, 0.03, 4, "steel_dark", 0.3, 0.7, along_u=True)
            mb.tube((W, yy, P + 1.0), (W + 0.86, yy, 0.95), 0.022, 0.022, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7, along_u=True)
            mb.tube((W + 0.84, yy, 0.0), (W + 0.84, yy, 0.95), 0.022, 0.022, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7)
            mb.tube((W + 0.02, yy, P), (W + 0.02, yy, P + 1.0), 0.022, 0.022, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7)
        mb.tube((W - 0.04, 1.3, P + 1.0), (W - 0.04, Dp - 0.08, P + 1.0), 0.022, 0.022, 4, "steel_dark", 0.3, 0.7, along_u=True)
        mb.tube((W - 0.04, 0.08, P + 1.0), (W - 0.04, 0.3, P + 1.0), 0.022, 0.022, 4, "steel_dark", 0.3, 0.7, along_u=True)
        for k in range(3):
            fx = 1.85 + 0.2 * k
            mb.tube((fx, -0.06, P + 0.55), (fx, -0.24, P + 1.0), 0.03, 0.03, 6, "steel_dark", 0.3, 0.7, cap0=True)
        mb.box(0.15, Dp - 0.6, P, 1.4, Dp - 0.08, P + 0.45, "steel_dark", skip="z-", vr=(P, P + 1))
        mb.box(0.12, Dp - 0.63, P + 0.45, 1.43, Dp - 0.08, P + 0.49, "steel_white")
    if lod == 0:
        for k in range(3):
            fx = 1.85 + 0.2 * k
            mb.tube((fx, -0.13, P + 0.75), (fx, -0.5, P + 1.75), 0.012, 0.012, 5, "steel_white", 0.3, 0.7, cap1=True)
            mb.tube((fx, -0.28, P + 1.15), (fx, -0.48, P + 1.7), 0.032, 0.022, 6, "text_post", 0.1, 0.9, uoff=0.01, us=0.3, cap1=True, cap0=True)
        for k in range(2):
            ex = W - 0.35 - k * 0.25
            mb.tube((ex, Dp - 0.25, P), (ex, Dp - 0.25, P + 0.5), 0.075, 0.075, 8, "text_post", 0.1, 0.9, uoff=0.01, us=0.17, cap1=True)
            mb.tube((ex, Dp - 0.25, P + 0.5), (ex, Dp - 0.25, P + 0.6), 0.025, 0.02, 6, "steel_dark", 0.4, 0.6, cap1=True)
    return mb


def marshal_extras(ml):
    mb = MB()
    mb.quad((-0.162, 0.34, 2.04), (-0.162, -0.34, 2.04), (-0.162, -0.34, 2.72), (-0.162, 0.34, 2.72), "panel_off")
    return {"marshal_light_panel": (mb, [ml], None)}


def flag_pole(lod):
    mb = MB()
    n = [12, 8, 5][lod]
    mb.box(-0.35, -0.35, 0, 0.35, 0.35, 0.15, "floor", skip="z-", vr=(0, 1))
    mb.tube((0, 0, 0.15), (0, 0, 8.0), 0.055, 0.03, n, "steel_white", 0.05, 0.95, cap1=True)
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


def gantry_extras(ms, me):
    out = {}
    for i, yc in enumerate(LIGHT_Y):
        mb = MB()
        for z in (5.5, 5.8):
            disc(mb, -0.745, yc, z, 0.12, 12, "start_led")
        out["start_light_%d" % (i + 1)] = (mb, [ms], None)
    mb = MB()
    mb.quad((-0.425, 2.25, 7.5), (-0.425, -2.25, 7.5), (-0.425, -2.25, 9.19), (-0.425, 2.25, 9.19), "timing")
    out["timing_display"] = (mb, [me], None)
    return out


def main(render_only=None, do_render=True):
    fam = Family("buildings")
    mB = material("env_buildings", "buildings")
    mF = material("env_fence", "fence", alpha=True, two_sided=True, normal=False, blend=True, vcol=False)
    mE = material("env_emissive", "emissive", emission=True, normal=False, vcol=False)
    mS = material("start_light", "emissive", normal=False, vcol=False)
    mL = material("lamp_lens", "emissive", normal=False, vcol=False)
    mFl = material("env_flag", "flag", two_sided=True, orm=False, rough=0.8, vcol=False)
    hero = dict(pivot="start end on the ground, front on local Y=0 facing -Y (toward pit lane / track), body extends to +Y", tile="single building, +X along the track")
    big = dict(dist=2.5, samples=16, strength=0.75)
    fam.add("pit_building", pit_building, [mB, mE], col=[(0, 0, 0, 72, 14, 9.7), (72, 0, 0, 84, 14, 19.1)], info=hero, ao=big)
    fam.add("pit_wall", pit_wall, [mB, mF, mE], col=[(0, 0, 0, 84, 0.3, 1.0)],
            ao=dict(dist=1.0), bevel=0.01,
            info=dict(pivot="start end on the ground; -Y face of the wall (with the fence) faces the track, timing stands on +Y (pit lane) side; sits about 16 m in front (-Y) of pit_building", tile="single 84 m piece"))
    fam.add("grandstand", grandstand, [mB, mL], col=[(0, 0, 0, 40, 14, 3.0), (0, 3.8, 0, 40, 14, 4.5), (0, 7.0, 0, 40, 14, 6.2), (0, 10.2, 0, 40, 14.5, 12.2)], info=hero, ao=dict(dist=1.5, samples=12, strength=0.75))
    fam.add("floodlight", floodlight, [mB, mL], ao=dict(dist=0.8), bevel=0.012, col=[(-0.9, -0.9, 0, 0.9, 0.9, 0.5), (-0.42, -0.42, 0.5, 0.42, 0.42, 30)],
            info=dict(pivot="pole base centre on the ground; lamp bank aims toward -Y", tile="single prop"))
    fam.add("start_gantry", start_gantry, [mB, mL], col=[(-0.7, -SPAN / 2 - 0.7, 0, 0.7, -SPAN / 2 + 0.7, 7.3), (-0.7, SPAN / 2 - 0.7, 0, 0.7, SPAN / 2 + 0.7, 7.3)],
            extras=lambda: gantry_extras(mS, mE), ao=dict(dist=0.8), bevel=0.012,
            info=dict(pivot="track centre on the ground under the beam; beam spans local Y (%.0f m between column centres); lights and timing display face -X toward cars approaching in +X" % SPAN, tile="single prop; span set by SPAN in build_buildings.py"))
    fam.add("marshal_post", marshal_post, [mB, mF], col=[(0, 0, 0, 2.6, 1.8, 0.6), (0, 1.7, 0.6, 2.6, 1.8, 2.6), (2.6, 0.3, 0, 3.45, 1.3, 0.3)], extras=lambda: marshal_extras(mL), ao=dict(dist=1.0), bevel=0.008, bevel1=False,
            info=dict(pivot="front-left corner on the ground; open front faces -Y (track)", tile="single prop"))
    fam.add("flag_pole", flag_pole, [mB], ao=dict(dist=0.5), bevel=0.01, bevel1=False, col=[(-0.35, -0.35, 0, 0.35, 0.35, 0.15), (-0.06, -0.06, 0.15, 0.06, 0.06, 8.0)], extras=lambda: flag_cloth(mFl),
            info=dict(pivot="pole base centre on the ground; flag flies toward +X", tile="single prop"))
    st = fam.stats()
    for k, v in st.items():
        print("STAT", k, v["tris"], v["dims"], v["extras"])
    fam.export()
    if do_render:
        shots = {
            "pit_building": dict(car=(22, -7, 0), cam=(-28, -48, 9), target=(44, 4, 7), lens=28, verge=False, **{"with": [("pit_wall", (0, -16, 0))]},
                                 close_cam=(3, -10, 1.8), close_target=(13, 0, 3.4), close_lens=28),
            "pit_building_rear": dict(car=(50, 20, 0), cam=(30, 40, 4), target=(66, 14, 5), lens=28, verge=False),
            "pit_wall": dict(car=(9, 4.0, 0), cam=(-1.5, 8.5, 2.2), target=(12, 0.5, 1.5), lens=28,
                             close_cam=(5.4, 4.0, 1.9), close_target=(3.2, 0.6, 1.55), close_lens=35),
            "grandstand": dict(car=(10, -6, 0), cam=(-16, -30, 4), target=(20, 6, 6.5), lens=28,
                               close_cam=(3.5, -0.5, 7.5), close_target=(9, 6, 5.5), close_lens=30),
            "floodlight": dict(car=(3, -4, 0), cam=(-20, -40, 1.8), target=(0, 0, 16), lens=30,
                               close_cam=(-5, -9, 25), close_target=(0, -0.5, 30.5), close_lens=45),
            "start_gantry": dict(car=(-10, 1.5, 0), cam=(-24, -4, 1.6), target=(0, 0, 4.6), lens=30,
                                 close_cam=(-7, 1.2, 3.6), close_target=(-0.6, 0, 6.6), close_lens=40),
            "marshal_post": dict(car=(4.2, -4.5, 0), cam=(-3.8, -6.2, 1.7), target=(1.5, 0.9, 1.4), lens=32,
                                 close_cam=(-0.9, -2.3, 1.9), close_target=(1.2, 0.5, 1.5), close_lens=32),
            "flag_pole": dict(car=(2.5, -3.5, 0), cam=(-6, -15, 1.7), target=(1.0, 0, 4.2), lens=30,
                              close_cam=(-1.5, -5.5, 6.2), close_target=(1.2, 0, 7.1), close_lens=45),
        }
        render_family(fam, shots, render_only)
    fam.save()


if __name__ == "__main__":
    main()
