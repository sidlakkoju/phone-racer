import sys, importlib
import numpy as np
import bpy, bmesh
from mathutils import Vector

import spline, shell, design, edits, cam as C, trim, features, trimtest, bl_build as B

MU = 6
MV = 6
GAP = 0.0036
DEPTH = 0.010
REGION_MATS = {"paint": "paint", "glass": "glass", "intake": "trim_black", "tail": "lights", "lamp": "glass", "black": "trim_black", "carbon": "carbon", "grille": "trim_black", "frit": "trim_black"}


def reload_all():
    for m in (spline, shell, edits, design, C, trim, features, trimtest):
        importlib.reload(m)


def analytic_normals(sh, UF, VF, eps=0.02):
    n = len(UF)
    nu = sh.nr - 1; nv = sh.ns - 1
    u0 = np.clip(UF - eps, 0, nu); u1 = np.clip(UF + eps, 0, nu)
    v0 = np.clip(VF - eps, 0, nv); v1 = np.clip(VF + eps, 0, nv)
    du = sh.eval(u1, VF) - sh.eval(u0, VF)
    dv = sh.eval(UF, v1) - sh.eval(UF, v0)
    nrm = np.cross(du, dv)
    nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-12)
    return nrm


def half_surface():
    sh = design.make()
    us, vs, G, lat, polys = trimtest.build_lattice(sh, MU, MV)
    nu, nv = G.shape[:2]
    Pidx = lat.P.copy()
    V = G.copy()
    N = shell.grid_normals(G)
    sn = np.argwhere(lat.snapped)
    if len(sn):
        UF = Pidx[sn[:, 0], sn[:, 1], 0] / MU
        VF = Pidx[sn[:, 0], sn[:, 1], 1] / MV
        V[sn[:, 0], sn[:, 1]] = sh.eval(UF, VF)
        N[sn[:, 0], sn[:, 1]] = analytic_normals(sh, UF, VF)
    faces = lat.faces()
    cent = np.array([np.mean([Pidx[i, j] for (i, j) in f], axis=0) for f in faces])
    region = np.array(["paint"] * len(faces), dtype=object)
    for f in features.FEATURES:
        if f["kind"] == "region" and f["name"] in lat.chains:
            ch = lat.chains[f["name"]]
            poly = np.array([Pidx[i, j] for (i, j) in ch])
            inside = trim.point_in_poly(cent, poly)
            region[inside] = f["region"]
    seams = set()
    for f in features.FEATURES:
        if f["name"] in lat.chains and f["kind"] in ("seam", "region"):
            ch = lat.chains[f["name"]]
            for a, b in zip(ch[:-1], ch[1:]):
                if a[1] == 0 and b[1] == 0:
                    continue
                seams.add((a, b) if a < b else (b, a))
    creases = set()
    for sidx, ranges in sh.v_breaks.items():
        for ra, rb in ranges:
            for i in range(sh.idx(ra) * MU, sh.idx(rb) * MU):
                creases.add(((i, sidx * MV), (i + 1, sidx * MV)))
    for name, rng in sh.u_breaks.items():
        for s0, s1 in rng:
            if s1 > s0:
                for j in range(s0 * MV, s1 * MV):
                    creases.add(((sh.idx(name) * MU, j), (sh.idx(name) * MU, j + 1)))
    cell_region = {}
    for f, r in zip(faces, region):
        i = min(p[0] for p in f); j = min(p[1] for p in f)
        cell_region.setdefault((i, j), r)
    return dict(sh=sh, G=G, V=V, N=N, faces=faces, region=region, seams=seams, lat=lat, nu=nu, nv=nv, cell_region=cell_region, creases=creases)


def full_mesh(H):
    nu, nv = H["nu"], H["nv"]
    V = H["V"].reshape(-1, 3); N = H["N"].reshape(-1, 3)
    n = len(V)
    Vm = V * np.array([-1, 1, 1]); Nm = N * np.array([-1, 1, 1])
    idx = lambda ij: ij[0] * nv + ij[1]
    midx = lambda ij: idx(ij) if ij[1] == 0 else idx(ij) + n
    faces = []; reg = []
    for f, r in zip(H["faces"], H["region"]):
        faces.append([idx(p) for p in f]); reg.append(r)
        faces.append([midx(p) for p in reversed(f)]); reg.append(r)
    seams = set()
    for a, b in H["seams"]:
        seams.add(tuple(sorted((idx(a), idx(b)))))
        seams.add(tuple(sorted((midx(a), midx(b)))))
    cre = set()
    for a, b in H["creases"]:
        cre.add(tuple(sorted((idx(a), idx(b)))))
        cre.add(tuple(sorted((midx(a), midx(b)))))
    H["creases_full"] = cre
    Nall = np.concatenate([N, Nm])
    cl = np.arange(0, nu * nv, nv)
    Nall[cl, 0] = 0
    Nall[cl] /= np.linalg.norm(Nall[cl], axis=1, keepdims=True)
    return np.concatenate([V, Vm]), Nall, faces, np.array(reg, dtype=object), seams


def make_object(name, V, N, faces, mats, face_mat=None, coll="car"):
    me = bpy.data.meshes.new(name)
    used = sorted({i for f in faces for i in f})
    remap = {o: k for k, o in enumerate(used)}
    me.from_pydata([tuple(V[i]) for i in used], [], [[remap[i] for i in f] for f in faces])
    me.update()
    for m in mats:
        me.materials.append(bpy.data.materials.get(m) or bpy.data.materials.new(m))
    if face_mat is not None:
        me.polygons.foreach_set("material_index", list(face_mat))
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me["src_normals"] = 1
    ob = bpy.data.objects.get(name)
    if ob is None:
        ob = bpy.data.objects.new(name, me)
        B.collection(coll).objects.link(ob)
    else:
        old = ob.data; ob.data = me
        if old.users == 0:
            bpy.data.meshes.remove(old)
    nrm = np.array([N[i] for i in used])
    return ob, nrm


def add_gaps(ob, nrm, seam_keys_pos, gap=GAP, depth=DEPTH, flange_mat=1, open_depth=0.018, crease_pos=None):
    me = ob.data
    bm = bmesh.new(); bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    lay = bm.verts.layers.int.new("orig")
    for v in bm.verts:
        v[lay] = v.index
    key = lambda co: (round(co.x, 5), round(co.y, 5), round(co.z, 5))
    seam_edges = []
    for e in bm.edges:
        k = tuple(sorted((key(e.verts[0].co), key(e.verts[1].co))))
        if k in seam_keys_pos and len(e.link_faces) == 2:
            seam_edges.append(e)
    for e in bm.edges:
        k = tuple(sorted((key(e.verts[0].co), key(e.verts[1].co))))
        if crease_pos and k in crease_pos:
            e.smooth = False
    pre_boundary = {e for e in bm.edges if e.is_boundary}
    pre_keys = {tuple(sorted((key(e.verts[0].co), key(e.verts[1].co)))) for e in pre_boundary}
    if seam_edges:
        bmesh.ops.split_edges(bm, edges=seam_edges)
    bm.verts.ensure_lookup_table(); bm.edges.ensure_lookup_table(); bm.faces.ensure_lookup_table()
    bm.normal_update()
    seam_b = []; open_b = []
    for e in bm.edges:
        if e.is_boundary:
            k = tuple(sorted((key(e.verts[0].co), key(e.verts[1].co))))
            (seam_b if k in seam_keys_pos else open_b).append(e)
    move = {}
    for e in seam_b:
        f = e.link_faces[0]
        d = (e.verts[1].co - e.verts[0].co).normalized()
        inw = f.normal.cross(d)
        if inw.dot(f.calc_center_median() - (e.verts[0].co + e.verts[1].co) / 2) < 0:
            inw = -inw
        for v in e.verts:
            move.setdefault(v, Vector((0, 0, 0)))
            move[v] += inw
    for v, d in move.items():
        if d.length > 1e-9:
            v.co += d.normalized() * gap / 2
    bm.normal_update()
    def extrude(edges, dep, mat):
        if not edges:
            return
        vn = {}
        for e in edges:
            for v in e.verts:
                vn[v.co.copy().freeze()] = v.normal.copy()
        r = bmesh.ops.extrude_edge_only(bm, edges=edges)
        nv = [g for g in r["geom"] if isinstance(g, bmesh.types.BMVert)]
        nf = [g for g in r["geom"] if isinstance(g, bmesh.types.BMFace)]
        for v in nv:
            n = vn.get(v.co.copy().freeze())
            if n is None or n.length < 1e-6:
                n = Vector(nrm[v[lay]])
            n = n.normalized()
            if abs(v.co.x) > 0.8 and n.x * v.co.x < 0:
                n = -n
            v.co -= n * dep
        for f in nf:
            f.material_index = mat
            f.smooth = False
    extrude(seam_b, depth, flange_mat)
    extrude(open_b, open_depth, 0)
    bm.verts.ensure_lookup_table()
    orig = [v[lay] for v in bm.verts]
    bm.normal_update()
    bm.to_mesh(me); bm.free()
    me.update()
    return ob


def boundary_edges(faces):
    cnt = {}
    for f in faces:
        n = len(f)
        for k in range(n):
            a, b = f[k], f[(k + 1) % n]
            cnt.setdefault((min(a, b), max(a, b)), []).append((a, b))
    return [v[0] for v in cnt.values() if len(v) == 1]


def pocket(V, N, faces, depth, taper=0.0):
    used = sorted({i for f in faces for i in f})
    base = len(V)
    remap = {o: base + k for k, o in enumerate(used)}
    cen = V[used].mean(axis=0)
    newV = V[used] - N[used] * depth
    if taper:
        newV = newV + (cen - newV) * taper * np.array([1, 1, 1])
    V2 = np.concatenate([V, newV]); N2 = np.concatenate([N, N[used]])
    floor = [[remap[i] for i in f] for f in faces]
    walls = []
    for a, b in boundary_edges(faces):
        walls.append([b, a, remap[a], remap[b]])
    return V2, N2, floor, walls


def dome(V, faces, h):
    used = sorted({i for f in faces for i in f})
    bv = sorted({i for e in boundary_edges(faces) for i in e})
    P = V[used]; Bp = V[bv]
    d = np.sqrt(((P[:, None, :] - Bp[None, :, :]) ** 2).sum(axis=2)).min(axis=1)
    return used, h * (1 - (1 - d / max(d.max(), 1e-9)) ** 2)


def frit_split(faces):
    b = boundary_edges(faces)
    bv = {i for e in b for i in e}
    return [1 if any(i in bv for i in f) else 0 for f in faces]


def simple_object(name, V, N, parts, coll="car", flat_from=None):
    faces = []; fm = []; mats = []
    for mat, fs in parts:
        if mat not in mats:
            mats.append(mat)
        faces += fs; fm += [mats.index(mat)] * len(fs)
    ob, nrm = make_object(name, V, N, faces, mats, fm, coll)
    me = ob.data
    me.normals_split_custom_set_from_vertices([tuple(x) for x in nrm])
    return ob


def weld_split_normals(ob, angle=0.6):
    me = ob.data
    for p in me.polygons:
        p.use_smooth = True
    try:
        me.use_auto_smooth = True
    except Exception:
        pass


def plain_object(name, V, parts, coll="car", smooth_angle=None):
    faces = []; fm = []; mats = []
    for mat, fs in parts:
        if mat not in mats:
            mats.append(mat)
        faces += fs; fm += [mats.index(mat)] * len(fs)
    N = np.zeros_like(V)
    ob, nrm = make_object(name, V, N, faces, mats, fm, coll)
    me = ob.data
    if smooth_angle is None:
        me.polygons.foreach_set("use_smooth", [False] * len(me.polygons))
    else:
        try:
            me.shade_auto_smooth(use_auto_smooth=True, auto_smooth_angle=smooth_angle)
        except Exception:
            bpy.context.view_layer.objects.active = ob
            for o in bpy.context.selected_objects:
                o.select_set(False)
            ob.select_set(True)
            bpy.ops.object.shade_smooth_by_angle(angle=smooth_angle)
    return ob


POCKETS = {"louvre": 0.03, "vent": 0.12, "fgrille": 0.05, "fduct": 0.11, "intake": 0.07, "grille": 0.025, "tail": 0.02, "lamp": 0.09}
WALL_MAT = {"vent": "carbon", "fgrille": "carbon", "lamp": "chrome", "intake": "carbon"}
FLOOR_MAT = {"fgrille": "carbon", "lamp": "chrome"}
FLUSH = {"cheek": "trim_black", "fascia": "trim_black"}


def build():
    reload_all()
    H = half_surface()
    V, N, faces, reg, seams = full_mesh(H)
    key = lambda p: (round(float(p[0]), 5), round(float(p[1]), 5), round(float(p[2]), 5))
    seam_pos = {tuple(sorted((key(V[a]), key(V[b])))) for a, b in seams}
    out = {}
    groups = {}
    for i, r in enumerate(reg):
        groups.setdefault(r, []).append(i)
    pf = [faces[i] for i in groups.get("paint", [])]
    ob, nrm = make_object("body", V, N, pf, ["paint", "trim_black"], [0] * len(pf))
    crease_pos = {tuple(sorted((key(V[a]), key(V[b])))) for a, b in H["creases_full"]}
    add_gaps(ob, nrm, seam_pos, crease_pos=crease_pos)
    out["body"] = len(ob.data.polygons)
    glass_parts = []
    gf = [faces[i] for i in groups.get("glass", [])]
    if gf:
        fr = frit_split(gf)
        glass_parts.append(("glass", [f for f, k in zip(gf, fr) if not k]))
        glass_parts.append(("trim_black", [f for f, k in zip(gf, fr) if k]))
    Vg = V.copy()
    for r in ("lamp", "tail"):
        fs = [faces[i] for i in groups.get(r, [])]
        if fs:
            glass_parts.append(("lens", fs))
            if r == "lamp":
                used, w = dome(V, fs, 0.022)
                Vg[used] = V[used] + np.sign(V[used][:, 1:2]) * 0 + np.array([0.0, 1.0, 0.0]) * w[:, None]
    if glass_parts:
        simple_object("glass", Vg, N, glass_parts)
    black_parts = []
    V2, N2 = V, N
    for r, depth in POCKETS.items():
        fs = [faces[i] for i in groups.get(r, [])]
        if not fs:
            continue
        V2, N2, floor, walls = pocket(V2, N2, fs, depth, 0.12 if r in ("intake", "fduct") else (0.25 if r == "fgrille" else 0.0))
        if r == "lamp":
            fl = sorted({i for f in floor for i in f})
            src = sorted({i for f in fs for i in f})
            V2[fl] = V[src]
            V2[fl, 1] = np.minimum(V[src][:, 1] - 0.035, 1.60)
        black_parts.append((FLOOR_MAT.get(r, "trim_black"), floor))
        black_parts.append((WALL_MAT.get(r, "trim_black"), walls))
    if black_parts:
        o = plain_object("body_pockets", V2, black_parts, smooth_angle=0.6)
    fl = []
    for r, mat in FLUSH.items():
        fs = [faces[i] for i in groups.get(r, [])]
        if fs:
            fl.append((mat, fs))
    if fl:
        simple_object("body_trim", V, N, fl)
    H["V_full"] = V; H["N_full"] = N; H["faces_full"] = faces; H["reg_full"] = reg
    build.last = H
    out["regions"] = {k: len(v) for k, v in groups.items()}
    return out
