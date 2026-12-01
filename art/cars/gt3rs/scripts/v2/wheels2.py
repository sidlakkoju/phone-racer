import math, importlib
import numpy as np
import bpy
import geo, bodygen as BG
from geo import MB

SPEC = {
    "f": dict(R=0.350, W=0.275, rr=0.2745, ah=0.127, hub=0.035),
    "r": dict(R=0.367, W=0.335, rr=0.2814, ah=0.159, hub=0.075),
}
POS = {"fl": (-0.815, 1.2285, 0.350), "fr": (0.815, 1.2285, 0.350), "rl": (-0.791, -1.2285, 0.367), "rr": (0.791, -1.2285, 0.367)}


def tyre_profile(S):
    R, W, rr, ah = S["R"], S["W"], S["rr"], S["ah"]
    h = W / 2
    sh = R - rr
    half = [(0.0, R), (0.012, R), (0.016, R - 0.006), (0.024, R - 0.006), (0.028, R), (0.30 * W - 0.006, R), (0.30 * W - 0.002, R - 0.006), (0.30 * W + 0.006, R - 0.006), (0.30 * W + 0.010, R - 0.0005),
            (0.40 * W, R - 0.003), (0.455 * W, R - 0.010), (0.487 * W, R - 0.026), (0.5 * W, R - 0.50 * sh), (0.492 * W, R - 0.74 * sh), (ah + 0.020, rr + 0.016), (ah + 0.012, rr + 0.004)]
    return [(-a, r) for a, r in reversed(half[1:])] + half


def spoke_sections(pts, w0, w1, d0, d1):
    out = []
    n = len(pts)
    for k, (a, r, ang) in enumerate(pts):
        t = k / (n - 1)
        w = w0 + (w1 - w0) * t; d = d0 + (d1 - d0) * t
        c = np.array([0, math.cos(ang), math.sin(ang)]); tn = np.array([0, -math.sin(ang), math.cos(ang)])
        base = c * r + np.array([a, 0, 0])
        out.append([base - tn * w / 2, base + tn * w / 2, base + tn * w * 0.3 - np.array([d, 0, 0]), base - tn * w * 0.3 - np.array([d, 0, 0])])
    return np.array(out)


def wheel(S):
    mb = MB()
    R, W, rr, ah = S["R"], S["W"], S["rr"], S["ah"]
    V, F = geo.lathe(tyre_profile(S), axis=0, n=44)
    mb.add(V, [list(reversed(f)) for f in F], "rubber")
    rim = [(ah + 0.012, rr + 0.005), (ah + 0.015, rr - 0.004), (ah + 0.004, rr - 0.012), (ah - 0.014, rr - 0.018), (ah - 0.06, rr - 0.026), (-ah + 0.03, rr - 0.03), (-ah - 0.006, rr - 0.012), (-ah - 0.012, rr + 0.005)]
    V, F = geo.lathe(rim, axis=0, n=44)
    mb.add(V, F, "rim")
    a_hub = ah - S["hub"]
    a_rim = ah - 0.012
    hubp = [(a_hub - 0.06, 0.07), (a_hub - 0.012, 0.074), (a_hub + 0.002, 0.066), (a_hub + 0.006, 0.05)]
    V, F = geo.lathe(hubp, axis=0, n=20); mb.add(V, [list(reversed(f)) for f in F], "rim")
    nut = [(a_hub + 0.006, 0.05), (a_hub + 0.012, 0.046), (a_hub + 0.03, 0.04), (a_hub + 0.034, 0.033), (a_hub + 0.034, 0.026), (a_hub + 0.016, 0.024), (a_hub + 0.016, 0.0005)]
    V, F = geo.lathe(nut, axis=0, n=12); mb.add(V, [list(reversed(f)) for f in F], "chrome")
    ns = 10
    r_mid = 0.062 + 0.48 * (rr - 0.02 - 0.062)
    for i in range(ns):
        a0 = 2 * math.pi * i / ns + math.pi / 2
        am = a_hub + (a_rim - a_hub) * 0.35
        trunk = [(a_hub, 0.062, a0), (a_hub + (am - a_hub) * 0.5, 0.062 + (r_mid - 0.062) * 0.5, a0), (am, r_mid, a0)]
        Vs, Fs = geo.loft(spoke_sections(trunk, 0.026, 0.022, 0.034, 0.03), flip=True); mb.add(Vs, Fs, "rim")
        for sgn in (-1, 1):
            br = [(am, r_mid, a0), (am + (a_rim - am) * 0.55, r_mid + (rr - 0.016 - r_mid) * 0.5, a0 + sgn * math.radians(5.5)), (a_rim, rr - 0.014, a0 + sgn * math.radians(9.0))]
            Vs, Fs = geo.loft(spoke_sections(br, 0.017, 0.014, 0.03, 0.026), flip=True); mb.add(Vs, Fs, "rim")
    return mb.arrays()


def build():
    importlib.reload(geo)
    out = {}
    for key, pos in POS.items():
        S = SPEC[key[0]]
        V, parts = wheel(S)
        if key[1] == "l":
            V = V * np.array([-1, 1, 1])
            parts = [(m, [list(reversed(f)) for f in fs]) for m, fs in parts]
        ob = BG.plain_object("wheel_" + key, V, parts, smooth_angle=0.6)
        ob.location = pos
        out[key] = len(ob.data.polygons)
    return out
