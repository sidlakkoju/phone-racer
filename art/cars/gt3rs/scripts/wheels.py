import bmesh, math
from mathutils import Vector
from common import *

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
            ring.append(bm.verts.new((aa, rad2 * math.cos(ang), rad2 * math.sin(ang))))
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
        d = build_disc(S, "disc_" + key)
        c = build_caliper(S, "caliper_" + key)
        for ob in (d, c):
            if key[1] == "l":
                mirror_x(ob)
            ob.location = pos
            sharpen(ob)
        out[key] = (tri_count(d), tri_count(c))
    return out
