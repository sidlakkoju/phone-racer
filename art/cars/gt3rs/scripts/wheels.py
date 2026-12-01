import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Matrix
import common, features
from common import *
from features import crspline

SPEC = {
    "f": dict(R=0.350, W=0.275, rr=0.254, ah=0.127, hub=0.040, disc_r=0.204, disc_t=0.034, disc_a=0.020, cal_span=62, cal_side=-1),
    "r": dict(R=0.367, W=0.335, rr=0.2667, ah=0.159, hub=0.085, disc_r=0.190, disc_t=0.030, disc_a=0.045, cal_span=50, cal_side=1),
}
POS = {"fl": (-0.815, 1.2285, 0.350), "fr": (0.815, 1.2285, 0.350), "rl": (-0.791, -1.2285, 0.367), "rr": (0.791, -1.2285, 0.367)}
SEG = 40


def lathe(bm, prof, seg=SEG, mat_index=0, smooth=True, uvscale=None):
    rings = []
    for k in range(seg):
        t = 2 * math.pi * k / seg
        rings.append([bm.verts.new((a, r * math.cos(t), r * math.sin(t))) for a, r in prof])
    faces = []
    for k in range(seg):
        A = rings[k]
        Bn = rings[(k + 1) % seg]
        for i in range(len(prof) - 1):
            f = bm.faces.new((A[i], A[i + 1], Bn[i + 1], Bn[i]))
            f.material_index = mat_index
            f.smooth = smooth
            faces.append(f)
    return faces


def orient(faces, outward=True):
    f = faces[0]
    f.normal_update()
    c = f.calc_center_median()
    radial = Vector((0, c.y, c.z))
    d = f.normal.dot(radial) if radial.length > 1e-6 else f.normal.x
    if (d > 0) != outward:
        for g in faces:
            g.normal_flip()


def tyre_profile(S):
    R, W, rr, ah = S["R"], S["W"], S["rr"], S["ah"]
    sh = R - rr
    h = W / 2
    half = [(0.0, R), (0.20 * W, R - 0.0008), (0.36 * W, R - 0.004), (0.44 * W, R - 0.012), (0.482 * W, R - 0.030),
            (0.5 * W, R - 0.50 * sh), (0.492 * W, R - 0.72 * sh), (ah + 0.022, rr + 0.022), (ah + 0.012, rr + 0.006)]
    sm = crspline(half, False, 3)
    grooves = [0.055, 0.115] if W < 0.3 else [0.05, 0.115]
    out = []
    for a, r in sm:
        out.append((a, r))
    res = []
    for a, r in out:
        res.append((a, r))
    full = [(-a, r) for a, r in reversed(res[1:])] + res
    final = []
    gw = 0.006
    for i, (a, r) in enumerate(full):
        final.append((a, r))
    cut = []
    for a, r in final:
        cut.append((a, r))
    result = []
    gl = sorted([-g for g in grooves] + [0.0] + grooves)
    pts = []
    for a, r in cut:
        if abs(a) < grooves[-1] + 0.02:
            continue
        pts.append((a, r))
    left = [p for p in pts if p[0] < 0]
    right = [p for p in pts if p[0] > 0]
    mid = []
    edge = grooves[-1] + 0.02
    mid.append((-edge, R - 0.0006))
    for g in gl:
        mid += [(g - gw, R - 0.0003), (g - gw + 0.001, R - 0.007), (g + gw - 0.001, R - 0.007), (g + gw, R - 0.0003)]
    mid.append((edge, R - 0.0006))
    return left + mid + right


def spoke(bm, a_hub, a_rim, r0, r1, ang0, ang1, w0, w1, depth0, depth1, mi, n=5):
    secs = []
    for k in range(n + 1):
        t = k / n
        r = r0 + (r1 - r0) * t
        ang = ang0 + (ang1 - ang0) * (t ** 1.2)
        a = a_hub + (a_rim - a_hub) * (t ** 1.6)
        w = w0 + (w1 - w0) * t
        d = depth0 + (depth1 - depth0) * t
        c = Vector((0, math.cos(ang), math.sin(ang)))
        tan = Vector((0, -math.sin(ang), math.cos(ang)))
        base = c * r
        pts = [base + tan * (-w / 2) + Vector((a, 0, 0)), base + tan * (w / 2) + Vector((a, 0, 0)),
               base + tan * (w * 0.32) + Vector((a - d, 0, 0)), base + tan * (-w * 0.32) + Vector((a - d, 0, 0))]
        secs.append([bm.verts.new(p) for p in pts])
    fs = []
    for k in range(n):
        A, Bn = secs[k], secs[k + 1]
        for i in range(4):
            j = (i + 1) % 4
            f = bm.faces.new((A[i], A[j], Bn[j], Bn[i]))
            f.material_index = mi
            fs.append(f)
    return fs


def build_wheel(S, name):
    bm = bmesh.new()
    R, W, rr, ah = S["R"], S["W"], S["rr"], S["ah"]
    tf = lathe(bm, tyre_profile(S), SEG, 0)
    orient(tf, True)
    rim_prof = [(ah + 0.012, rr + 0.007), (ah + 0.014, rr - 0.002), (ah + 0.004, rr - 0.012), (ah - 0.012, rr - 0.019),
                (ah - 0.05, rr - 0.027), (-ah + 0.03, rr - 0.032), (-ah - 0.006, rr - 0.012), (-ah - 0.012, rr + 0.006)]
    rf = lathe(bm, rim_prof, SEG, 1)
    orient(rf, False)
    a_hub = ah - S["hub"]
    a_rim = ah - 0.010
    r_in = 0.070
    r_out = rr - 0.017
    hub_prof = [(a_hub - 0.05, 0.085), (a_hub - 0.012, 0.088), (a_hub + 0.002, 0.080), (a_hub + 0.006, 0.060), (a_hub + 0.006, 0.050)]
    hf = lathe(bm, hub_prof, 28, 1)
    orient(hf, True)
    nut_prof = [(a_hub + 0.006, 0.050), (a_hub + 0.026, 0.047), (a_hub + 0.032, 0.040), (a_hub + 0.032, 0.033), (a_hub + 0.014, 0.030), (a_hub + 0.014, 0.0)]
    nf = lathe(bm, nut_prof, 14, 1, smooth=False)
    orient(nf, True)
    nsp = 7
    sf = []
    for i in range(nsp):
        base = 2 * math.pi * i / nsp + math.pi / 2
        for s in (-1, 1):
            sf += spoke(bm, a_hub - 0.004, a_rim, r_in, r_out, base + s * math.radians(7.5), base + s * math.radians(11.5),
                        0.030, 0.020, 0.040, 0.030, 1)
    bmesh.ops.recalc_face_normals(bm, faces=sf)
    for f in sf:
        f.smooth = False
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    ob = object_from_bmesh(name, bm)
    bm.free()
    ob.data.materials.append(mat("rubber"))
    ob.data.materials.append(mat("rim"))
    return ob


def build_disc(S, name):
    bm = bmesh.new()
    a = S["disc_a"]
    t = S["disc_t"] / 2
    r = S["disc_r"]
    ah = S["ah"]
    a_hub = ah - S["hub"]
    prof = [(a_hub - 0.012, 0.070), (a_hub - 0.014, 0.092), (a + t + 0.012, 0.098), (a + t, 0.108), (a + t, r - 0.002), (a + t - 0.002, r),
            (a - t + 0.002, r), (a - t, r - 0.002), (a - t, 0.108)]
    f = lathe(bm, prof, 40, 0)
    orient([f[3 + 0]], True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for g in bm.faces:
        g.normal_update()
    ob = object_from_bmesh(name, bm)
    bm.free()
    ob.data.materials.append(mat("disc"))
    return ob


def build_caliper(S, name):
    bm = bmesh.new()
    a = S["disc_a"]
    t = S["disc_t"] / 2
    r = S["disc_r"]
    span = math.radians(S["cal_span"])
    mid = math.pi if S["cal_side"] < 0 else 0.0
    n = 10
    sec = [(a + t + 0.038, r - 0.085), (a + t + 0.050, r - 0.06), (a + t + 0.050, r - 0.01), (a + t + 0.036, r + 0.018),
           (a - t - 0.036, r + 0.018), (a - t - 0.045, r - 0.01), (a - t - 0.045, r - 0.07), (a - t - 0.03, r - 0.085)]
    rings = []
    for k in range(n + 1):
        u = k / n
        ang = mid - span / 2 + span * u
        sc = 1.0 - 0.10 * (abs(u - 0.5) * 2) ** 3
        ring = []
        for (aa, rad) in sec:
            rad2 = (r - 0.03) + (rad - (r - 0.03)) * sc
            ring.append(bm.verts.new((aa, rad2 * math.cos(ang) * -1 if False else rad2 * math.cos(ang), rad2 * math.sin(ang))))
        rings.append(ring)
    m = len(sec)
    for k in range(n):
        for i in range(m):
            j = (i + 1) % m
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    bm.faces.new(rings[0])
    bm.faces.new(list(reversed(rings[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = False
    ob = object_from_bmesh(name, bm)
    bm.free()
    ob.data.materials.append(mat("caliper"))
    return ob


def mirror_x(ob):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    for v in bm.verts:
        v.co.x = -v.co.x
    bmesh.ops.reverse_faces(bm, faces=bm.faces)
    bm.to_mesh(ob.data)
    bm.free()


def sharpen(ob, angle=35):
    try:
        ob.data.set_sharp_from_angle(angle=math.radians(angle))
    except Exception:
        pass


def build():
    out = {}
    for key, pos in POS.items():
        S = SPEC[key[0]]
        w = build_wheel(S, "wheel_" + key)
        d = build_disc(S, "disc_" + key)
        c = build_caliper(S, "caliper_" + key)
        for ob in (w, d, c):
            if key[1] == "l":
                mirror_x(ob)
            ob.location = pos
            sharpen(ob)
        cal = bpy.data.objects["caliper_" + key]
        if key[1] == "l":
            pass
        out[key] = (tri_count(w), tri_count(d), tri_count(c))
    return out
