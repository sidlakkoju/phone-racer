import bpy
import bmesh
import math
from mathutils import Vector, Matrix
from rd_common import *


def extract(src, name, pred, remove=True):
    bm = bmesh.new()
    bm.from_mesh(src.data)
    pan = bm.faces.layers.int.get("panel")
    keep = [f for f in bm.faces if pred(f, pan)]
    if not keep:
        bm.free()
        return None
    dele = [f for f in bm.faces if f not in set(keep)]
    bmesh.ops.delete(bm, geom=dele, context="FACES")
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in src.data.materials:
        me.materials.append(m)
    o = bpy.data.objects.new(name, me)
    coll("car").objects.link(o)
    if remove:
        bm = bmesh.new()
        bm.from_mesh(src.data)
        pan = bm.faces.layers.int.get("panel")
        dele = [f for f in bm.faces if pred(f, pan)]
        bmesh.ops.delete(bm, geom=dele, context="FACES")
        bm.to_mesh(src.data)
        bm.free()
    for p in me.polygons:
        p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(18))
    return o


def thicken(o, t=0.022):
    if "suede" not in [m.name for m in o.data.materials]:
        o.data.materials.append(mat("suede"))
    idx = [m.name for m in o.data.materials].index("suede")
    s = o.modifiers.new("solid", "SOLIDIFY")
    s.thickness = t
    s.offset = -1
    s.use_rim = True
    s.material_offset = idx
    s.material_offset_rim = idx
    apply_mods(o)
    o.data.set_sharp_from_angle(angle=math.radians(25))


def empty(name, loc, yaxis=None):
    e = bpy.data.objects.get(name)
    if e:
        bpy.data.objects.remove(e, do_unlink=True)
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = 0.15
    e.empty_display_type = "ARROWS"
    coll("car").objects.link(e)
    e.location = loc
    if yaxis is not None:
        y = Vector(yaxis).normalized()
        e.rotation_euler = y.to_track_quat("Y", "Z").to_euler()
    return e


def parent(o, p):
    bpy.context.view_layer.update()
    o.parent = p
    o.matrix_parent_inverse = p.matrix_world.inverted()


def split_panels():
    wipe(["door_", "trunk", "glass", "interior_liner", "wing_pivot"])
    body = bpy.data.objects["body"]
    gi = [m.name for m in body.data.materials].index("glass")
    parts = {
        "door_l": lambda f, pan: f[pan] == 1 and f.calc_center_median().x < 0,
        "door_r": lambda f, pan: f[pan] == 1 and f.calc_center_median().x > 0,
        "trunk": lambda f, pan: f[pan] == 2,
    }
    objs = {}
    for name, pred in parts.items():
        objs[name] = extract(body, name, pred)
    glass = {}
    for name, o in list(objs.items()) + [("body", body)]:
        gname = "glass" if name == "body" else "glass_" + name
        glass[name] = extract(o, gname, lambda f, pan: f.material_index == gi)
    for name, o in objs.items():
        thicken(o)

    bm = bmesh.new()
    bm.from_mesh(body.data)
    bmesh.ops.reverse_faces(bm, faces=bm.faces)
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * 0.012
    for f in bm.faces:
        f.material_index = 0
    me = bpy.data.meshes.new("interior_liner")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat("suede"))
    lin = bpy.data.objects.new("interior_liner", me)
    coll("car").objects.link(lin)
    for p in me.polygons:
        p.use_smooth = True

    for side, sx in (("l", -1), ("r", 1)):
        a = Vector((sx * 0.86, 0.90, 0.80))
        h = empty("door_hinge_" + side, a, Vector((math.cos(math.radians(14)), 0, -sx * math.sin(math.radians(14)))))
        h["open_axis"] = "Y"
        d = objs["door_" + side]
        bpy.context.view_layer.update()
        c = sum((d.matrix_world @ v.co for v in d.data.vertices), Vector()) / len(d.data.vertices)
        best = None
        for sgn in (1, -1):
            M = h.matrix_world @ Matrix.Rotation(math.radians(66.0 * sgn), 4, "Y") @ h.matrix_world.inverted()
            z = (M @ c).z
            if best is None or z > best[0]:
                best = (z, sgn)
        h["open_deg"] = 66.0 * best[1]
        parent(d, h)
        if glass.get("door_" + side):
            parent(glass["door_" + side], h)
    h = empty("trunk_hinge", (0, -2.12, 0.85))
    h["open_axis"] = "X"
    h["open_deg"] = 48.0
    parent(objs["trunk"], h)
    if glass.get("trunk"):
        parent(glass["trunk"], h)
    w = empty("wing_pivot", (0, -2.23, 1.03))
    w["open_axis"] = "X"
    w["open_deg"] = -55.0
    parent(bpy.data.objects["wing_main"], w)


def pose(open_amount=1.0):
    for n in ("door_hinge_l", "door_hinge_r", "trunk_hinge", "wing_pivot"):
        h = bpy.data.objects.get(n)
        if not h:
            continue
        if "rest_q" not in h:
            h["rest_q"] = list(h.rotation_euler.to_quaternion())
        from mathutils import Quaternion
        q0 = Quaternion(h["rest_q"])
        ax = Vector((1, 0, 0)) if h["open_axis"] == "X" else Vector((0, 1, 0))
        q = q0 @ Quaternion(ax, math.radians(h["open_deg"]) * open_amount)
        h.rotation_euler = q.to_euler()
