import bpy
import bmesh
import math
from mathutils import Vector, Matrix

WB = 2.825
FA = WB / 2
RA = -WB / 2
FR = 0.340
RR = 0.368
FTX = 0.785
RTX = 0.815
FTW = 0.295
RTW = 0.335
NOSE = 2.27
TAIL = -2.25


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
    "paint": dict(color=(0.86, 0.86, 0.84), rough=0.42, metal=0.0, coat=0.25),
    "glass": dict(color=(0.24, 0.16, 0.08), rough=0.05, metal=0.6, alpha=0.78),
    "carbon": dict(color=(0.035, 0.035, 0.038), rough=0.38, metal=0.2),
    "trim_black": dict(color=(0.02, 0.02, 0.022), rough=0.55, metal=0.0),
    "rubber": dict(color=(0.018, 0.018, 0.018), rough=0.85, metal=0.0),
    "rim": dict(color=(0.05, 0.05, 0.055), rough=0.35, metal=0.9),
    "rim_disc": dict(color=(0.84, 0.84, 0.82), rough=0.45, metal=0.0),
    "titanium": dict(color=(0.72, 0.60, 0.40), rough=0.3, metal=1.0),
    "metal_dark": dict(color=(0.10, 0.10, 0.11), rough=0.4, metal=1.0),
    "aluminium": dict(color=(0.75, 0.76, 0.78), rough=0.3, metal=1.0),
    "disc": dict(color=(0.30, 0.30, 0.31), rough=0.45, metal=1.0),
    "caliper": dict(color=(0.07, 0.07, 0.075), rough=0.4, metal=0.6),
    "light_tail": dict(color=(0.5, 0.01, 0.01), rough=0.2, metal=0.0, emit=(1.0, 0.03, 0.02), estr=3.0),
    "light_marker": dict(color=(0.6, 0.12, 0.02), rough=0.2, metal=0.0, emit=(1.0, 0.25, 0.03), estr=1.5),
    "light_head": dict(color=(0.9, 0.9, 0.9), rough=0.1, metal=0.0, emit=(1.0, 1.0, 1.0), estr=0.0),
    "interior_white": dict(color=(0.82, 0.82, 0.80), rough=0.6, metal=0.0),
    "suede": dict(color=(0.07, 0.07, 0.075), rough=0.95, metal=0.0),
    "screen": dict(color=(0.012, 0.012, 0.014), rough=0.08, metal=0.0, emit=(0.8, 0.05, 0.03), estr=0.03),
    "copv": dict(color=(0.015, 0.015, 0.017), rough=0.22, metal=0.3, coat=0.8),
    "plate": dict(color=(0.80, 0.80, 0.79), rough=0.4, metal=0.0),
    "ground": dict(color=(0.35, 0.35, 0.36), rough=0.7, metal=0.0),
}


def mat(name):
    m = bpy.data.materials.get(name)
    if m:
        return m
    p = MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*p["color"], 1)
    b.inputs["Roughness"].default_value = p["rough"]
    b.inputs["Metallic"].default_value = p["metal"]
    if "coat" in p:
        b.inputs["Coat Weight"].default_value = p["coat"]
        b.inputs["Coat Roughness"].default_value = 0.1
    if "emit" in p:
        b.inputs["Emission Color"].default_value = (*p["emit"], 1)
        b.inputs["Emission Strength"].default_value = p["estr"]
    if "alpha" in p:
        b.inputs["Alpha"].default_value = p["alpha"]
        m.surface_render_method = "BLENDED"
        m.use_backface_culling = False
    m.diffuse_color = (*p["color"], p.get("alpha", 1))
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


def new_obj(name, bm, mats, collection="car", smooth=True, angle=35):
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
