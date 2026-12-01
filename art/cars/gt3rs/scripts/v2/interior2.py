import math, importlib
import numpy as np
import bpy
import geo, bodygen as BG
from geo import MB

DX = -0.37
SW_LOC = (DX, 0.165, 0.80)
SW_TILT = -0.4014


def rbox(mb, size, loc, mat, rot=None):
    V, F = geo.box(size)
    mb.add(geo.xform(V, loc=loc, rot=rot), F, mat)


def tub(mb):
    z0 = 0.205
    for sx in (1, -1):
        P = [[(sx * 0.80, 0.82, z0), (sx * 0.80, 0.82, 0.86)], [(sx * 0.80, 0.50, z0), (sx * 0.80, 0.50, 0.875)], [(sx * 0.80, -0.55, z0), (sx * 0.80, -0.55, 0.885)], [(sx * 0.74, -0.78, z0), (sx * 0.74, -0.78, 0.89)]]
        V, F = geo.grid(np.array(P), flip=(sx > 0))
        mb.add(V, F, "alcantara")
        arm = geo.box((0.05, 0.62, 0.05), (sx * 0.772, -0.05, 0.62))
        mb.add(arm[0], arm[1], "alcantara")
        ins = np.array([[(sx * 0.797, 0.42, 0.36), (sx * 0.797, 0.42, 0.56)], [(sx * 0.797, -0.40, 0.36), (sx * 0.797, -0.40, 0.56)]])
        V, F = geo.grid(ins, flip=(sx > 0))
        mb.add(V, F, "accent_dark")
        rbox(mb, (0.012, 0.085, 0.028), (sx * 0.776, 0.16, 0.70), "accent")
        net = np.array([[(sx * 0.795, 0.40, 0.25), (sx * 0.77, 0.40, 0.34)], [(sx * 0.795, -0.10, 0.25), (sx * 0.77, -0.10, 0.34)]])
        V, F = geo.grid(net, flip=(sx > 0))
        mb.add(V, F, "trim_black")
        sp = geo.lathe([(0.0, 0.055), (0.004, 0.05), (0.006, 0.0)], axis=0, n=14, center=(0, 0.44, 0.44))
        Vs = sp[0] * np.array([-sx, 1, 1]) + np.array([sx * 0.796, 0, 0])
        mb.add(Vs, sp[1] if sx < 0 else [list(reversed(f)) for f in sp[1]], "trim_black")
    fl = np.array([[(-0.80, 0.82, z0), (0.80, 0.82, z0)], [(-0.80, -0.78, z0), (0.80, -0.78, z0)]])
    V, F = geo.grid(fl, flip=True)
    mb.add(V, F, "alcantara")
    fw = np.array([[(-0.80, 0.82, z0), (0.80, 0.82, z0)], [(-0.80, 0.86, 0.60), (0.80, 0.86, 0.60)]])
    V, F = geo.grid(fw)
    mb.add(V, F, "alcantara")
    bw = np.array([[(-0.74, -0.78, z0), (0.74, -0.78, z0)], [(-0.74, -0.84, 0.74), (0.74, -0.84, 0.74)], [(-0.66, -1.20, 0.86), (0.66, -1.20, 0.86)]])
    V, F = geo.grid(bw, flip=True)
    mb.add(V, F, "alcantara")
    for sx in (1, -1):
        rbox(mb, (0.30, 0.42, 0.006), (sx * 0.37, 0.50, z0 + 0.004), "trim_black")


def dash(mb):
    xs = np.linspace(-0.80, 0.80, 17)
    prof = [(0.90, 0.845), (0.62, 0.862), (0.44, 0.858), (0.405, 0.835), (0.395, 0.74), (0.40, 0.66), (0.44, 0.60), (0.56, 0.56)]
    P = []
    for x in xs:
        k = 1.0 - 0.10 * (abs(x) / 0.8) ** 2
        P.append([(x, y * k + 0.02 * (1 - k) * 10, z - 0.012 * (abs(x) / 0.8) ** 2) for y, z in prof])
    V, F = geo.grid(np.array(P))
    mb.add(V, F, "alcantara")
    strip = np.array([[(-0.78, 0.392, 0.728), (-0.78, 0.392, 0.748)], [(0.78, 0.392, 0.728), (0.78, 0.392, 0.748)]])
    V, F = geo.grid(strip, flip=True); mb.add(V, F, "carbon")
    for cx, w in ((-0.70, 0.12), (0.70, 0.12), (0.30, 0.20), (-0.02, 0.0)):
        if w > 0:
            rbox(mb, (w, 0.012, 0.045), (cx, 0.394, 0.775), "trim_black")
            for k in range(3):
                rbox(mb, (w - 0.01, 0.014, 0.004), (cx, 0.392, 0.762 + 0.013 * k), "chrome_dark")
    rbox(mb, (0.275, 0.010, 0.105), (0.02, 0.398, 0.795), "trim_black", geo.rot_x(-0.12))
    rbox(mb, (0.262, 0.004, 0.094), (0.02, 0.392, 0.796), "screen", geo.rot_x(-0.12))
    for k in range(5):
        rbox(mb, (0.022, 0.012, 0.012), (-0.045 + k * 0.03, 0.392, 0.708), "chrome_dark")
    hood = []
    for a in np.linspace(math.radians(15), math.radians(165), 11):
        cx, cz = DX + 0.215 * math.cos(a), 0.80 + 0.115 * math.sin(a)
        hood.append([(cx, 0.385, cz), (cx * 1.0 + 0.0, 0.50, cz + 0.012), (DX + 0.9 * (cx - DX), 0.62, 0.80 + 0.8 * (cz - 0.80))])
    V, F = geo.grid(np.array(hood)); mb.add(V, F, "alcantara")
    face = geo.box((0.40, 0.006, 0.105), (DX, 0.455, 0.842))
    mb.add(geo.xform(face[0] - np.array([DX, 0.455, 0.842]), rot=geo.rot_x(-0.25), loc=(DX, 0.455, 0.842)), face[1], "trim_black")
    R = geo.rot_x(math.pi / 2 - 0.25)
    for cx, r, mat in ((DX, 0.052, "gauge"), (DX - 0.115, 0.042, "screen"), (DX + 0.115, 0.042, "screen"), (DX - 0.19, 0.03, "screen"), (DX + 0.19, 0.03, "screen")):
        Vd, Fd = geo.lathe([(0.0, r), (0.003, r * 0.97), (0.003, 0.0)], axis=2, n=20)
        mb.add(geo.xform(Vd, rot=R, loc=(cx, 0.449, 0.842)), [list(reversed(f)) for f in Fd], mat)
        Vr, Fr = geo.lathe([(0.0, r + 0.004), (0.006, r + 0.004), (0.006, r), (0.0, r)], axis=2, n=20)
        mb.add(geo.xform(Vr, rot=R, loc=(cx, 0.449, 0.842)), [list(reversed(f)) for f in Fr], "chrome_dark")
    nd = geo.box((0.004, 0.002, 0.04), (0, 0, 0.02))
    mb.add(geo.xform(nd[0], rot=geo.rot_x(-0.25) @ geo.rot_y(0.6), loc=(DX, 0.444, 0.842)), nd[1], "accent")
    Vc, Fc = geo.lathe([(0.0, 0.034), (0.03, 0.034), (0.036, 0.028), (0.036, 0.0)], axis=1, n=18)
    mb.add(geo.xform(Vc * np.array([1, -1, 1]), rot=geo.rot_x(-0.3), loc=(0.0, 0.50, 0.905)), Fc, "trim_black")
    Vc, Fc = geo.lathe([(0.0375, 0.027), (0.0375, 0.0)], axis=1, n=18)
    mb.add(geo.xform(Vc * np.array([1, -1, 1]), rot=geo.rot_x(-0.3), loc=(0.0, 0.50, 0.905)), Fc, "gauge")
    rbox(mb, (0.05, 0.05, 0.03), (0.0, 0.515, 0.872), "trim_black")
    for sx in (-0.47, -0.27):
        Vp, Fp = geo.box((0.012, 0.008, 0.075))
        mb.add(geo.xform(Vp, rot=geo.rot_x(0.5), loc=(sx, 0.70, 0.30)), Fp, "chrome_dark")
    Vp, Fp = geo.box((0.05, 0.008, 0.11))
    mb.add(geo.xform(Vp, rot=geo.rot_x(0.6), loc=(-0.215, 0.70, 0.30)), Fp, "chrome_dark")
    for px in (-0.47, -0.37):
        Vp, Fp = geo.box((0.055, 0.008, 0.07))
        mb.add(geo.xform(Vp, rot=geo.rot_x(0.5), loc=(px, 0.68, 0.33)), Fp, "chrome_dark")
    col = geo.tube(np.array([(DX, 0.19, 0.79), (DX, 0.48, 0.667)]), 0.035, 10)
    mb.add(col[0], col[1], "trim_black")


def console(mb):
    prof = [(0.42, 0.60), (0.36, 0.585), (0.20, 0.535), (0.0, 0.50), (-0.30, 0.47), (-0.62, 0.47), (-0.76, 0.52)]
    P = []
    for y, z in prof:
        P.append([(-0.125, y, 0.21), (-0.12, y, z - 0.012), (-0.10, y, z), (0.10, y, z), (0.12, y, z - 0.012), (0.125, y, 0.21)])
    V, F = geo.grid(np.array(P), flip=True)
    mb.add(V, F, "alcantara")
    top = np.array([[(-0.085, 0.30, 0.5665), (0.085, 0.30, 0.5665)], [(-0.085, -0.02, 0.506), (0.085, -0.02, 0.506)], [(-0.085, -0.28, 0.476), (0.085, -0.28, 0.476)]])
    V, F = geo.grid(top, flip=True); mb.add(V, F, "trim_gloss")
    for k in range(3):
        rbox(mb, (0.022, 0.03, 0.02), (-0.03 + 0.03 * k, 0.25, 0.563), "chrome_dark", geo.rot_x(0.29))
    boot = [[(c[0] * s, 0.06 + c[1] * s, z) for c in ((-0.045, -0.055), (0.045, -0.055), (0.045, 0.055), (-0.045, 0.055))] for s, z in ((1.0, 0.522), (0.55, 0.58), (0.35, 0.63))]
    V, F = geo.loft(np.array(boot), flip=True); mb.add(V, F, "alcantara")
    st = geo.tube(np.array([(0, 0.06, 0.62), (0, 0.065, 0.675)]), 0.012, 8); mb.add(st[0], st[1], "chrome_dark")
    kn = geo.lathe([(0.0, 0.001), (0.006, 0.02), (0.024, 0.027), (0.044, 0.024), (0.056, 0.012), (0.058, 0.001)], axis=2, n=12, center=(0, 0.066, 0.672))
    mb.add(kn[0], [list(reversed(f)) for f in kn[1]], "alcantara")
    cup = np.array([[(-0.06, -0.10, 0.4995), (0.06, -0.10, 0.4995)], [(-0.06, -0.26, 0.48), (0.06, -0.26, 0.48)]])
    V, F = geo.grid(cup, flip=True); mb.add(V, F, "carbon")
    ext = geo.lathe([(0.0, 0.001), (0.0, 0.038), (0.24, 0.038), (0.26, 0.02), (0.29, 0.016), (0.29, 0.001)], axis=1, n=12, center=(0.37, 0.36, 0.255))
    mb.add(ext[0], ext[1], "accent")


def seat(mb, cx):
    def ring(w, bol, th):
        return [(-w, bol), (-w + 0.05, bol + 0.012), (-w + 0.095, 0.025), (w - 0.095, 0.025), (w - 0.05, bol + 0.012), (w, bol), (w, -th), (-w, -th)]
    mats = ["alcantara", "alcantara", "accent_dark", "alcantara", "alcantara", "carbon", "carbon", "carbon"]
    spine = [((0.20, 0.335), (0, 1), 0.235, 0.05, 0.05), ((0.10, 0.345), (0, 1), 0.25, 0.075, 0.07), ((-0.14, 0.325), (0, 1), 0.255, 0.085, 0.08), ((-0.34, 0.31), (0.25, 0.97), 0.25, 0.08, 0.08),
             ((-0.415, 0.37), (0.92, 0.39), 0.25, 0.10, 0.07), ((-0.47, 0.56), (0.97, 0.24), 0.255, 0.115, 0.06), ((-0.52, 0.78), (0.97, 0.24), 0.265, 0.10, 0.055), ((-0.555, 0.93), (0.97, 0.24), 0.24, 0.06, 0.05),
             ((-0.575, 1.00), (0.97, 0.24), 0.17, 0.035, 0.05), ((-0.595, 1.09), (0.97, 0.24), 0.145, 0.03, 0.05), ((-0.60, 1.125), (0.9, 0.44), 0.10, 0.012, 0.03)]
    S = []
    for (y, z), (ny, nz), w, bol, th in spine:
        S.append([(cx + x, y + d * ny, z + d * nz) for x, d in ring(w, bol, th)])
    S = np.array(S)
    V, F = geo.grid(S, wrap_v=True)
    n = S.shape[1]
    for k, f in enumerate(F):
        mb.add(V[f], [[0, 3, 2, 1]], mats[k % n])
    mb.add(S[0], [list(range(n))], "carbon"); mb.add(S[-1], [list(reversed(range(n)))], "carbon")
    for sx in (-1, 1):
        pts = [(cx + sx * 0.085, -0.558, 1.03), (cx + sx * 0.09, -0.50, 0.82), (cx + sx * 0.10, -0.445, 0.58), (cx + sx * 0.06, -0.38, 0.40)]
        sec = [[(p[0] - 0.024, p[1] + 0.006, p[2]), (p[0] + 0.024, p[1] + 0.006, p[2]), (p[0] + 0.024, p[1] + 0.012, p[2]), (p[0] - 0.024, p[1] + 0.012, p[2])] for p in pts]
        Vb, Fb = geo.loft(np.array(sec)); mb.add(Vb, Fb, "accent")
    lap = [[(cx - 0.25, -0.30, 0.40), (cx - 0.25, -0.25, 0.40), (cx - 0.25, -0.25, 0.406), (cx - 0.25, -0.30, 0.406)], [(cx, -0.33, 0.37), (cx, -0.28, 0.37), (cx, -0.28, 0.376), (cx, -0.33, 0.376)], [(cx + 0.25, -0.30, 0.40), (cx + 0.25, -0.25, 0.40), (cx + 0.25, -0.25, 0.406), (cx + 0.25, -0.30, 0.406)]]
    Vb, Fb = geo.loft(np.array(lap)); mb.add(Vb, Fb, "accent")
    for sx in (-1, 1):
        rbox(mb, (0.03, 0.42, 0.03), (cx + sx * 0.20, -0.10, 0.225), "trim_black")


def rollbar(mb):
    r = 0.022
    hoop = [(-0.60, -0.70, 0.22), (-0.60, -0.72, 0.80), (-0.56, -0.74, 1.02), (-0.46, -0.76, 1.14), (-0.25, -0.77, 1.185), (0, -0.775, 1.195), (0.25, -0.77, 1.185), (0.46, -0.76, 1.14), (0.56, -0.74, 1.02), (0.60, -0.72, 0.80), (0.60, -0.70, 0.22)]
    V, F = geo.tube(np.array(hoop), r, 8); mb.add(V, F, "trim_black")
    for a, b in (((-0.59, -0.72, 0.60), (0.50, -0.76, 1.11)), ((0.59, -0.72, 0.60), (-0.50, -0.76, 1.11)), ((-0.60, -0.71, 0.42), (0.60, -0.71, 0.42))):
        V, F = geo.tube(np.array([a, b]), r * 0.9, 8); mb.add(V, F, "trim_black")
    for sx in (-1, 1):
        V, F = geo.tube(np.array([(sx * 0.50, -0.76, 1.11), (sx * 0.52, -1.02, 0.98), (sx * 0.54, -1.26, 0.80)]), r * 0.9, 8); mb.add(V, F, "trim_black")


def headliner(mb, H):
    G = H["G"]; N = None
    import shell
    Nn = shell.grid_normals(G)
    sh = H["sh"]
    i0 = sh.idx("ws1") * BG.MU; i1 = sh.idx("rg1") * BG.MU
    sub = (G - Nn * 0.02)[i0:i1 + 1:2, 0:3 * BG.MV + 1:2]
    V, F = geo.grid(sub, flip=True)
    mb.add_mirror(V, F, "alcantara")


def steering_wheel():
    mb = MB()
    R, r = 0.178, 0.0165
    n, m = 32, 8
    P = []
    for i in range(n):
        a = 2 * math.pi * i / n
        ring = []
        for j in range(m):
            b = 2 * math.pi * j / m
            rr = R + r * math.cos(b)
            ring.append((rr * math.sin(a), -r * math.sin(b) * 1.15, rr * math.cos(a)))
        P.append(ring)
    V, F = geo.grid(np.array(P), wrap_u=True, wrap_v=True)
    Fm = [f for k, f in enumerate(F) if (k // m) in (0, n - 1)]
    Fo = [f for k, f in enumerate(F) if (k // m) not in (0, n - 1)]
    mb.add(V, Fo, "alcantara"); mb.add(V, Fm, "marker")
    hub = geo.lathe([(0.05, 0.001), (0.05, 0.03), (0.035, 0.058), (0.012, 0.062), (0.0, 0.066), (-0.012, 0.062), (-0.012, 0.001)], axis=1, n=18)
    mb.add(hub[0] * np.array([1, 1, 1]), hub[1], "trim_black")
    for ang, w in ((math.radians(92), 0.05), (math.radians(-92), 0.05), (math.radians(180), 0.04)):
        d = np.array([math.sin(ang), 0, math.cos(ang)]); t = np.array([math.cos(ang), 0, -math.sin(ang)])
        sec = []
        for rad, ww, yy in ((0.05, w, 0.0), (0.11, w * 0.8, -0.004), (R - 0.008, w * 0.55, -0.002)):
            c = d * rad
            sec.append([c + t * ww / 2 + np.array([0, yy - 0.009, 0]), c - t * ww / 2 + np.array([0, yy - 0.009, 0]), c - t * ww / 2 + np.array([0, yy + 0.007, 0]), c + t * ww / 2 + np.array([0, yy + 0.007, 0])])
        Vs, Fs = geo.loft(np.array(sec)); mb.add(Vs, Fs, "trim_black")
    for (dx, dz) in ((-0.062, -0.058), (0.062, -0.058), (-0.085, 0.03), (0.085, 0.03)):
        kn = geo.lathe([(-0.012, 0.0005), (-0.018, 0.012), (-0.03, 0.012), (-0.032, 0.0005)], axis=1, n=10, center=(dx, 0, dz))
        mb.add(kn[0], [list(reversed(f)) for f in kn[1]], "chrome_dark")
    for sx in (-1, 1):
        Vp, Fp = geo.box((0.05, 0.004, 0.085), (sx * 0.118, 0.028, 0.012))
        mb.add(Vp, Fp, "trim_black")
    V, parts = mb.arrays()
    ob = BG.plain_object("steering_wheel", V, parts, smooth_angle=0.9)
    ob.location = SW_LOC
    ob.rotation_euler = (SW_TILT, 0, 0)
    return ob


MAT_ALIAS = {"accent_dark": "alcantara", "chrome_dark": "chrome", "trim_gloss": "trim_black", "gauge": "screen", "marker": "accent"}


def build():
    importlib.reload(geo)
    H = BG.build.last
    mb = MB()
    tub(mb); dash(mb); console(mb); seat(mb, -0.37); seat(mb, 0.37); rollbar(mb); headliner(mb, H)
    V, parts = mb.arrays()
    merged = {}
    for mat, fs in parts:
        merged.setdefault(MAT_ALIAS.get(mat, mat), []).extend(fs)
    ob = BG.plain_object("interior", V, list(merged.items()), smooth_angle=0.8)
    sw = steering_wheel()
    for m in list(sw.data.materials):
        pass
    me = sw.data
    for i, m in enumerate(me.materials):
        al = MAT_ALIAS.get(m.name)
        if al:
            me.materials[i] = bpy.data.materials.get(al) or bpy.data.materials.new(al)
    return ob, sw
