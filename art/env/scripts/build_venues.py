import os
import sys
import math

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_buildings as bb
from build_buildings import (X, NX, Y, NY, G, TW, D, H0, GD, FW, DH, FZ, DX0, PAD_D, HY0, HD, ZV,
                             wall_f, wall_b, wall_r, wall_l, band_f, band_b, band_r, band_l, glass_f, glass_b, glass_r, glass_l,
                             down, up, taper_beam, rail, skirt_line, skirt_rect, door_frame, hvac, seat, seat_strip,
                             shrubs, tree, umbrella, truck, street_light, gatehouse, pit_deck, gd_boxes)
from envlib import MB, Family, material, trans
from atlas_layout import R
from mathutils import Matrix, Vector

NM, NS = 14, 8
LM, LS = NM * G, NS * G
XTM, XTS = LM + TW, LS + TW
M_BY = -1.3
M_ROOF = (-2.8, D + 0.8, 9.6, 8.7, 0.3)
M_CR0, M_CR1 = 12.2, 15.4
S_PT, S_CZ = 5.75, 4.1
S_F1, S_C1, S_CY = 7.8, 10.75, 7.2
PW = {"pit_wall_m": (90.0, 6, 1.0), "pit_wall_s": (54.0, 3, 3.0)}
PAD_M = dict(length=XTM, garages=NM, units=[(3.5, 27.0, 2, "wall", 2.6), (33.5, 27.0, 3, "cladding", 3.2), (63.5, 27.0, 2, "garage_wall", 2.0)],
             trucks=[(6.0, 39.5), (28.0, 39.5), (66.0, 39.5), (46.0, 43.2)], gates=[(0.6, 4.6), (XTM - 4.6, XTM - 0.6)])
PAD_S = dict(length=XTS, garages=NS, units=[(4.5, 24.0, 2, "wall", 2.4), (33.0, 21.0, 1, "steel_dark", 1.8)],
             trucks=[(5.0, 39.5), (33.0, 43.2)], gates=[(0.6, 4.6)])
ROWS, RISE, TREAD, Z0, Y0, GDP = 16, 0.42, 0.8, 2.0, 0.6, 18.0
TOP = Z0 + ROWS * RISE
YB = Y0 + ROWS * TREAD
VOM_ROWS = (6, 10)
SMALL = dict(GL=24.0, blocks=[(1.2, 21), (12.7, 21)], voms=(12.0,), aisles=(0.6, 12.0, 23.4), gates=(6.0, 18.0), led=False)
LARGE = dict(GL=64.0, blocks=[(0.9, 23), (13.7, 22), (26.0, 24), (39.3, 22), (51.6, 23)], voms=(13.05, 25.35, 38.65, 50.95),
             aisles=(0.45, 13.05, 25.35, 38.65, 50.95, 63.55), gates=(7.0, 20.0, 32.0, 44.0, 57.0), led=True)
SM_ROOF = (18.6, 1.6, 11.6, 13.3, 1.5, 0.25)
LG_ROOF = (18.6, -0.8, 18.3, 20.1, 2.2, 0.3)
LG_B1, LG_B2 = 12.4, 15.8


def garage_front(mb, n, lod, plate_y, plate_z):
    lg = n * G
    for g in range(n):
        x = g * G
        door_frame(mb, x, lod)
        a = x - DX0 if g else 0.0
        wall_f(mb, a, x + DX0, 0.0, 0.0, DH, "wall")
        mb.panel((0, plate_y - 0.045, 0), X, x + 2.58, x + 3.42, plate_z, plate_z + 0.78, "garage_%d" % (g + 1), fit=True)
        if lod < 2:
            mb.box(x + 2.54, plate_y - 0.04, plate_z - 0.04, x + 3.46, plate_y, plate_z + 0.82, "steel_dark", skip="y+")
        skirt_line(mb, (a, 0.0), (x + DX0, 0.0), (0, -1), 0.45, FZ + 0.03)
    wall_f(mb, lg - DX0, lg, 0.0, 0.0, DH, "wall")


def footing(mb, lg, xt):
    skirt_line(mb, (lg - DX0, 0.0), (xt, 0.0), (0, -1), 0.45, FZ + 0.03)
    skirt_line(mb, (0.0, 0.0), (0.0, D), (-1, 0), 0.8, 0.035)
    skirt_line(mb, (xt, 0.0), (xt, D), (1, 0), 0.8, 0.035)
    skirt_line(mb, (0.0, D), (xt, D), (0, 1), 0.8, 0.035)
    mb.box(-1.0, -1.5, -0.1, xt + 1.0, 0.0, FZ, "precast", skip="z-y+", vr=(-0.5, 0.5), vtop=(0.1, 0.85))
    mb.box(-0.03, -0.03, 0.0, 0.0, D + 0.03, 0.35, "steel_dark", skip="x+z-", vr=(0, 1))


def end_signs(mb, lod):
    if lod == 2:
        return
    mb.panel((-0.03, 0, 0), NY, -9.85, -2.65, 3.3, 4.2, "text_pitlane", fit=True)
    mb.box(-0.03, 2.6, 3.25, 0.0, 9.9, 4.25, "steel_dark", skip="x-x+")
    mb.box(-0.05, 10.4, 0.36, 0.0, 11.5, 2.2, "steel_dark", skip="x+z-", vr=(0, 2.2))
    mb.panel((-0.03, 0, 0), NY, -2.3, -0.9, 0.5, 2.3, "door", fit=True)
    mb.box(-0.04, 0.82, 0.42, 0.0, 2.38, 2.38, "steel_dark", skip="x+x-")


def rear_bays(mb, n, lod, zt):
    lg = n * G
    for g in range(n):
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
                mb.box(x + 0.4, D, 3.2, x + 0.7, D + 0.07, zt, "galv", skip="y-z-z+", fit=True)
                cz = 5.0
                while cz < zt - 0.4:
                    mb.box(x + 0.37, D, cz, x + 0.73, D + 0.09, cz + 0.06, "steel_dark", skip="y-")
                    cz += 2.0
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
            mb.tube((x + 0.12, D + 0.14, 0.0), (x + 0.12, D + 0.14, zt), 0.11, 0.11, 8 if lod == 0 else 5, "steel_dark", 0.05, 0.95)
    if lod < 2:
        mb.box(0.0, D, 3.3, lg, D + 1.6, 3.42, "steel_white", skip="y-")
        mb.box(0.3, D + 0.02, 3.12, lg - 0.3, D + 0.22, 3.2, "galv", skip="y-", fit=True)


def control_ground(mb, x0, x1, lod):
    zt = H0 - 0.6
    wall_f(mb, x0, x0 + 1.5, 0.0, 0.0, zt, "wall")
    wall_f(mb, x1 - 1.5, x1, 0.0, 0.0, zt, "wall")
    glass_f(mb, x0 + 1.5, x1 - 1.5, 0.0, 0.0, zt, lod, sb=0.3)
    if lod < 2:
        mb.box(x0 + 1.0, -2.6, 3.3, x1 - 1.0, 0.0, 3.5, "steel_dark", skip="y+")
        down(mb, x0 + 1.4, x1 - 1.4, -2.2, -2.05, 3.295, "white_led", mat=1)
        for k in range(5):
            bx = x0 + 1.6 + k * 1.7
            mb.tube((bx, -3.0, FZ), (bx, -3.0, 0.95), 0.08, 0.08, 8 if lod == 0 else 5, "satin", 0.1, 0.9, cap1=True, us=0.3)
        mb.box(x0 + 4.0, 0.27, FZ, x0 + 6.0, 0.3, 2.45, "steel_dark", skip="y+z-", vr=(0, 2.45))
        mb.panel((0, 0.262, 0), X, x0 + 4.08, x0 + 4.98, FZ + 0.03, 2.38, "glass", 0.1, 0.9, mat=2)
        mb.panel((0, 0.262, 0), X, x0 + 5.02, x0 + 5.92, FZ + 0.03, 2.38, "glass", 0.1, 0.9, mat=2)
        for hx in (x0 + 4.9, x0 + 5.06):
            mb.box(hx, 0.2, 0.9, hx + 0.04, 0.26, 1.5, "satin", skip="y+", fit=True)
    wall_r(mb, x1, 0.0, D, 0.0, zt, "wall")
    wall_b(mb, x0, x1, D, 0.0, zt, "wall")


def sides3(x0, x1, y0, y1):
    return ((band_f, glass_f, (x0, x1, y0)), (band_r, glass_r, (x1, y0, y1)), (band_b, glass_b, (x0, x1, y1)))


def sides4(x0, x1, y0, y1):
    return sides3(x0, x1, y0, y1) + ((band_l, glass_l, (x0, y0, y1)),)


def roof_kit(mb, x, y, z, lod, mast=5.0):
    if lod == 0:
        for ax, ay, h in ((x + 1.0, y + 0.6, 3.6), (x + 5.6, y + 3.4, 2.4)):
            mb.tube((ax, ay, z), (ax, ay, z + h), 0.05, 0.02, 6, "galv", 0.1, 0.9, us=0.1)
        mb.truss((x + 6.4, y + 1.2, z), (x + 6.4, y + 1.2, z + mast), 0.45, 0.45, 6, 0, reg="steel_white", rc=0.025, rd=0.014)
        mb.tube((x + 6.4, y + 1.2, z + mast), (x + 6.4, y + 1.2, z + mast + 0.25), 0.12, 0.12, 8, "orange", 0.2, 0.8, cap1=True, us=0.2, uoff=0.1)
        prof = [(0.05, 0.0), (0.4, 0.1), (0.65, 0.32)]
        mb.tube((x + 3.4, y + 0.9, z), (x + 3.4, y + 0.9, z + 0.9), 0.05, 0.05, 6, "galv", 0.1, 0.9, us=0.1)
        mb.push(trans(x + 3.4, y + 0.9, z + 0.9) @ Matrix.Rotation(math.radians(-50), 4, "X"))
        mb.lathe((0, 0, 0), prof, 12, "steel_white", [0.3, 0.5, 0.7])
        mb.lathe((0, 0, 0.012), list(reversed(prof)), 12, "steel_white", [0.7, 0.5, 0.3])
        mb.pop()


def m_under(yy):
    y0, y1, za, zb, th = M_ROOF
    return za + (zb - za) * (yy - y0) / (y1 - y0) - th


def pit_building_m(lod):
    mb = MB(6 if lod == 0 else 0)
    mb.gm = 2
    if lod < 2:
        mb.cm = 4
    lg, xt, by = LM, XTM, M_BY
    ry0, ry1, rza, rzb, rth = M_ROOF
    garage_front(mb, NM, lod, by, H0 - 0.29)
    footing(mb, lg, xt)
    mb.panel((0, 0, 0), X, 0, lg, DH, H0 - 0.2, "steel_dark", 0.1, 0.9)

    mb.box(0.0, by, H0 - 0.2, lg, by + 0.18, H0 + 0.4, "steel_white")
    down(mb, 0.0, lg, by + 0.18, 0.0, H0 - 0.18, "wall", v0=0.0, v1=0.5)
    mb.deck(0.0, lg, by + 0.18, 1.0, H0 + 0.05, "paving", step=1.0, v0=0.1, v1=0.9)
    mb.panel((0, 0, 0), NY, 0, -by - 0.18, H0 - 0.18, H0 + 0.05, "steel_white", 0.3, 0.7)
    mb.panel((lg, by + 0.18, 0), Y, 0, -by - 0.18, H0 - 0.18, H0 + 0.05, "steel_white", 0.3, 0.7)
    if lod < 2:
        down(mb, 0.3, lg - 0.3, by + 0.3, by + 0.42, H0 - 0.185, "white_led", mat=1)
        mb.panel((0, by + 0.1, 0), X, 0.05, lg - 0.05, H0 + 0.4, H0 + 1.12, "glass", 0.1, 0.5, mat=5)
        mb.panel((0, by + 0.11, 0), NX, -(lg - 0.05), -0.05, H0 + 0.4, H0 + 1.12, "glass", 0.1, 0.5, mat=5)
        rr = 0.028 if lod == 0 else 0.05
        mb.tube((0.05, by + 0.105, H0 + 1.14), (lg - 0.05, by + 0.105, H0 + 1.14), rr, rr, 6 if lod == 0 else 4, "cladding", 0.3, 0.7, along_u=True)
        mb.panel((0.03, 0, 0), NY, -1.0, -(by + 0.2), H0 + 0.05, H0 + 1.12, "glass", 0.1, 0.5, mat=5)
        mb.panel((0.04, 0, 0), Y, by + 0.2, 1.0, H0 + 0.05, H0 + 1.12, "glass", 0.1, 0.5, mat=5)

    zs, zg = H0 + 0.05, 7.6
    x = 0.0
    while x < lg - 1e-6:
        xa, xb = x, min(x + 2 * G, lg)
        pa = xa + (0.6 if xa == 0.0 else 1.0)
        pb = xb - (0.6 if xb >= lg - 1e-6 else 1.0)
        wall_f(mb, xa, pa, 1.0, zs, zg, "cladding")
        wall_f(mb, pb, xb, 1.0, zs, zg, "cladding")
        glass_f(mb, pa, pb, 1.0, zs, zg, lod)
        if lod < 2 and xa > 0.0:
            mb.box(xa - 0.03, by + 0.3, zs, xa + 0.03, 1.0, zs + 1.95, "satin", skip="z-y+", fit=True)
        x = xb
    band_f(mb, 0.0, lg, 1.0, zg, m_under(1.0) + 0.02, "cladding")

    mb.slab(-1.2, lg, ry0, ry1, rza, rzb, rth, "roof", "wall", "steel_white", step=1.0 if lod < 2 else 8.05, vb=(0.0, 0.5))
    mb.box(-1.3, ry0 - 0.14, rza - 0.55, lg, ry0, rza + 0.06, "steel_dark", skip="x+", vr=(0, 1))
    mb.box(-1.2, ry1, rzb - 0.3, lg, ry1 + 0.14, rzb - 0.08, "galv", skip="y-", fit=True)
    for g in range(NM + 1):
        cx = min(max(g * G, 0.2), lg - 0.2)
        if lod < 2:
            taper_beam(mb, cx, 1.0, ry0 + 0.2, m_under(1.0), m_under(ry0 + 0.2), 0.7, 0.16, 0.08)
            if g < NM:
                down(mb, cx + 2.8, cx + 3.2, -0.6, -0.2, m_under(-0.2) - 0.012, "white_led", mat=1)

    wall_l(mb, 0.0, 0.0, D, 0.0, H0, "wall")
    band_l(mb, 0.0, 1.0, D, H0, H0 + 0.65)
    glass_l(mb, 0.0, 1.0, D, H0 + 0.65, zg, lod)
    mb.poly([(0.0, D, zg), (0.0, 1.0, zg), (0.0, 1.0, m_under(1.0) + 0.02), (0.0, D, m_under(D) + 0.02)], "cladding", lambda p: (p[1], 0.03 + 0.44 * (p[2] - zg) / 1.6))
    end_signs(mb, lod)

    zr = m_under(D) + 0.02
    wall_b(mb, 0.0, lg, D, 0.0, H0, "wall")
    mb.panel((0, D, 0), NX, -lg, 0.0, H0, H0 + 1.0, "cladding", 0.02, 0.98)
    glass_b(mb, 0.0, lg, D, H0 + 1.0, 7.4, lod)
    mb.panel((0, D, 0), NX, -lg, 0.0, 7.4, zr, "cladding", 0.1, 0.9)
    rear_bays(mb, NM, lod, zr - 0.1)

    control_ground(mb, lg, xt, lod)
    for put_band, put_glass, args in sides3(lg, xt, 0.0, D):
        put_band(mb, *args, H0 - 0.6, 4.9, "cladding")
        put_glass(mb, *args, 4.9, 8.4, lod)
        put_band(mb, *args, 8.4, 9.3, "cladding")
        put_glass(mb, *args, 9.3, 10.8, lod)
        put_band(mb, *args, 10.8, M_CR0, "cladding")
    mb.box(lg + 0.02, -0.4, 8.38, xt + 0.4, D + 0.4, 8.64, "steel_white", vr=(8.1, 9.1))
    wall_l(mb, lg, 0.0, 1.0, H0, m_under(1.0), "wall")
    wall_l(mb, lg, 0.0, D, 8.4, M_CR0, "wall")
    if lod < 2:
        mb.panel((0, -0.03, 0), X, lg + 0.6, lg + 9.4, 10.95, 12.05, "text_control", fit=True)
    rx0, rx1, cy0, cy1 = lg - 0.9, xt + 0.9, -1.4, D + 0.3
    mb.box(rx0 - 0.15, cy0 - 0.15, M_CR0 - 0.12, rx1 + 0.15, cy1 + 0.15, M_CR0 + 0.28, "steel_white", vr=(M_CR0 - 0.5, M_CR0 + 0.5))
    mb.gm = 3
    for put_band, put_glass, args in sides4(rx0, rx1, cy0, cy1):
        put_band(mb, *args, M_CR0 + 0.28, M_CR0 + 1.0, "cladding")
        put_glass(mb, *args, M_CR0 + 1.0, M_CR1 - 0.5, lod, fin=1.5)
        put_band(mb, *args, M_CR1 - 0.5, M_CR1, "cladding")
    mb.gm = 2
    zt = M_CR1 + 0.3
    mb.box(rx0 - 1.0, cy0 - 1.2, M_CR1, rx1 + 1.0, cy1 + 0.6, zt, "steel_white", skip="z+")
    mb.deck(rx0 - 1.0, rx1 + 1.0, cy0 - 1.2, cy1 + 0.6, zt, "roof", step=1.0 if lod < 2 else 16.0)
    if lod < 2:
        hvac(mb, lg + 1.0, 8.0, zt + 0.15, lod)
        hvac(mb, lg + 4.2, 8.0, zt + 0.15, lod)
        ex0, ex1, ey0, ey1 = rx0 - 0.8, rx1 + 0.8, cy0 - 1.0, cy1 + 0.4
        for (xa, ya, xb, yb) in ((ex0, ey0, ex1, ey0), (ex1, ey0, ex1, ey1), (ex1, ey1, ex0, ey1), (ex0, ey1, ex0, ey0)):
            rail(mb, (xa, ya, zt), (xb, yb, zt), 1.1, lod, step=2.5)
    roof_kit(mb, lg + 1.0, 1.0, zt, lod, 5.5)
    return mb


def pit_boxes(n, top):
    lg = n * G
    out = []
    for g in range(n + 1):
        out.append((max(g * G - DX0, 0.0), 0.0, 0.0, min(g * G + DX0, lg), FW, H0))
        out.append((max(g * G - 0.15, 0.0), FW, 0.0, min(g * G + 0.15, lg), GD - 0.7, H0))
    out.append((0.0, GD - 0.7, 0.0, lg, D, H0))
    out.append((lg, 0.0, 0.0, lg + TW, D, top))
    return out


def s_canopy(yy):
    return 8.25 - 0.4 * (yy - 2.4) / 9.0 - 0.14


def pit_building_s(lod):
    mb = MB(6 if lod == 0 else 0)
    mb.gm = 2
    if lod < 2:
        mb.cm = 4
    lg, xt, pt, cz = LS, XTS, S_PT, S_CZ
    zd = H0 + 0.05
    garage_front(mb, NS, lod, 0.0, 4.6)
    footing(mb, lg, xt)
    mb.panel((0, 0, 0), X, 0, lg, DH, cz, "steel_dark", 0.1, 0.9)
    wall_f(mb, 0.0, lg, 0.0, cz, pt, "wall")
    mb.box(0.0, -1.6, cz, lg, 0.0, cz + 0.12, "steel_white", skip="y+")
    for g in range(NS + 1):
        cx = min(max(g * G, 0.15), lg - 0.15)
        if lod < 2:
            r = 0.018 if lod == 0 else 0.035
            mb.tube((cx, -0.02, 5.5), (cx, -1.5, cz + 0.12), r, r, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7, along_u=True)
            if g < NS:
                down(mb, cx + 2.5, cx + 3.5, -0.95, -0.8, cz - 0.008, "white_led", mat=1)
    mb.box(-0.04, -0.04, pt, lg, 0.29, pt + 0.06, "steel_white")
    mb.box(-0.04, 0.29, pt, 0.29, D + 0.04, pt + 0.06, "steel_white", skip="y-")
    mb.box(0.29, D - 0.29, pt, lg, D + 0.04, pt + 0.06, "steel_white", skip="x-")
    wall_b(mb, 0.25, lg, 0.25, zd, pt, "wall")
    wall_r(mb, 0.25, 0.25, D - 0.25, zd, pt, "wall")
    wall_f(mb, 0.25, lg, D - 0.25, zd, pt, "wall")
    mb.deck(0.25, lg, 0.25, D - 0.25, zd, "paving", step=1.0 if lod < 2 else 6.0, v0=0.1, v1=0.9)
    wall_l(mb, 0.0, 0.0, D, 0.0, pt, "wall")
    wall_b(mb, 0.0, lg, D, 0.0, pt, "wall")
    end_signs(mb, lod)
    rear_bays(mb, NS, lod, pt)

    cx0, cx1, cy0, cy1 = 12.0, 36.0, 3.6, 10.6
    mb.slab(cx0 - 0.8, cx1 + 0.8, cy0 - 1.2, cy1 + 0.8, 8.25, 7.85, 0.14, "roof", "wall", "steel_white", step=1.0 if lod < 2 else 9.0, vb=(0.0, 0.5))
    for py in (cy0, cy1):
        for px in (cx0, 24.0, cx1):
            pr = [0.07, 0.09, 0.14][lod]
            mb.tube((px, py, zd), (px, py, s_canopy(py) - 0.2), pr, pr, [10, 6, 4][lod], "steel_white", 0.05, 0.95)
        if lod < 2:
            mb.box(cx0 - 0.6, py - 0.07, s_canopy(py) - 0.24, cx1 + 0.6, py + 0.07, s_canopy(py + 0.07) - 0.01, "steel_white", skip="z+", vr=(0.2, 0.8))
    if lod < 2:
        rail(mb, (0.1, 0.12, pt + 0.06), (lg - 0.1, 0.12, pt + 0.06), 0.36, lod, step=2.0, reg="galv")
        for px in (cx0, 24.0, cx1):
            taper_beam(mb, px, cy1, cy0 - 1.1, s_canopy(cy1) - 0.01, s_canopy(cy0 - 1.1) - 0.01, 0.24, 0.1, 0.05)
            mb.box(px - 0.5, 6.9, s_canopy(7.2) - 0.31, px + 0.5, 7.5, s_canopy(7.2) - 0.25, "steel_dark")
            down(mb, px - 0.44, px + 0.44, 6.96, 7.44, s_canopy(7.2) - 0.316, "white_led", mat=1)
        for by, bxs in ((5.6, (13.5, 18.5, 25.5, 30.5)), (8.4, (13.5, 18.5, 25.5, 30.5))):
            for bx in bxs:
                mb.box(bx, by, zd + 0.38, bx + 3.6, by + 0.42, zd + 0.46, "steel_white")
                for lx in (bx + 0.3, bx + 3.2):
                    mb.box(lx, by + 0.05, zd, lx + 0.1, by + 0.37, zd + 0.38, "steel_dark", skip="z-z+", vr=(0, 1))
        hvac(mb, 2.0, 9.6, zd + 0.15, lod)
        hvac(mb, 5.2, 9.6, zd + 0.15, lod)
        mb.box(40.0, 8.2, zd, 45.0, 11.6, zd + 1.7, "cladding", skip="z-", vtop=(0.1, 0.9), vr=(0, 1.2))
        mb.panel((0, 8.19, 0), X, 40.5, 42.5, zd + 0.25, zd + 1.45, "door", fit=True)

    control_ground(mb, lg, xt, lod)
    f1, c1, cy = S_F1, S_C1, S_CY
    for put_band, put_glass, args in sides3(lg, xt, 0.0, D):
        put_band(mb, *args, H0 - 0.6, 4.9, "cladding")
        put_glass(mb, *args, 4.9, 6.9, lod)
        put_band(mb, *args, 6.9, f1 - 0.1, "cladding")
    wall_l(mb, lg, 0.25, D - 0.25, zd, pt, "wall")
    wall_l(mb, lg, 0.0, D, pt, f1 - 0.1, "wall")
    if lod < 2:
        mb.panel((0, -0.03, 0), X, lg + 2.0, lg + 8.0, 6.93, 7.68, "text_control", fit=True)
        mb.panel((lg - 0.03, 0, 0), NY, -3.4, -2.4, zd + 0.02, zd + 2.1, "door", fit=True)
        mb.box(lg - 0.05, 2.32, zd, lg, 3.48, zd + 2.18, "steel_dark", skip="x+z-")
    mb.box(lg - 0.3, -0.3, f1 - 0.1, xt + 0.3, D + 0.3, f1 + 0.15, "steel_white", skip="z+", vr=(f1 - 0.5, f1 + 0.5))
    mb.deck(lg - 0.3, xt + 0.3, -0.3, cy, f1 + 0.15, "steel_white", step=7.5, v0=0.2, v1=0.6)
    mb.deck(lg - 0.3, xt + 0.3, cy, D + 0.3, f1 + 0.15, "roof", step=1.0 if lod < 2 else 6.0)
    mb.gm = 3
    for put_band, put_glass, args in sides4(lg, xt, 0.0, cy):
        put_band(mb, *args, f1 + 0.15, f1 + 0.95, "cladding")
        put_glass(mb, *args, f1 + 0.95, c1 - 0.45, lod, fin=1.5)
        put_band(mb, *args, c1 - 0.45, c1, "cladding")
    mb.gm = 2
    mb.box(lg - 0.9, -1.3, c1, xt + 0.9, cy + 0.7, c1 + 0.26, "steel_white", skip="z+")
    mb.deck(lg - 0.9, xt + 0.9, -1.3, cy + 0.7, c1 + 0.26, "roof", step=1.0 if lod < 2 else 9.0)
    if lod < 2:
        hvac(mb, lg + 1.2, 9.6, f1 + 0.3, lod)
        ex0, ex1, ey0, ey1 = lg - 0.15, xt + 0.15, cy + 0.9, D + 0.15
        for (xa, ya, xb, yb) in ((ex1, ey0, ex1, ey1), (ex1, ey1, ex0, ey1), (ex0, ey1, ex0, ey0)):
            rail(mb, (xa, ya, f1 + 0.15), (xb, yb, f1 + 0.15), 1.1, lod, step=2.5)
    roof_kit(mb, lg + 1.0, 0.6, c1 + 0.26, lod, 4.0)
    return mb


def pit_wall_sized(lod, lw, decks, inset):
    mb = MB(6 if lod == 0 else 0)
    mb.cm = 3 if lod < 2 else None
    skirt_line(mb, (0, 0), (lw, 0), (0, -1), 0.35, 0.03)
    skirt_line(mb, (0, 0.3), (lw, 0.3), (0, 1), 0.3, 0.03)
    mb.panel((0, 0, 0), X, 0, lw, 0, 1.0, "wall", 0.03, 0.47)
    mb.panel((lw, 0.3, 0), NX, 0, lw, 0, 1.0, "wall", 0.03, 0.47, uoff=5)
    mb.deck(0, lw, 0, 0.3, 1.0, "steel_white", step=1, v0=0.2, v1=0.6)
    mb.panel((0, 0.3, 0), NY, 0, 0.3, 0, 1.0, "wall", 0.03, 0.47)
    mb.panel((lw, 0, 0), Y, 0, 0.3, 0, 1.0, "wall", 0.03, 0.47)
    mb.loft([[(0, 0.03, 1.0), (0, 0.03, 3.2)], [(lw, 0.03, 1.0), (lw, 0.03, 3.2)]], [0, lw], "fence", [0, 2.2], mat=1, tile_v=True)
    pw = [0.035, 0.05, 0.09][lod]
    for k in range(0, int(lw) + 1, 3 if lod < 2 else 6):
        x = min(max(k, pw), lw - pw)
        mb.box(x - pw, 0.05, 1.0, x + pw, 0.05 + 2 * pw, 3.22, "galv", skip="z-", fit=True)
    tr = [0.03, 0.045, 0.07][lod]
    for z in ((1.03, 3.2) if lod == 0 else (3.2,)):
        mb.tube((0, 0.05 + tr, z), (lw, 0.05 + tr, z), tr, tr, [6, 4, 3][lod], "galv", 0.3, 0.7, us=0.05)
    for g in range(decks):
        pit_deck(mb, g * bb.PW_PITCH + inset, (g + 1) * bb.PW_PITCH - inset, lod, g)
    return mb


def unit(mb, x0, w, floors, reg, ter, lod, seed):
    x1, y0, y1 = x0 + w, HY0, HY0 + HD
    fh = 3.5
    top = FZ + floors * fh + 0.2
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
        mb.box(cxm - 2.4, y0 - ter - 1.8, 2.9, cxm + 2.4, y0 - ter, 3.08, "steel_dark")
        down(mb, cxm - 2.0, cxm + 2.0, y0 - ter - 1.0, y0 - ter - 0.88, 2.895, "flood_led", mat=1)
        mb.box(cxm - 1.0, y0 + 1.17, FZ, cxm + 1.0, y0 + 1.2, 2.4, "steel_dark", skip="y+z-", vr=(0, 2.4))
        mb.box(cxm + 3.2, y0 - ter - 1.2, FZ, cxm + 4.1, y0 - ter - 0.95, 3.0, "steel_dark", skip="z-", vr=(0, 1))
        mb.panel((0, y0 - ter - 1.205, 0), X, cxm + 3.28, cxm + 4.02, 0.5, 2.9, "steel_white", 0.2, 0.8)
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
                umbrella(mb, x0 + 4.0 + k * 6.3, y0 + 3.0 + (k % 2) * 3.0, top + 0.22, lod)
    mb.box(x0 - 0.3, y0 - 0.4, top, x1 + 0.3, y1 + 0.3, top + 0.22, "steel_white", skip="z+")
    mb.deck(x0 - 0.3, x1 + 0.3, y0 - 0.4, y1 + 0.3, top + 0.22, "roof" if floors == 3 else "paving", step=1.0 if lod < 2 else HD)
    if lod < 2:
        hvac(mb, x0 + 4.0, y1 - 2.2, top + 0.34, lod)
        hvac(mb, x0 + 9.0, y1 - 2.2, top + 0.34, lod)


def paddock_sized(lod, cfg):
    mb = MB(6 if lod == 0 else 0)
    mb.gm = 2
    lp, n = cfg["length"], cfg["garages"]
    mb.deck(0.0, lp, 0.0, PAD_D, FZ, "paving", step=1.0 if lod < 2 else 4.0)
    for yy in (2.4, 20.0, 36.4):
        up(mb, 0.0, lp, yy, yy + 0.22, FZ + 0.012, "steel_dark")
    for k, (x0, w, floors, reg, ter) in enumerate(cfg["units"]):
        unit(mb, x0, w, floors, reg, ter, lod, k + 1)
    for tx, ty in cfg["trucks"]:
        truck(mb, tx, ty, lod)
    gated = [False, False]
    for gx0, gx1 in cfg["gates"]:
        gatehouse(mb, gx0, gx1, lod)
        gated[0 if gx0 < lp * 0.5 else 1] = True
    fy = PAD_D - 0.2
    runs = [((0.0, fy, 0), (lp, fy, 0)), ((0.0, 8.2 if gated[0] else 0.3, 0), (0.0, fy, 0)), ((lp, fy, 0), (lp, 8.2 if gated[1] else 0.3, 0))]
    for a, b in runs:
        a = Vector(a)
        b = Vector(b)
        ln = (b - a).length
        mb.loft([[tuple(b + ZV * FZ), tuple(b + ZV * 2.5)], [tuple(a + ZV * FZ), tuple(a + ZV * 2.5)]], [0, ln], "fence", [0, 2.5], mat=3, tile_v=True, both=True)
        cnt = int(ln / (3.0 if lod < 2 else 9.0))
        for k in range(cnt + 1):
            q = a.lerp(b, k / cnt)
            mb.box(q.x - 0.035, q.y - 0.035, FZ, q.x + 0.035, q.y + 0.035, 2.55, "galv", skip="z-", fit=True)
        if lod < 2:
            mb.tube(tuple(a + ZV * 2.5), tuple(b + ZV * 2.5), 0.03, 0.03, 4, "galv", 0.3, 0.7, us=0.05)
    if lod < 2:
        k = 0
        while 8.0 + k * 15.75 < lp - 6.0:
            street_light(mb, 8.0 + k * 15.75, 21.9 if k % 2 else 3.0, lod, arm=-1.4 if k % 2 else 1.4)
            k += 1
        k = 0
        while 6.0 + k * 29.5 < lp - 3.0:
            street_light(mb, 6.0 + k * 29.5, 36.2, lod, arm=1.4)
            k += 1
        k = 0
        while 11.0 + k * 16.0 < lp - 6.0:
            tree(mb, 11.0 + k * 16.0, 17.6, lod, 60 + k + n)
            k += 1
        for x0, w, floors, reg, ter in cfg["units"]:
            tx = x0 + w * 0.5 + 5.5
            mb.box(tx - 0.45, 16.0, FZ, tx + 0.45, 16.25, 3.2, "steel_dark", skip="z-", vr=(0, 1))
            mb.panel((0, 15.995, 0), X, tx - 0.38, tx + 0.38, 1.0, 3.1, "steel_white", 0.2, 0.8)
            for j in range(2):
                umbrella(mb, x0 + 8.0 + j * (w - 13.0), 14.2, FZ, lod)
        for g in range(1 if gated[0] else 0, n, 2):
            bx = g * G + 0.3
            for j in range(2):
                mb.box(bx + j * 0.75, 0.25, FZ, bx + j * 0.75 + 0.65, 1.0, 1.05, "green" if j == 0 else "steel_dark", skip="z-", fit=True)
                mb.box(bx + j * 0.75 - 0.02, 0.22, 1.05, bx + j * 0.75 + 0.67, 1.03, 1.12, "steel_dark")
        for g in range(2, n, 4):
            bx = g * G + 0.4
            mb.box(bx, 0.2, FZ, bx + 1.0, 0.6, 0.9, "galv", skip="z-y-", fit=True)
            mb.tube((bx + 0.5, 0.4, 0.9), (bx + 0.5, 0.4, 0.94), 0.3, 0.3, 8, "steel_dark", 0.4, 0.6, cap1=True)
        for g in range(3, n if lod == 0 else 0, 5):
            bx = g * G + 1.6
            mb.box(bx, 1.3, FZ + 0.9, bx + 2.6, 1.36, FZ + 0.96, "satin", fit=True)
            for j in range(4):
                sx = bx + 0.3 + j * 0.65
                mb.box(sx - 0.12, 1.0, FZ + 0.3, sx + 0.12, 2.3, FZ + 0.75, "red" if j % 2 else "steel_dark", fit=j % 2 == 1)
                for wy in (1.05, 2.25):
                    mb.tube((sx - 0.04, wy, FZ + 0.17), (sx + 0.04, wy, FZ + 0.17), 0.17, 0.17, 8, "tyre", 0.3, 0.7, cap0=True, cap1=True, us=0.1)
                mb.tube((sx, 1.1, FZ + 0.6), (sx, 1.0, FZ + 1.0), 0.02, 0.02, 4, "satin", 0.3, 0.7, us=0.1)
        us = cfg["units"]
        for i in range(len(us) - 1):
            cx = (us[i][0] + us[i][1] + us[i + 1][0]) * 0.5
            mb.box(cx - 1.2, 18.6, FZ, cx + 1.2, 19.2, 0.42, "steel_dark", skip="z-", vr=(0, 1))
            mb.box(cx - 1.3, 18.52, 0.42, cx + 1.3, 19.28, 0.48, "steel_white")
    return mb


def paddock_boxes(cfg):
    out = [(x0, HY0 - 2.4, 0.0, x0 + w, HY0 + HD, FZ + f * 3.5 + 0.2) for x0, w, f, _r, _t in cfg["units"]]
    out += [(tx, ty, 0.0, tx + 16.2, ty + 2.55, 4.0) for tx, ty in cfg["trucks"]]
    out += [(gx0, 1.0, 0.0, gx1, 5.5, 3.3) for gx0, gx1 in cfg["gates"]]
    return out


def bowl(mb, lod, cfg):
    gl, voms = cfg["GL"], cfg["voms"]
    wall_f(mb, 0, gl, 0.0, 0.0, Z0, "wall")
    mb.box(0, 0, Z0, gl, 0.2, Z0 + 1.0, "wall", skip="z-", vr=(Z0 - 0.06, Z0 + 2.2), vtop=(0.05, 0.2))
    mb.box(0.3, -0.05, Z0 + 0.08, gl - 0.3, 0.0, Z0 + 0.92, "steel_dark", skip="y+")
    if lod < 2:
        for hz in (Z0 + 1.0, Z0 + 1.1):
            mb.tube((0.0, 0.1, hz), (gl, 0.1, hz), 0.025, 0.025, 4, "galv", 0.3, 0.7, us=0.05)
    if cfg["led"]:
        mb.panel((0, -0.056, 0), X, 0.4, gl - 0.4, Z0 + 0.14, Z0 + 0.86, "led_band", mat=3)
    if lod < 2:
        for gx in cfg["gates"]:
            mb.box(gx - 1.3, -0.06, 0.0, gx + 1.3, 0.0, 1.9, "steel_dark", skip="y+z-", vr=(0, 1.9))
            if lod == 0:
                for k in range(9):
                    mb.box(gx - 1.2 + k * 0.3 - 0.015, -0.09, 0.1, gx - 1.2 + k * 0.3 + 0.015, -0.06, 1.8, "galv", skip="y+", fit=True)
    mb.deck(0, gl, 0.2, Y0, Z0, "precast", step=1, v0=0.1, v1=0.5)

    def in_vom(sx, i):
        return VOM_ROWS[0] <= i < VOM_ROWS[1] and any(abs(sx + 0.25 - c) < 1.45 for c in voms)

    if lod < 2:
        for i in range(ROWS):
            ya = Y0 + i * TREAD
            z = Z0 + i * RISE
            mb.panel((0, ya, 0), X, 0, gl, z, z + RISE, "precast", 0.0, 0.5)
            mb.quad((0, ya, z + RISE), (gl, ya, z + RISE), (gl, ya + TREAD, z + RISE), (0, ya + TREAD, z + RISE), "precast", 0, 1.0, gl, 0.55)
    else:
        mb.quad((0, Y0, Z0 + RISE), (gl, Y0, Z0 + RISE), (gl, YB, TOP + RISE * 0.5), (0, YB, TOP + RISE * 0.5), "precast", 0, 0.1, gl, 0.5)
    for i in range(ROWS):
        ya = Y0 + i * TREAD
        zt = Z0 + (i + 1) * RISE
        k = i * 2
        for bx, cnt in cfg["blocks"]:
            if lod == 2:
                seat_strip(mb, bx, bx + cnt * 0.5, ya, zt)
                continue
            for s in range(cnt):
                if not in_vom(bx + s * 0.5, i):
                    seat(mb, bx + s * 0.5, ya, zt, 0 if lod == 0 else 2, (k * 11 + i * 17 + (k * i) % 7 + (k // 3) * 5) % 32)
                k += 1
    if lod < 2:
        vy0 = Y0 + VOM_ROWS[0] * TREAD
        vy1 = Y0 + VOM_ROWS[1] * TREAD
        vz0 = Z0 + VOM_ROWS[0] * RISE
        vz1 = vz0 + 2.5
        for j, c in enumerate(voms):
            mb.box(c - 1.4, vy0 + 0.3, vz0, c + 1.4, vy1, vz1, "precast", skip="z-", vr=(vz0, vz0 + 2.5), vtop=(0.1, 0.5))
            mb.panel((0, vy0 + 0.29, 0), X, c - 1.0, c + 1.0, vz0 + 0.02, vz0 + 2.1, "steel_dark", 0.1, 0.9)
            mb.panel((0, vy0 + 0.285, 0), X, c - 0.2, c + 0.2, vz0 + 2.12, vz0 + 2.48, "garage_%d" % (j + 1), fit=True)
            rail(mb, (c - 1.4, vy0 + 0.3, vz1), (c + 1.4, vy0 + 0.3, vz1), 0.9, lod, step=1.4)
    for sx in (0.0, gl):
        left = sx == 0.0
        (wall_l if left else wall_r)(mb, sx, 0.0, GDP, 0.0, Z0, "wall")
        ix = sx + (0.006 if left else -0.006)
        pts = [(ix, Y0, Z0), (ix, YB, TOP), (ix, GDP, TOP), (ix, GDP, Z0)]
        if not left:
            pts.reverse()
        mb.poly(pts, "wall", lambda p: (p[1], 0.04 + 0.44 * (p[2] - Z0) / (TOP - Z0)))
        if lod < 2:
            for i in range(ROWS):
                ya = Y0 + i * TREAD
                z = Z0 + i * RISE
                tri = [(sx, ya, z), (sx, ya, z + RISE), (sx, ya + TREAD, z + RISE)]
                if not left:
                    tri.reverse()
                mb.poly(tri, "precast", lambda p: (p[1], 0.3))
    if lod < 2:
        rail(mb, (0.02, 0.1, Z0 + 1.0), (gl - 0.02, 0.1, Z0 + 1.0), 0.25, lod, step=2.0)
        for ax in cfg["aisles"]:
            segs = [(0, ROWS)] if ax not in voms else [(0, VOM_ROWS[0]), (VOM_ROWS[1], ROWS)]
            for i0, i1 in segs:
                ya2, yb3 = Y0 + 0.4 + i0 * TREAD, min(Y0 + 0.4 + i1 * TREAD, YB - 0.4)
                za2 = Z0 + RISE + i0 * RISE
                zb3 = Z0 + RISE + (yb3 - Y0 - 0.4) * RISE / TREAD
                mb.tube((ax, ya2, za2 + 0.95), (ax, yb3, zb3 + 0.95), 0.025, 0.025, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7, along_u=True)
                cnt = max(1, int((i1 - i0) / (3 if lod == 0 else 5)))
                for k in range(cnt + 1):
                    yy = ya2 + (yb3 - ya2) * k / cnt
                    zz = za2 + (zb3 - za2) * k / cnt
                    mb.tube((ax, yy, zz - 0.05), (ax, yy, zz + 0.95), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7)
        for sx, sgn in ((0.0, -1), (gl, 1)):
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


def rafters(mb, lod, gl, cols, roof, rt, mast, stays):
    ya, yb, za, zb, da, db = roof
    slope = (za - zb) / (ya - yb)
    hw = 0.13 if da < 2.0 else 0.17
    for cx in cols:
        mb.box(cx - hw - 0.07, GDP, 0, cx + hw + 0.07, GDP + 0.57, za + mast, "steel_white", skip="z-y-" if lod else "z-")
        taper_beam(mb, cx, ya, yb, za, zb, da, db, hw)
        if lod < 2:
            tr = 0.045 if lod == 0 else 0.07
            ns = 6 if lod == 0 else 4
            if stays:
                ty = yb + (ya - yb) * 0.36
                mb.tube((cx, GDP + 0.28, za + mast - 0.15), (cx, ty, zb + (ty - yb) * slope + 0.3), tr, tr, ns, "galv", 0.2, 0.8, us=0.1)
                mb.tube((cx, GDP + 0.28, za + mast - 0.15), (cx, GDP + 3.0, 0.4), tr, tr, ns, "galv", 0.2, 0.8, us=0.1)
                mb.box(cx - 0.4, GDP + 2.6, 0.0, cx + 0.4, GDP + 3.4, 0.45, "precast", skip="z-", vr=(0, 1), vtop=(0.1, 0.5))
        if lod == 0:
            mb.box(cx - 0.3, GDP - 0.02, 0.0, cx + 0.3, GDP + 0.65, 0.06, "steel_dark", skip="z-")
    mb.slab(-0.6, gl + 0.6, yb - 0.2, ya + 0.4, zb + rt + 0.02 - 0.2 * slope, za + rt + 0.02 + 0.4 * slope, rt, "roof", "roof", "steel_white", step=1.0 if lod < 2 else 22.0, vb=(0.0, 1.0))
    mb.box(-0.6, ya + 0.4, za + 0.4 * slope - 0.12, gl + 0.6, ya + 0.62, za + 0.4 * slope + 0.16, "galv", skip="y-", fit=True)
    if lod < 2:
        k = 0
        while yb + 1.0 + k * 2.9 < ya - 0.5:
            yy = yb + 1.0 + k * 2.9
            zz = zb + (yy - yb) * slope
            mb.box(-0.4, yy - 0.09, zz - 0.42, gl + 0.4, yy + 0.09, zz + 0.0, "cladding", skip="z+", vr=(zz - 0.5, zz + 0.5))
            k += 1
    return slope


def under_beam(roof, yy):
    ya, yb, za, zb, da, db = roof
    slope = (za - zb) / (ya - yb)
    return zb + (yy - yb) * slope - (da + (db - da) * (ya - yy) / (ya - yb))


def lens_row(mb, lod, xs, roof, yl, drop):
    ya, yb, za, zb, da, db = roof
    slope = (za - zb) / (ya - yb)
    if lod == 2:
        return
    for fx in xs:
        zl = zb + (yl - yb) * slope - drop
        mb.box(fx - 0.62, yl, zl - 0.07, fx + 0.62, yl + 0.5, zl, "steel_white", skip="z+")
        down(mb, fx - 0.56, fx + 0.56, yl + 0.05, yl + 0.45, zl - 0.075, "flood_led", mat=1)


def grandstand_small(lod):
    mb = MB(6 if lod == 0 else 0)
    mb.gm = 2
    mb.cm = 4 if lod < 2 else None
    cfg = SMALL
    gl = cfg["GL"]
    roof = SM_ROOF
    skirt_rect(mb, 0.0, 0.0, gl, GDP, 0.9, 0.035)
    bowl(mb, lod, cfg)
    mb.deck(0, gl, YB, GDP - 0.2, TOP, "precast", step=1, v0=0.1, v1=0.5)
    zw = roof[2] + 0.02
    wall_b(mb, 0, gl, GDP, 0.0, 4.0, "wall")
    mb.panel((0, GDP, 0), NX, -gl, 0, 4.0, 5.2, "cladding", 0.02, 0.98)
    glass_b(mb, 0, gl, GDP, 9.2, 10.4, lod)
    z = 5.2
    while z < 9.2 - 1e-6:
        mb.panel((0, GDP, 0), NX, -gl, 0, z, min(z + 1.2, 9.2), "cladding", 0.02, 0.98)
        z += 1.2
    mb.panel((0, GDP, 0), NX, -gl, 0, 10.4, zw, "cladding", 0.02, 0.98)
    for za, zb in ((TOP, 9.2), (10.4, zw)):
        z = za
        while z < zb - 1e-6:
            h = min(1.2, zb - z)
            mb.panel((0, GDP - 0.2, 0), X, 0, gl, z, z + h, "cladding", 0.02, 0.02 + 0.96 * h / 1.2)
            z += h
    mb.quad((0, GDP - 0.2, 9.2), (gl, GDP - 0.2, 9.2), (gl, GDP - 0.2, 10.4), (0, GDP - 0.2, 10.4), "glass", 0, 0.1, gl, 0.6, mb.gm)
    for sx in (0.0, gl):
        left = sx == 0.0
        (band_l if left else band_r)(mb, sx, YB, GDP, TOP, TOP + 1.15, "cladding")
        ix = sx + (0.12 if left else -0.12)
        (band_r if left else band_l)(mb, ix, YB, GDP - 0.2, TOP, TOP + 1.15, "cladding")
        x0, x1 = (sx, ix) if left else (ix, sx)
        mb.box(x0, YB, TOP + 1.15, x1, GDP, TOP + 1.2, "steel_white", skip="z-")
        (wall_l if left else wall_r)(mb, sx, GDP - 0.2, GDP, TOP + 1.2, zw, "cladding")
    if lod < 2:
        mb.tube((0, YB + 0.12, TOP + 1.05), (gl, YB + 0.12, TOP + 1.05), 0.025, 0.025, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7, along_u=True)
        for k in range(int(gl / 3.0) + 1):
            px = min(max(k * 3.0, 0.03), gl - 0.03)
            if all(abs(px - a) > 0.8 for a in cfg["aisles"]):
                mb.tube((px, YB + 0.12, TOP), (px, YB + 0.12, TOP + 1.05), 0.02, 0.02, 4, "steel_dark", 0.3, 0.7)
    for kx in (2.6, 14.6):
        mb.box(kx, GDP - 2.6, TOP, kx + 6.8, GDP - 0.2, TOP + 2.7, "wall", skip="z-y+", vr=(TOP, TOP + 2.0), vtop=(0.05, 0.45))
        if lod < 2:
            mb.panel((0, GDP - 2.605, 0), X, kx + 0.5, kx + 4.3, TOP + 1.0, TOP + 2.2, "door", fit=True)
            mb.box(kx + 0.4, GDP - 2.68, TOP + 0.92, kx + 4.4, GDP - 2.6, TOP + 1.0, "steel_dark", skip="y+")
            mb.panel((0, GDP - 2.605, 0), X, kx + 5.2, kx + 6.2, TOP + 0.02, TOP + 2.1, "steel_dark", 0.1, 0.9)
            mb.box(kx - 0.1, GDP - 3.5, TOP + 2.4, kx + 6.9, GDP - 2.6, TOP + 2.5, "steel_dark", skip="y+")
            down(mb, kx + 0.6, kx + 4.2, GDP - 3.2, GDP - 3.05, TOP + 2.395, "white_led", mat=3)
    cols = [0.4, 8.13, 15.87, 23.6]
    rafters(mb, lod, gl, cols, roof, 0.3, 0.0, False)
    ya, yb, za, zb, da, db = roof
    mb.box(-0.62, yb - 0.3, zb - 0.32, gl + 0.62, yb - 0.2, zb + 0.5, "steel_white", skip="y+", vr=(0.0, 1.0))
    for cx in cols:
        py = YB + 0.5
        pr = [0.09, 0.11, 0.16][lod]
        mb.tube((cx, py, TOP), (cx, py, under_beam(roof, py) + 0.05), pr, pr, [10, 6, 4][lod], "steel_white", 0.05, 0.95)
        if lod < 2:
            tr = 0.05 if lod == 0 else 0.08
            mb.tube((cx, py, TOP + 2.9), (cx, py - 5.2, under_beam(roof, py - 5.2) + 0.08), tr, tr, 6 if lod == 0 else 4, "steel_white", 0.2, 0.8)
            mb.tube((cx + 0.3, GDP + 0.12, 0.0), (cx + 0.3, GDP + 0.12, za - 0.5), 0.06, 0.06, 6 if lod == 0 else 4, "steel_dark", 0.05, 0.95)
    lens_row(mb, lod, (4.2, 12.0, 19.8), roof, yb + 1.6, da * 0.12 + 0.2)
    return mb


def grandstand_large(lod):
    mb = MB(6 if lod == 0 else 0)
    mb.gm = 2
    mb.cm = 4 if lod < 2 else None
    cfg = LARGE
    gl = cfg["GL"]
    roof = LG_ROOF
    yg = YB + 0.9
    yu = yg - 1.5
    bz0, b1, b2 = TOP + 0.3, LG_B1, LG_B2
    skirt_rect(mb, 0.0, 0.0, gl, GDP, 0.9, 0.035)
    bowl(mb, lod, cfg)
    mb.deck(0, gl, YB, yg, TOP, "precast", step=1, v0=0.1, v1=0.5)
    band_f(mb, 0, gl, yg, TOP, bz0, "cladding")
    glass_f(mb, 0, gl, yg, bz0, b1 - 0.6, lod)
    band_f(mb, 0, gl, yg, b1 - 0.6, b1 - 0.12, "cladding")
    mb.box(-0.02, yu, b1 - 0.12, gl + 0.02, yg + 0.02, b1 + 0.2, "steel_white", skip="y+z+", vr=(b1 - 0.4, b1 + 0.6))
    mb.deck(0, gl, yu, yg + 1.2, b1 + 0.2, "paving", step=1.0, v0=0.1, v1=0.9)
    band_f(mb, 0, gl, yg + 1.2, b1 + 0.2, b1 + 0.55, "cladding")
    glass_f(mb, 0, gl, yg + 1.2, b1 + 0.55, b2 - 0.6, lod)
    band_f(mb, 0, gl, yg + 1.2, b2 - 0.6, b2, "cladding")
    mb.deck(0, gl, yg + 1.2, GDP, b2, "roof", step=1.0)
    if lod < 2:
        mb.panel((0, yu + 0.05, 0), X, 0.05, gl - 0.05, b1 + 0.2, b1 + 1.25, "glass", 0.1, 0.6, mat=2)
        mb.panel((0, yu + 0.06, 0), NX, -(gl - 0.05), -0.05, b1 + 0.2, b1 + 1.25, "glass", 0.1, 0.6, mat=2)
        rr = 0.028 if lod == 0 else 0.05
        mb.tube((0.05, yu + 0.055, b1 + 1.27), (gl - 0.05, yu + 0.055, b1 + 1.27), rr, rr, 6 if lod == 0 else 4, "cladding", 0.3, 0.7, along_u=True)
        down(mb, 0.5, gl - 0.5, yu + 0.5, yu + 0.62, b1 - 0.125, "white_led", mat=3)
        mb.tube((0, yg - 0.12, TOP + 1.05), (gl, yg - 0.12, TOP + 1.05), 0.025, 0.025, 6 if lod == 0 else 4, "steel_dark", 0.3, 0.7, along_u=True)
    wall_b(mb, 0, gl, GDP, 0.0, 4.0, "wall")
    glass_b(mb, 0, gl, GDP, 4.0, 6.6, lod)
    mb.panel((0, GDP, 0), NX, -gl, 0, 6.6, bz0, "wall", 0.03, 0.47)
    glass_b(mb, 0, gl, GDP, bz0, b1 - 0.6, lod)
    band_b(mb, 0, gl, GDP, b1 - 0.6, b1 + 0.55, "cladding")
    glass_b(mb, 0, gl, GDP, b1 + 0.55, b2 - 0.6, lod)
    band_b(mb, 0, gl, GDP, b2 - 0.6, b2, "cladding")
    for sx in (0.0, gl):
        left = sx == 0.0
        put_band, put_glass = (band_l, glass_l) if left else (band_r, glass_r)
        put_band(mb, sx, yg, GDP, TOP, bz0, "cladding")
        put_glass(mb, sx, yg, GDP, bz0, b1 - 0.6, lod)
        put_band(mb, sx, yg, GDP, b1 - 0.6, b1 + 0.2, "cladding")
        put_band(mb, sx, yg + 1.2, GDP, b1 + 0.2, b1 + 0.55, "cladding")
        put_glass(mb, sx, yg + 1.2, GDP, b1 + 0.55, b2 - 0.6, lod)
        put_band(mb, sx, yg + 1.2, GDP, b2 - 0.6, b2, "cladding")
    cols = [0.4 + k * 7.9 for k in range(9)]
    rt = 0.45
    slope = rafters(mb, lod, gl, cols, roof, rt, 4.2, True)
    ya, yb, za, zb, da, db = roof
    mb.box(-0.3, yg + 1.45, b2 + 0.02, gl + 0.3, yg + 1.95, b2 + 0.75, "steel_white", skip="z-", vr=(b2, b2 + 1.0))
    for cx in cols:
        if lod < 2:
            ys = 8.2
            pr = 0.1 if lod == 0 else 0.13
            mb.tube((cx, yg + 1.7, b2 + 0.05), (cx, ys, under_beam(roof, ys) + 0.1), pr, pr, 8 if lod == 0 else 4, "steel_white", 0.05, 0.95)
    mb.box(-0.62, yb - 0.36, zb - 0.95, gl + 0.62, yb - 0.2, zb + rt + 0.12, "steel_dark", skip="y+", vr=(0.0, 1.0))
    mb.panel((0, yb - 0.37, 0), X, 0.2, gl - 0.2, zb - 0.8, zb - 0.08, "led_band", mat=3)
    mb.box(-0.6, yb - 0.5, zb - 0.92, gl + 0.6, yb - 0.36, zb - 0.82, "galv", skip="y+", fit=True)
    mb.box(-0.62, yb - 0.2, zb - 0.95, gl + 0.62, yb - 0.14, zb - 0.3, "steel_dark", skip="y-")
    xs = [4.35 + k * 7.9 for k in range(8)]
    lens_row(mb, lod, xs, roof, yb + 2.2, 0.55)
    lens_row(mb, lod, xs, roof, yb + 8.8, 1.25)
    if lod < 2:
        for i in range(len(cols) - 1):
            xa = cols[i] + 0.2
            if i % 2 == 1:
                mb.box(xa + 2.3, GDP, 0, xa + 5.1, GDP + 0.06, 2.4, "steel_dark", skip="z-y-", vr=(0, 2.4))
                mb.box(xa + 1.9, GDP, 2.6, xa + 5.5, GDP + 1.4, 2.76, "steel_white", skip="y-")
    return mb


def stand_boxes(gl, top):
    return [(0, 0, 0, gl, 18, 3.0), (0, 3.8, 0, gl, 18, 4.5), (0, 7.0, 0, gl, 18, 6.2), (0, 10.2, 0, gl, 18.6, top)]


def main():
    fam = Family("venues")
    mB = material("env_buildings", "buildings")
    mG = material("env_glass", "buildings", rough=0.1)
    mGR = material("env_glass_room", "buildings", rough=0.1)
    mGB = material("env_glass_rail", "buildings", rough=0.1)
    mFr = material("env_frond", "frond", alpha=True, two_sided=True, normal=False, orm=False, rough=0.8, cutoff=0.35, vcol=False)
    mF = material("env_fence", "fence", alpha=True, two_sided=True, normal=False, blend=True, vcol=False)
    mE = material("env_emissive", "emissive", emission=True, normal=False, vcol=False)
    mL = material("lamp_lens", "emissive", normal=False, vcol=False)
    mC = material("env_contact", "contact", alpha=True, two_sided=False, normal=False, orm=False, rough=1.0, blend=True, vcol=False)
    hero = dict(pivot="start end on the ground, front on local Y=0 facing -Y (toward pit lane / track), body extends to +Y", tile="single building, +X along the track")
    big = dict(dist=2.5, samples=16, strength=0.7)
    stand_ao = dict(dist=1.2, samples=12, strength=0.45)
    wall_info = lambda lw, note: dict(pivot="start end on the ground; -Y face of the wall (with the fence) faces the track, team stands on +Y (pit lane) side; " + note, tile="single %d m piece" % lw)
    pad_info = lambda lp: dict(pivot="its pit building's pivot moved 12.5 m back (local Y=0 is the building's rear face); spans X 0 to %.0f m and extends to +Y 47.4 m" % lp, tile="single piece behind its pit building")
    cols = {
        "pit_building_m": pit_boxes(NM, M_CR0),
        "pit_building_s": pit_boxes(NS, S_F1),
        "pit_wall_m": [(0, 0, 0, PW["pit_wall_m"][0], 0.3, 1.0)],
        "pit_wall_s": [(0, 0, 0, PW["pit_wall_s"][0], 0.3, 1.0)],
        "paddock_m": paddock_boxes(PAD_M),
        "paddock_s": paddock_boxes(PAD_S),
        "grandstand_small": stand_boxes(SMALL["GL"], SM_ROOF[2]),
        "grandstand_large": stand_boxes(LARGE["GL"], LG_B2),
    }
    only = [a for a in (os.environ.get("ENV_ASSETS") or "").split(",") if a]
    want = lambda a: not only or a in only
    pit_mats = [mB, mE, mG, mGR, mC, mGB]
    if want("pit_building_m"):
        fam.add("pit_building_m", pit_building_m, pit_mats, col=cols["pit_building_m"], info=hero, ao=big, bevel=0.025, segments=2)
    if want("pit_building_s"):
        fam.add("pit_building_s", pit_building_s, pit_mats, col=cols["pit_building_s"], info=hero, ao=big, bevel=0.025, segments=2)
    for name, (lw, decks, inset) in PW.items():
        if want(name):
            fam.add(name, lambda lod, a=(lw, decks, inset): pit_wall_sized(lod, *a), [mB, mF, mE, mC], col=cols[name], ao=dict(dist=1.0), bevel=0.015,
                    info=wall_info(lw, "%d decks of %.0f m centred between multiples of 14 m, so the gaps stay centred on multiples of 14 m" % (decks, bb.PW_PITCH - 2 * inset)))
    for name, cfg in (("paddock_m", PAD_M), ("paddock_s", PAD_S)):
        if want(name):
            fam.add(name, lambda lod, c=cfg: paddock_sized(lod, c), [mB, mL, mG, mF, mFr], col=cols[name], ao=big, bevel=0.02, info=pad_info(cfg["length"]))
    stand_mats = [mB, mL, mG, mE, mC]
    if want("grandstand_small"):
        fam.add("grandstand_small", grandstand_small, stand_mats, col=cols["grandstand_small"], info=hero, ao=stand_ao, bevel=0.02)
    if want("grandstand_large"):
        fam.add("grandstand_large", grandstand_large, stand_mats, col=cols["grandstand_large"], info=hero, ao=stand_ao, bevel=0.02)
    st = fam.stats()
    for k, v in st.items():
        print("STAT", k, v["tris"], v["dims"], v["bmin"], v["bmax"], v["extras"])
    for k, v in cols.items():
        if want(k):
            print('CATALOG\t"%s": %s,' % (k, gd_boxes(v)))
    fam.export()
    if not only:
        fam.save()


if __name__ == "__main__":
    main()
