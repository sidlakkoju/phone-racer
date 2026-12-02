import argparse
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glb_to_usdz


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("output")
    p.add_argument("--length", type=float, default=4.2)
    p.add_argument("--width", type=float, default=1.8)
    p.add_argument("--wheelbase", type=float, default=2.7)
    p.add_argument("--track", type=float, default=1.6)
    p.add_argument("--wheel-radius", type=float, default=0.33)
    p.add_argument("--wheel-width", type=float, default=0.24)
    p.add_argument("--color", type=float, nargs=3, default=[0.85, 0.2, 0.15])
    return p.parse_args(argv)


def material(name, color, metallic=0.0, roughness=0.5, emission=None, alpha=1.0, coat=0.0):
    m = bpy.data.materials.new(name)
    bsdf = m.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value = (*color, 1)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Coat Weight"].default_value = coat
    bsdf.inputs["Coat Roughness"].default_value = 0.04
    if emission is not None:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1)
        bsdf.inputs["Emission Strength"].default_value = 2.0
    if alpha < 1.0:
        bsdf.inputs["Alpha"].default_value = alpha
    return m


def new_object(name, bm, mats):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for m in mats:
        mesh.materials.append(m)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def apply_modifiers(obj):
    with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
        for mod in list(obj.modifiers):
            bpy.ops.object.modifier_apply(modifier=mod.name)


def bevel(obj, width, segments):
    mod = obj.modifiers.new("bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.harden_normals = False
    apply_modifiers(obj)
    for poly in obj.data.polygons:
        poly.use_smooth = True
    obj.data.set_sharp_from_angle(angle=math.radians(50))


def box(bm, x0, x1, y0, y1, z0, z1, mat=0, top_inset=None):
    verts = []
    for z in (z0, z1):
        ix = top_inset if (top_inset and z == z1) else (0, 0, 0, 0)
        for x, y in ((x0 + ix[0], y0 + ix[2]), (x1 - ix[1], y0 + ix[2]), (x1 - ix[1], y1 - ix[3]), (x0 + ix[0], y1 - ix[3])):
            verts.append(bm.verts.new((x, y, z)))
    faces = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    made = [bm.faces.new([verts[i] for i in f]) for f in faces]
    for f in made:
        f.material_index = mat
    return made


def build_body(a, mats):
    half_w = a.width / 2 - 0.05
    half_l = a.length / 2
    bm = bmesh.new()
    box(bm, -half_w, half_w, -half_l, half_l, 0.3, 0.8, top_inset=(0.04, 0.04, 0.06, 0.32))
    body = new_object("body", bm, [mats["paint"]])
    bevel(body, 0.09, 4)

    bm = bmesh.new()
    faces = box(bm, -half_w + 0.14, half_w - 0.14, -half_l + 1.05, half_l - 1.55, 0.76, 1.28, top_inset=(0.1, 0.1, 0.42, 0.38))
    for i, f in enumerate(faces):
        f.material_index = 0 if i == 1 else 1
    cabin = new_object("cabin", bm, [mats["paint"], mats["glass"]])
    bevel(cabin, 0.04, 3)

    bm = bmesh.new()
    box(bm, -half_w + 0.02, half_w - 0.02, half_l - 0.08, half_l + 0.04, 0.2, 0.36)
    box(bm, -half_w + 0.02, half_w - 0.02, -half_l - 0.04, -half_l + 0.08, 0.2, 0.36)
    box(bm, -half_w + 0.08, half_w - 0.08, -half_l + 0.3, half_l - 0.3, 0.14, 0.24)
    trim = new_object("body_trim", bm, [mats["trim_black"]])
    bevel(trim, 0.03, 2)

    bm = bmesh.new()
    for side in (-1, 1):
        x = side * (half_w - 0.3)
        box(bm, x - 0.2, x + 0.2, half_l - 0.02, half_l + 0.02, 0.5, 0.62)
    head = new_object("light_head", bm, [mats["light_head"]])
    bevel(head, 0.02, 2)

    bm = bmesh.new()
    for side in (-1, 1):
        x = side * (half_w - 0.28)
        box(bm, x - 0.22, x + 0.22, -half_l - 0.02, -half_l + 0.02, 0.52, 0.62)
    tail = new_object("light_tail", bm, [mats["light_tail"]])
    bevel(tail, 0.015, 2)


def build_wheel(name, x, y, a, mats):
    r = a.wheel_radius
    w = a.wheel_width
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=40, radius1=r, radius2=r, depth=w)
    for f in bm.faces:
        f.material_index = 0
    rim = bmesh.new()
    bmesh.ops.create_cone(rim, cap_ends=True, segments=40, radius1=r * 0.68, radius2=r * 0.68, depth=w + 0.012)
    for f in rim.faces:
        f.material_index = 1
    tmp = bpy.data.meshes.new("rim_tmp")
    rim.to_mesh(tmp)
    rim.free()
    bm.from_mesh(tmp)
    bpy.data.meshes.remove(tmp)
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.pi / 2, 3, "Y"))
    obj = new_object(name, bm, [mats["rubber"], mats["rim"]])
    bevel(obj, 0.025, 2)
    obj.location = (x, y, r)


def main():
    a = parse_args()
    glb_to_usdz.reset_scene()
    mats = {
        "paint": material("paint", a.color, metallic=0.6, roughness=0.32, coat=1.0),
        "glass": material("glass", (0.02, 0.025, 0.03), roughness=0.05, alpha=0.85),
        "trim_black": material("trim_black", (0.03, 0.03, 0.035), roughness=0.45),
        "rubber": material("rubber", (0.04, 0.04, 0.045), roughness=0.9),
        "rim": material("rim", (0.75, 0.76, 0.78), metallic=0.9, roughness=0.25),
        "light_head": material("lights_head", (0.9, 0.9, 0.85), emission=(1.0, 0.97, 0.9)),
        "light_tail": material("lights_tail", (0.5, 0.02, 0.02), emission=(0.6, 0.0, 0.0)),
    }
    build_body(a, mats)
    half_wb = a.wheelbase / 2
    half_t = a.track / 2 + 0.05
    for key, x, y in (("fl", -half_t, half_wb), ("fr", half_t, half_wb), ("rl", -half_t, -half_wb), ("rr", half_t, -half_wb)):
        build_wheel("wheel_" + key, x, y, a, mats)
    glb_to_usdz.export_usdz(os.path.abspath(a.output), 1024)
    glb_to_usdz.report(os.path.basename(a.output), glb_to_usdz.total_tris(), a.output)


if __name__ == "__main__":
    main()
