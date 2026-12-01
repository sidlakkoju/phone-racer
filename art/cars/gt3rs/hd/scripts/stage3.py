import bpy, bmesh, sys, json, math, os
import numpy as np
from mathutils import Matrix, Vector
sys.path.insert(0, "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/hd/scripts")
import hdlib as H

OUT_BLEND = H.HD + "/gt3rs_hd.blend"
GLB = "/Users/siddharthlakkoju/Documents/Code/phone-racer/game/cars/gt3rs/hd/gt3rs_hd.glb"
R_T = {"f": 0.350, "r": 0.367}
W_T = {"f": 0.275, "r": 0.335}
LIP_T = {"f": 0.2715, "r": 0.2842}
DISC_T = {"f": 0.204, "r": 0.190}
TEXTURED = ("carbon", "mesh", "decals", "symbols", "gauges", "leather")

bpy.ops.wm.open_mainfile(filepath=H.HD + "/work/stage2.blend")
report = {}


def co(o):
    a = np.empty(len(o.data.vertices) * 3)
    o.data.vertices.foreach_get("co", a)
    return a.reshape(-1, 3)


def set_co(o, P):
    o.data.vertices.foreach_set("co", np.ascontiguousarray(P, dtype=np.float64).reshape(-1))
    o.data.update()


def principled(name, base, metallic, rough, alpha=1.0, coat=0.0, emission=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*base, 1)
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = rough
    b.inputs["Alpha"].default_value = alpha
    if coat:
        b.inputs["Coat Weight"].default_value = coat
        b.inputs["Coat Roughness"].default_value = 0.04
    if emission:
        b.inputs["Emission Color"].default_value = (*emission, 1)
        b.inputs["Emission Strength"].default_value = 1.0
    if alpha < 1.0:
        m.surface_render_method = "BLENDED"
    m.use_backface_culling = False
    return m


def reuse(name, src, base=None, metallic=None, rough=None):
    m = bpy.data.materials[src].copy()
    m.name = name
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    if metallic is not None:
        b.inputs["Metallic"].default_value = metallic
    if rough is not None:
        for l in list(b.inputs["Roughness"].links):
            m.node_tree.links.remove(l)
        b.inputs["Roughness"].default_value = rough
    for l in list(b.inputs["Metallic"].links):
        m.node_tree.links.remove(l)
    if base is not None:
        for n in m.node_tree.nodes:
            if n.type == "MIX":
                for k in ("B", "A"):
                    for sck in n.inputs:
                        if sck.name == k and sck.type == "RGBA" and not sck.is_linked:
                            sck.default_value = (*base, 1)
        if not b.inputs["Base Color"].is_linked:
            b.inputs["Base Color"].default_value = (*base, 1)
    for n in m.node_tree.nodes:
        if n.type == "NORMAL_MAP":
            n.inputs["Strength"].default_value = 0.35
    m.use_backface_culling = False
    return m


def src_with(image, prefer=()):
    c = []
    for m in bpy.data.materials:
        if m.node_tree and any(n.type == "TEX_IMAGE" and n.image and n.image.name == image for n in m.node_tree.nodes):
            c.append(m.name)
    for p in prefer:
        for n in c:
            if p in n:
                return n
    return c[0]


MATS = {
    "paint": principled("paint", (0.8, 0.8, 0.8), 0.6, 0.3, coat=1.0),
    "trim_black": principled("trim_black", (0.02, 0.02, 0.022), 0.0, 0.45),
    "trim_gloss": principled("trim_gloss", (0.01, 0.01, 0.012), 0.0, 0.08),
    "glass": principled("glass", (0.05, 0.06, 0.07), 0.0, 0.02, alpha=0.32),
    "lens": principled("lens", (1.0, 1.0, 1.0), 0.0, 0.03, alpha=0.08),
    "lens_red": principled("lens_red", (0.45, 0.01, 0.01), 0.0, 0.2),
    "rubber": principled("rubber", (0.02, 0.02, 0.02), 0.0, 0.85),
    "rim": principled("rim", (0.15, 0.15, 0.16), 1.0, 0.36),
    "disc": principled("disc", (0.22, 0.22, 0.23), 0.6, 0.5),
    "caliper": principled("caliper", (0.7, 0.02, 0.02), 0.3, 0.3),
    "chassis": principled("chassis", (0.06, 0.06, 0.065), 0.6, 0.5),
    "chrome": principled("chrome", (0.8, 0.8, 0.82), 1.0, 0.1),
    "chrome_dark": principled("chrome_dark", (0.12, 0.12, 0.13), 1.0, 0.25),
    "lights": principled("lights", (1, 1, 1), 0.0, 0.2),
    "accent": principled("accent", (0.6, 0.01, 0.01), 0.0, 0.6),
    "carbon": reuse("carbon", "TwiXeR_992_carbon_roof.001", metallic=0.3, rough=0.25),
    "mesh": reuse("mesh", "TwiXeR_992_metal_radiator.002", base=(0.03, 0.03, 0.03), metallic=0.5, rough=0.5),
    "decals": reuse("decals", src_with("Image_2"), metallic=0.3, rough=0.3),
    "symbols": reuse("symbols", src_with("Image_3", ("symbols.004_1",)), metallic=0.0, rough=0.6),
    "gauges": reuse("gauges", src_with("Image_11"), metallic=0.0, rough=0.5),
    "leather": reuse("leather", "TwiXeR_992_seat_leather.004", base=(0.05, 0.05, 0.055), metallic=0.0, rough=0.75),
}
_m = MATS["lights"]
_b = _m.node_tree.nodes["Principled BSDF"]
_c = _m.node_tree.nodes.new("ShaderNodeVertexColor")
_c.layer_name = "Col"
_m.node_tree.links.new(_c.outputs["Color"], _b.inputs["Base Color"])
LIGHT_COL = {"light_head": (1.0, 1.0, 1.0), "light_tail": (1.0, 0.03, 0.02), "light_brake": (1.0, 0.02, 0.02), "light_reverse": (1.0, 1.0, 1.0)}
report["mat_sources"] = {k: [n.image.name for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and n.image] for k, m in MATS.items()}


def ratio(o):
    rig, mat, stem, tok, t = o["rig"], o["mat"], o["stem"], o["tok"], H.tris(o)
    if t < 200:
        return 1.0
    if rig == "wheel":
        return 1.0 if tok.startswith("wheels_chrome") else 0.45
    if rig == "caliper":
        return 0.35
    if rig == "brakemisc":
        return 0.4
    if rig == "steering_wheel":
        return 0.36
    if rig.startswith("light_") or rig.startswith("branding") or rig == "reflector" or rig == "disc":
        return 1.0
    if rig == "glass":
        return 0.4 if stem == "fascia_glass" else 1.0
    if rig in ("wing_main", "wing_flap"):
        return 0.5 if "leg" in stem else (0.8 if mat == "trim_black" else 1.0)
    if rig == "body_under":
        return 0.4 if tok.startswith("engine") else 0.45
    if rig == "interior":
        if stem == "dash_clock":
            return 0.12
        if stem == "dash_9000" and tok.startswith("rubbertrim"):
            return 0.3
        return 0.38
    if mat in ("paint", "carbon", "mesh", "chrome"):
        return 1.0
    if mat == "chrome_dark":
        return 0.3 if "headlight" in stem else 0.45
    if mat == "trim_gloss":
        return 0.6
    if stem == "body_gt3rs":
        return 0.35 if tok.startswith("rubbertrim") else 0.8
    if stem == "body.002":
        return 0.45
    if stem in ("gt3rs_bumper_F", "gt3rs_bumper_R"):
        return 0.65
    if stem == "gt3rs_tailgate":
        return 0.6
    if stem.startswith("mirror"):
        return 0.7
    return 0.8



def make_tyre(W, R, L, hw_rim, seg=48):
    hw = W / 2
    side = [(hw_rim - 0.004, L - 0.006), (hw_rim + 0.005, L + 0.004), (hw - 0.002, L + 0.30 * (R - L)), (hw, L + 0.52 * (R - L)), (hw - 0.005, L + 0.78 * (R - L)), (hw - 0.020, R - 0.011), (hw - 0.038, R - 0.003)]
    tw = hw - 0.038
    xs = [-tw]
    for xg in (-0.45 * tw, 0.0, 0.45 * tw):
        xs += [xg - 0.0055, xg - 0.004, xg + 0.004, xg + 0.0055]
    xs.append(tw)
    tread = []
    for k, x in enumerate(xs):
        crown = R - 0.003 * (x / tw) ** 2
        deep = k % 4 in (2, 3) and 0 < k < len(xs) - 1
        tread.append((x, crown - (0.005 if deep else 0.0)))
    prof = [(-x, r) for x, r in side] + tread[1:-1] + [(x, r) for x, r in reversed(side)]
    prof = prof[:len(side) - 1] + [tread[0]] + tread[1:-1] + [tread[-1]] + prof[-(len(side) - 1):]
    V = []; F = []
    n = len(prof)
    for i in range(seg):
        t = 2 * math.pi * i / seg
        for x, r in prof:
            V.append((x, r * math.cos(t), r * math.sin(t)))
    for i in range(seg):
        j = (i + 1) % seg
        for k in range(n - 1):
            F.append((i * n + k, j * n + k, j * n + k + 1, i * n + k + 1))
    me = bpy.data.meshes.new("tyre")
    me.from_pydata(V, [], F)
    bm = bmesh.new(); bm.from_mesh(me)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(me); bm.free()
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.set_sharp_from_angle(angle=math.radians(38))
    me.materials.append(MATS["rubber"])
    return me


dg = bpy.context.evaluated_depsgraph_get()
before = sum(H.tris(o) for o in H.meshes())
for o in list(H.meshes()):
    me = o.data
    for a in list(me.color_attributes):
        me.color_attributes.remove(a)
    mat = o["mat"]
    while len(me.uv_layers) > (1 if mat in TEXTURED else 0):
        me.uv_layers.remove(me.uv_layers[-1])
    me.materials.clear()
    me.materials.append(MATS[mat])
    r = ratio(o)
    if o["stem"] == "tyre":
        continue
    if r < 1.0:
        src = bpy.data.objects.new("nsrc", me.copy())
        bpy.context.scene.collection.objects.link(src)
        if "custom_normal" in me.attributes:
            me.attributes.remove(me.attributes["custom_normal"])
        md = o.modifiers.new("dec", "DECIMATE")
        md.ratio = r
        md.use_collapse_triangulate = True
        dt = o.modifiers.new("nt", "DATA_TRANSFER")
        dt.object = src
        dt.use_loop_data = True
        dt.data_types_loops = {"CUSTOM_NORMAL"}
        dt.loop_mapping = "POLYINTERP_NEAREST"
        bpy.context.view_layer.update()
        dg = bpy.context.evaluated_depsgraph_get()
        new = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
        o.modifiers.clear()
        o.data = new
        bpy.data.meshes.remove(me)
        sm = src.data
        bpy.data.objects.remove(src)
        bpy.data.meshes.remove(sm)
        new.polygons.foreach_set("use_smooth", [True] * len(new.polygons))
        new.update()
report["tris_before_decimate"] = before
report["tris_after_decimate"] = sum(H.tris(o) for o in H.meshes())


def corner(o):
    a, b = H.bounds(o)
    c = (a + b) / 2
    return ("f" if c[1] > 0 else "r") + ("l" if c[0] < 0 else "r")


def join(objs, name, coll):
    objs = [o for o in objs if len(o.data.polygons)]
    if not objs:
        return None
    tgt = objs[0]
    if len(objs) > 1:
        with bpy.context.temp_override(active_object=tgt, object=tgt, selected_objects=objs, selected_editable_objects=objs):
            bpy.ops.object.join()
    tgt.name = name
    tgt.data.name = name
    for c in list(tgt.users_collection):
        c.objects.unlink(tgt)
    coll.objects.link(tgt)
    for k in list(tgt.keys()):
        del tgt[k]
    if tgt.data.uv_layers:
        tgt.data.uv_layers[0].name = "UVMap"
        tgt.data.uv_layers[0].active_render = True
        tgt.data.uv_layers.active_index = 0
    return tgt


car = bpy.data.collections.new("car")
bpy.context.scene.collection.children.link(car)

paintP = np.concatenate([co(o) for o in H.meshes() if o["mat"] == "paint" and o["rig"] == "body"])
lipx = {}
for ax, y0 in (("f", 1.2285), ("r", -1.2285)):
    m = (np.abs(paintP[:, 1] - y0) < 0.22) & (paintP[:, 2] > 0.6) & (paintP[:, 2] < 0.8)
    lipx[ax] = float(np.abs(paintP[m, 0]).max())
report["arch_lip_x"] = lipx

wheel_info = {}
groups = {}
for o in H.meshes():
    if o["rig"] in ("wheel", "disc", "caliper", "brakemisc"):
        groups.setdefault(corner(o), []).append(o)
for key, objs in groups.items():
    ax = key[0]; sgn = -1.0 if key[1] == "l" else 1.0
    tyre = next(o for o in objs if o["stem"] == "tyre")
    rim = next(o for o in objs if o["mat"] == "rim" and o["tok"].startswith("wheels_chrome"))
    ta, tb = H.bounds(tyre); ra, rb = H.bounds(rim)
    hub = np.array([(ta[0] + tb[0]) / 2, (ra[1] + rb[1]) / 2, (ra[2] + rb[2]) / 2])
    wid = tb[0] - ta[0]
    Pt = co(tyre) - hub
    rho_t = np.hypot(Pt[:, 1], Pt[:, 2])
    rad = float(rho_t.max()); bead = float(rho_t.min())
    Pr = co(rim) - hub
    rho_r = np.hypot(Pr[:, 1], Pr[:, 2])
    lip = float(rho_r.max())
    barrel = float(rho_r[Pr[:, 0] * sgn < -0.3 * wid].min())
    spoke_in = float(np.percentile((Pr[:, 0] * sgn)[(rho_r > 0.16) & (rho_r < 0.26)], 2))
    cal = [o for o in objs if o["rig"] in ("caliper", "brakemisc")]
    Pc = np.concatenate([co(o) for o in cal]) - hub
    cal_r = float(np.hypot(Pc[:, 1], Pc[:, 2]).max()); cal_x = float((Pc[:, 0] * sgn).max())
    dsc = next(o for o in objs if o["tok"] == "brake")
    Pd = co(dsc) - hub
    disc_r = float(np.hypot(Pd[:, 1], Pd[:, 2]).max())
    hw_rim = W_T[ax] / 2 - 0.012
    a = hw_rim / float(np.abs(Pr[:, 0]).max())
    g = LIP_T[ax] / lip
    sb = min(DISC_T[ax] / disc_r, 0.97 * barrel * g / cal_r)
    bx = min(0.0, spoke_in * a - 0.012 - cal_x * sb)
    rigp = np.array(H.RIG[key])
    outer = abs(rigp[0]) + W_T[ax] / 2
    off = max(0.0, outer - (lipx[ax] - 0.004))
    wheel_info[key] = dict(native_hub=hub.round(4).tolist(), native_tyre_radius=rad, native_tyre_width=float(wid), native_rim_lip_radius=lip, native_disc_radius=disc_r,
                           tyre_radius=R_T[ax], tyre_width=W_T[ax], rim_lip_radius=LIP_T[ax], rim_radial_scale=float(g), rim_axial_scale=float(a), brake_scale=float(sb), disc_radius=float(disc_r * sb),
                           brake_inboard_shift=float(-bx), rig=rigp.tolist(), native_minus_rig=(hub - rigp).round(4).tolist(), inboard_mesh_offset=float(off))
    old_t = tyre.data
    tyre.data = make_tyre(W_T[ax], R_T[ax], LIP_T[ax], hw_rim)
    bpy.data.meshes.remove(old_t)
    for o in objs:
        if o is tyre:
            P = co(o)
        else:
            P = co(o) - hub
            if o["rig"] == "wheel":
                P = P * np.array([a, g, g])
            else:
                P = P * sb
                P[:, 0] += sgn * bx
        P[:, 0] -= sgn * off
        set_co(o, P)
    sels = [(rigname, [o for o in objs if o["rig"] in kinds]) for rigname, kinds in (("wheel", ("wheel",)), ("disc", ("disc",)), ("caliper", ("caliper", "brakemisc")))]
    for rigname, sel in sels:
        j = join(sel, "%s_%s" % (rigname, key), car)
        if j is not None:
            j.location = Vector(rigp)
report["wheels"] = wheel_info

refl = [o for o in H.meshes() if o.get("rig") == "reflector"]
for o in refl:
    me = o.data
    P = co(o)
    cen = np.array([np.mean([P[v] for v in p.vertices], axis=0) for p in me.polygons])
    ax_ = np.abs(cen[:, 0])
    thr = ax_.min() + 0.42 * (ax_.max() - ax_.min())
    inner = ax_ < thr
    report["reflector"] = dict(xmin=float(ax_.min()), xmax=float(ax_.max()), thr=float(thr), inner_faces=int(inner.sum()), faces=len(inner),
                               bbox=[P.min(0).round(3).tolist(), P.max(0).round(3).tolist()])
    d = bpy.data.objects.new("tmprev", me.copy())
    bpy.context.scene.collection.objects.link(d)
    d["rig"] = "light_reverse"; d["mat"] = "lights"
    for ob, kill in ((o, inner), (d, ~inner)):
        bm = bmesh.new(); bm.from_mesh(ob.data); bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[bm.faces[i] for i in np.where(kill)[0]], context="FACES")
        bm.to_mesh(ob.data); bm.free()
    d.data.materials.clear(); d.data.materials.append(MATS["lights"])
    o["rig"] = "body"

sw = [o for o in H.meshes() if o.get("rig") == "steering_wheel"]
bs = [o for o in H.meshes() if o.get("rig") == "branding_steering"]
P = np.concatenate([co(o) for o in sw])
c0 = P.mean(0)
w, v = np.linalg.eigh(np.cov((P - c0).T))
n = v[:, 0]
if n[1] > 0:
    n = -n
ex = np.array([1.0, 0, 0]) - n * n[0]; ex /= np.linalg.norm(ex)
ey = np.cross(n, ex)
Rm = np.stack([ex, ey, n], axis=1)
L = (P - c0) @ Rm
cl = np.array([(L[:, 0].min() + L[:, 0].max()) / 2, (L[:, 1].min() + L[:, 1].max()) / 2, 0.0])
c = c0 + Rm @ cl
M = Matrix.Identity(4)
for i in range(3):
    for j in range(3):
        M[i][j] = Rm[i, j]
    M[i][3] = c[i]
Minv = M.inverted()
for o in sw + bs:
    o.data.transform(Minv)
    o.data.update()
sj = join(sw, "steering_wheel", car)
sj.matrix_world = M
bj = join(bs, "branding_steering", car)
if bj is not None:
    bj.parent = sj
    bj.matrix_parent_inverse = Matrix.Identity(4)
    bj.matrix_basis = Matrix.Identity(4)
Ls = co(sj)
report["steering"] = dict(axis=n.round(4).tolist(), origin=c.round(4).tolist(), local_size=(Ls.max(0) - Ls.min(0)).round(4).tolist(), eig=w.round(6).tolist())

for rigname in ("body", "body_under", "glass", "interior", "wing_main", "wing_flap", "light_head", "light_tail", "light_brake", "light_reverse", "branding", "branding_interior"):
    sel = [o for o in H.meshes() if o.get("rig") == rigname]
    j = join(sel, rigname, car)
    if rigname in LIGHT_COL and j is not None:
        ca = j.data.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
        ca.data.foreach_set("color", np.tile(np.array([*LIGHT_COL[rigname], 1.0], dtype=np.float32), len(j.data.loops)))
        j.data.color_attributes.active_color = ca
        j.data.color_attributes.render_color_index = 0
fl = bpy.data.objects.get("wing_flap")
if fl is not None:
    P = co(fl)
    ymax = P[:, 1].max()
    lead = P[P[:, 1] > ymax - 0.012]
    piv = np.array([0.0, ymax, float(lead[:, 2].mean())])
    set_co(fl, P - piv)
    fl.location = Vector(piv)
    report["wing_flap_pivot"] = piv.round(4).tolist()
left = [o.name for o in H.meshes() if o.name not in car.objects]
report["unassigned"] = left
for o in list(bpy.data.objects):
    if o.name not in car.objects:
        bpy.data.objects.remove(o)
bpy.ops.outliner.orphans_purge(do_local_ids=True, do_linked_ids=True, do_recursive=True)
objs = {}
for o in car.objects:
    me = o.data
    cnt = {}
    mi = np.empty(len(me.polygons), dtype=np.int64); me.polygons.foreach_get("material_index", mi)
    lt = np.empty(len(me.polygons), dtype=np.int64); me.polygons.foreach_get("loop_total", lt)
    for k, sl in enumerate(o.material_slots):
        t = int((lt[mi == k] - 2).sum())
        if t:
            cnt[sl.material.name] = t
    objs[o.name] = dict(tris=H.tris(o), verts=len(me.vertices), surfaces=cnt, origin=[round(v, 4) for v in o.matrix_world.translation])
report["objects"] = objs
report["total_tris"] = sum(v["tris"] for v in objs.values())
report["surfaces"] = sum(len(v["surfaces"]) for v in objs.values())
report["materials"] = sorted({m for v in objs.values() for m in v["surfaces"]})
bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
json.dump(report, open(H.HD + "/work/stage3.json", "w"), indent=1)
print("REPORT", json.dumps({k: report[k] for k in ("tris_before_decimate", "tris_after_decimate", "total_tris", "surfaces", "materials", "unassigned", "arch_lip_x", "steering", "reflector", "wing_flap_pivot")}))
for k, v in sorted(objs.items()):
    print("OBJ", k, v["tris"], v["surfaces"], v["origin"])
for k, v in wheel_info.items():
    print("WHEEL", k, json.dumps(v))
