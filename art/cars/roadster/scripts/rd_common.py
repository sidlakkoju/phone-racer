import bpy
import bmesh
import math
from mathutils import Vector, Matrix

WB = 2.825
FA = 1.3768
RA = -1.5218
FR = 0.3514
RR = 0.3766
FTX = 0.8375
RTX = 0.86
FTW = 0.295
RTW = 0.36
NOSE = 2.293
TAIL = -2.30


def ymap(y):
    k = [(-2.21, TAIL), (-1.48, RA), (1.48, FA), (2.36, NOSE)]
    if y <= k[0][0]:
        return y - k[0][0] + k[0][1]
    if y >= k[-1][0]:
        return y - k[-1][0] + k[-1][1]
    for (a, b), (c, d) in zip(k, k[1:]):
        if a <= y <= c:
            return b + (d - b) * (y - a) / (c - a)


def warp_y(o):
    for v in o.data.vertices:
        w = o.matrix_world @ v.co
        w.y = ymap(w.y)
        v.co = o.matrix_world.inverted() @ w

MATS = {
    "sunshade": dict(color=(.010,.012,.018), alpha=.75, rough=.18, metal=.52),
    "yoke_hide": dict(color=(0.02, 0.02, 0.022), rough=0.55, metal=0.0),
    "copv_plate": dict(color=(0.08, 0.08, 0.08), rough=0.38, metal=0.23),
    "seat_script": dict(color=(0.04, 0.02, 0.02), rough=0.25, metal=0.0),
    "satin": dict(color=(0.36, 0.35, 0.33), rough=0.29, metal=0.82),
    "release": dict(color=(.52, .009, .005), rough=.46, metal=0),
    "thread": dict(color=(0.21, 0.21, 0.22), rough=0.9, metal=0.0),
    "light_guide": dict(color=(0.12, 0.001, 0.002), rough=0.62, metal=0, emit=(0.90, 0.001, 0.006), estr=0.82),
    "mark": dict(color=(0.65, 0.65, 0.66), rough=0.50, metal=0.0, emit=(0.26, 0.28, 0.3), estr=0.65),
    "paint": dict(color=(0.86, 0.86, 0.84), rough=0.36, metal=0.0, coat=0.45),
    "glass": dict(color=(0.20, 0.13, 0.075), rough=0.04, metal=1.0),
    "carbon": dict(color=(0.035, 0.035, 0.038), rough=0.48, metal=0.25, coat=0.25),
    "gloss_black": dict(color=(0.012, 0.012, 0.014), rough=0.12, metal=0.0, coat=0.6),
    "trim_black": dict(color=(0.02, 0.02, 0.022), rough=0.55, metal=0.0),
    "rubber": dict(color=(0.018, 0.018, 0.018), rough=0.85, metal=0.0),
    "tyre_wall": dict(color=(0.018, 0.018, 0.018), rough=0.8, metal=0.0),
    "rim": dict(color=(0.05, 0.05, 0.055), rough=0.35, metal=0.9),
    "rim_disc": dict(color=(0.86, 0.86, 0.84), rough=0.40, metal=0.0),
    "titanium": dict(color=(0.72, 0.60, 0.40), rough=0.3, metal=1.0),
    "fan_graphite": dict(color=(.034, .038, .046), rough=.33, metal=.73),
    "metal_dark": dict(color=(0.10, 0.10, 0.11), rough=0.4, metal=1.0),
    "silver_dark": dict(color=(0.30, 0.31, 0.33), rough=0.38, metal=1.0),
    "aluminium": dict(color=(0.75, 0.76, 0.78), rough=0.3, metal=1.0),
    "gunmetal": dict(color=(0.40, 0.41, 0.43), rough=0.35, metal=1.0),
    "disc": dict(color=(0.30, 0.30, 0.31), rough=0.45, metal=1.0),
    "caliper": dict(color=(0.07, 0.07, 0.075), rough=0.4, metal=0.6),
    "light_tail": dict(color=(0.35, 0.0, 0.0), rough=0.2, metal=0.0, emit=(1.0, 0.02, 0.01), estr=3.0),
    "light_marker": dict(color=(0.6, 0.12, 0.02), rough=0.2, metal=0.0, emit=(1.0, 0.25, 0.03), estr=1.5),
    "lens": dict(color=(0.80, 0.82, 0.86), rough=0.05, metal=0.0, emit=(1.0, 1.0, 1.0), estr=0.25),
    "light_head": dict(color=(0.9, 0.9, 0.9), rough=0.1, metal=0.0, emit=(1.0, 1.0, 1.0), estr=2.5),
    "interior_white": dict(color=(0.82, 0.82, 0.80), rough=0.6, metal=0.0),
    "suede": dict(color=(0.07, 0.07, 0.075), rough=0.95, metal=0.0),
    "screen": dict(color=(0.010, 0.010, 0.012), rough=0.08, metal=0.0),
    "screen_ui": dict(color=(0.010, 0.011, 0.014), rough=0.08, metal=0.0, emit=(1.0, 1.0, 1.0), estr=1.0),
    "copv": dict(color=(0.02, 0.02, 0.022), rough=0.30, metal=0.0, coat=0.7),
    "plate": dict(color=(0.72, 0.72, 0.71), rough=0.45, metal=0.0),
    "pack_lid": dict(color=(0.62, 0.55, 0.45), rough=0.42, metal=0.85),
    "hv_orange": dict(color=(0.9, 0.33, 0.04), rough=0.5, metal=0.0),
    "cast_alu": dict(color=(0.62, 0.63, 0.64), rough=0.55, metal=1.0),
    "glass_dark": dict(color=(0.025, 0.006, 0.006), rough=0.08, metal=0.2),
    "ground": dict(color=(0.42, 0.40, 0.37), rough=0.35, metal=0.0),
    "seat_white": dict(color=(0.74, 0.74, 0.72), rough=0.78, metal=0.0),
    "leather_white": dict(color=(0.80, 0.80, 0.78), rough=0.42, metal=0.0),
    "seat_grey": dict(color=(0.22, 0.22, 0.22), rough=0.95, metal=0.0),
    "yoke_suede": dict(color=(0.50, 0.50, 0.49), rough=0.95, metal=0.0),
    "cabin_grey": dict(color=(0.42, 0.42, 0.42), rough=0.9, metal=0.0),
    "ambient_red": dict(color=(0.3, 0.0, 0.0), rough=0.4, metal=0.0, emit=(1.0, 0.02, 0.01), estr=6.0),
    "cabin_suede": dict(color=(0.045, 0.045, 0.047), rough=1.0, metal=0.0),
    "door_glow": dict(color=(0.36, 0.36, 0.37), rough=0.92, metal=0.0, emit=(1.0, 1.0, 1.0), estr=1.2),
    "headliner": dict(color=(0.085, 0.085, 0.09), rough=1.0, metal=0.0),
    "pillar_suede": dict(color=(0.115, 0.115, 0.12), rough=0.97, metal=0.0),
    "wheel_frame": dict(color=(0.075, 0.075, 0.08), rough=0.42, metal=1.0),
    "wheel_hub": dict(color=(0.035, 0.035, 0.038), rough=0.45, metal=0.6),
    "wheel_gold": dict(color=(0.78, 0.58, 0.34), rough=0.28, metal=1.0),
    "carbon_ceramic": dict(color=(0.045, 0.045, 0.05), rough=0.6, metal=0.2),
    "caliper_bronze": dict(color=(0.50, 0.37, 0.21), rough=0.35, metal=1.0),
}


def door_glow_ramps(m):
    """Hook the door light's two ramps to its material: the light itself, and the pad's own colour under it. Both are read by the same v.

    It also sets the light's strength, so a material kept from an older blend follows MATS."""
    import os
    td = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + "/textures/"
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Emission Strength"].default_value = MATS["door_glow"]["estr"]
    for fn, sock in (("door_glow.png", "Emission Color"), ("door_pad.png", "Base Color")):
        if os.path.exists(td + fn) and not b.inputs[sock].is_linked:
            t = m.node_tree.nodes.new("ShaderNodeTexImage")
            t.image = bpy.data.images.get(fn) or bpy.data.images.load(td + fn)
            t.extension = "EXTEND"
            m.node_tree.links.new(t.outputs["Color"], b.inputs[sock])


def mat(name):
    m = bpy.data.materials.get(name)
    if m:
        if name == "door_glow":
            door_glow_ramps(m)      # a blend saved before the pad had its own ramp has only the light's, at the old strength
        return m
    p = MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*p["color"], 1)
    b.inputs["Roughness"].default_value = p["rough"]
    b.inputs["Metallic"].default_value = p["metal"]
    if "coat" in p:
        b.inputs["Coat Weight"].default_value = p["coat"]
        b.inputs["Coat Roughness"].default_value = 0.1
    if "emit" in p:
        b.inputs["Emission Color"].default_value = (*p["emit"], 1)
        b.inputs["Emission Strength"].default_value = p["estr"]
    if name == "trim_black":
        try:
            b.inputs["Specular IOR Level"].default_value = 0.25
        except KeyError:
            pass
    if "alpha" in p:
        b.inputs["Alpha"].default_value = p["alpha"]
        m.surface_render_method = "BLENDED"
        m.use_backface_culling = False
    m.diffuse_color = (*p["color"], p.get("alpha", 1))
    if name == "tyre_wall":
        import os
        tp = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + "/textures/tyre_sidewall.png"
        if os.path.exists(tp):
            img = bpy.data.images.get("tyre_sidewall.png") or bpy.data.images.load(tp)
            t = m.node_tree.nodes.new("ShaderNodeTexImage")
            t.image = img
            t.extension = "CLIP"
            m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
    if name == "screen_ui":
        import os
        tp = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + "/textures/screen_ui.png"
        if os.path.exists(tp):
            t = m.node_tree.nodes.new("ShaderNodeTexImage")
            t.image = bpy.data.images.get("screen_ui.png") or bpy.data.images.load(tp)
            t.extension = "EXTEND"
            m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
            m.node_tree.links.new(t.outputs["Color"], b.inputs["Emission Color"])
    if name == "door_glow":
        door_glow_ramps(m)
    if name == "copv":
        import os
        td = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + "/textures/"
        if os.path.exists(td + "copv_wind.png") and os.path.exists(td + "copv_wind_n.png"):
            t = m.node_tree.nodes.new("ShaderNodeTexImage")
            t.image = bpy.data.images.get("copv_wind.png") or bpy.data.images.load(td + "copv_wind.png")
            m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
            tn = m.node_tree.nodes.new("ShaderNodeTexImage")
            tn.image = bpy.data.images.get("copv_wind_n.png") or bpy.data.images.load(td + "copv_wind_n.png")
            tn.image.colorspace_settings.name = "Non-Color"
            nm = m.node_tree.nodes.new("ShaderNodeNormalMap")
            nm.inputs["Strength"].default_value = 0.8
            m.node_tree.links.new(tn.outputs["Color"], nm.inputs["Color"])
            m.node_tree.links.new(nm.outputs["Normal"], b.inputs["Normal"])
    if name == "carbon":
        import os
        tp = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + "/textures/carbon_weave.png"
        if os.path.exists(tp):
            img = bpy.data.images.get("carbon_weave.png") or bpy.data.images.load(tp)
            t = m.node_tree.nodes.new("ShaderNodeTexImage")
            t.image = img
            m.node_tree.links.new(t.outputs["Color"], b.inputs["Base Color"])
    return m


def coll(name):
    c = bpy.data.collections.get(name)
    if not c:
        c = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(c)
    return c


def wipe(prefixes):
    for o in list(bpy.data.objects):
        if any(o.name == p or o.name.startswith(p) for p in prefixes):
            me = o.data
            bpy.data.objects.remove(o, do_unlink=True)
            if me and me.users == 0 and isinstance(me, bpy.types.Mesh):
                bpy.data.meshes.remove(me)


UV_TILES = 18


def box_uv(bm):
    uv = bm.loops.layers.uv.verify()
    bm.normal_update()
    for f in bm.faces:
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        i, j = [(1, 2), (0, 2), (0, 1)][ax]
        for l in f.loops:
            l[uv].uv = (l.vert.co[i] * UV_TILES, l.vert.co[j] * UV_TILES)


def new_obj(name, bm, mats, collection="car", smooth=True, angle=35):
    if "carbon" in mats:
        box_uv(bm)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    coll(collection).objects.link(o)
    for mn in mats:
        me.materials.append(mat(mn))
    if smooth:
        for p in me.polygons:
            p.use_smooth = True
        m = o.modifiers.new("wn", "WEIGHTED_NORMAL")
        m.keep_sharp = True
        try:
            me.set_sharp_from_angle(angle=math.radians(angle))
        except Exception:
            pass
    return o


def apply_mods(o):
    bpy.context.view_layer.objects.active = o
    for ob in bpy.context.selected_objects:
        ob.select_set(False)
    o.select_set(True)
    for m in list(o.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def set_origin(o, p):
    p = Vector(p)
    d = o.matrix_world.inverted() @ p
    o.data.transform(Matrix.Translation(-d))
    o.matrix_world.translation = p


def lathe(bm, profile, segs=32, axis="x", center=(0, 0, 0), mat_index=0, cap=False):
    c = Vector(center)
    rings = []
    for (a, r) in profile:
        ring = []
        for i in range(segs):
            t = 2 * math.pi * i / segs
            if axis == "x":
                v = Vector((a, r * math.cos(t), r * math.sin(t)))
            elif axis == "y":
                v = Vector((r * math.sin(t), a, r * math.cos(t)))
            else:
                v = Vector((r * math.cos(t), r * math.sin(t), a))
            ring.append(bm.verts.new(c + v))
        rings.append(ring)
    faces = []
    for k in range(len(rings) - 1):
        for i in range(segs):
            j = (i + 1) % segs
            try:
                f = bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
                f.material_index = mat_index
                faces.append(f)
            except ValueError:
                pass
    if cap:
        for ring in (rings[0], rings[-1]):
            try:
                f = bm.faces.new(ring)
                f.material_index = mat_index
            except ValueError:
                pass
    return rings


def box(bm, lo, hi, mat_index=0):
    x0, y0, z0 = lo
    x1, y1, z1 = hi
    vs = [bm.verts.new(p) for p in [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]]
    for idx in [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]:
        f = bm.faces.new([vs[i] for i in idx])
        f.material_index = mat_index
    return vs


def tube(bm, pts, r, segs=10, mat_index=0):
    rings = []
    n = len(pts)
    for k, p in enumerate(pts):
        p = Vector(p)
        a = Vector(pts[max(k - 1, 0)])
        b = Vector(pts[min(k + 1, n - 1)])
        t = (b - a).normalized()
        up = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
        u = t.cross(up).normalized()
        v = t.cross(u).normalized()
        rings.append([bm.verts.new(p + r * (math.cos(2 * math.pi * i / segs) * u + math.sin(2 * math.pi * i / segs) * v)) for i in range(segs)])
    for k in range(n - 1):
        for i in range(segs):
            j = (i + 1) % segs
            f = bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
            f.material_index = mat_index
    return rings
