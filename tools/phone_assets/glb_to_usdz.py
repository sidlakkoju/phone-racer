import argparse
import math
import os
import re
import sys

import bmesh
import bpy

SUFFIX = re.compile(r"\.\d{3}$")


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("input")
    p.add_argument("output")
    p.add_argument("--max-tris", type=int, default=120000)
    p.add_argument("--texture", type=int, default=2048)
    p.add_argument("--min-object-tris", type=int, default=600)
    p.add_argument("--sharp-angle", type=float, default=40.0)
    return p.parse_args(argv)


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_glb(path):
    bpy.ops.import_scene.gltf(filepath=path, merge_vertices=True)


def mesh_objects():
    return [o for o in bpy.context.scene.objects if o.type == "MESH"]


def tri_count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def total_tris():
    return sum(tri_count(o) for o in mesh_objects())


def clean_names():
    for o in bpy.context.scene.objects:
        base = SUFFIX.sub("", o.name)
        if base != o.name and base not in bpy.data.objects:
            o.name = base
    for m in bpy.data.materials:
        base = SUFFIX.sub("", m.name)
        if base.lower().startswith("paint") and base != m.name and base not in bpy.data.materials:
            m.name = base


def single_user(obj):
    if obj.data.users > 1:
        obj.data = obj.data.copy()


VISIBLE = re.compile(r"^(body|body_aero|body_trim|glass|light_|branding|wing_|door_|trunk|bumper|skirt|cabin)")


def weld(mesh):
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(mesh)
    bm.free()


def decimate_object(o, ratio, sharp_angle):
    single_user(o)
    weld(o.data)
    with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o]):
        if o.data.has_custom_normals:
            bpy.ops.mesh.customdata_custom_splitnormals_clear()
        mod = o.modifiers.new("phone_decimate", "DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
        for poly in o.data.polygons:
            poly.use_smooth = True
        o.data.set_sharp_from_angle(angle=math.radians(sharp_angle))


def decimate(max_tris, min_object_tris, sharp_angle):
    for attempt in range(4):
        objs = mesh_objects()
        total = sum(tri_count(o) for o in objs)
        if total <= max_tris:
            return
        big = [o for o in objs if tri_count(o) >= min_object_tris]
        hidden = [o for o in big if not VISIBLE.match(o.name)]
        shown = [o for o in big if VISIBLE.match(o.name)]
        excess = total - max_tris
        hidden_total = sum(tri_count(o) for o in hidden)
        if attempt == 0 and hidden_total > 0:
            ratio = max(0.3, 1 - excess / hidden_total * 1.02)
            for o in hidden:
                decimate_object(o, ratio, sharp_angle)
            continue
        group = shown if attempt == 1 and shown else big
        group_total = sum(tri_count(o) for o in group)
        if group_total == 0:
            return
        ratio = max(0.05, 1 - excess / group_total * 1.02)
        for o in group:
            decimate_object(o, ratio, sharp_angle)


def export_usdz(path, texture):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    if os.path.exists(path):
        os.remove(path)
    bpy.ops.wm.usd_export(
        filepath=path,
        check_existing=False,
        export_animation=False,
        export_materials=True,
        generate_preview_surface=True,
        export_textures_mode="NEW",
        overwrite_textures=True,
        export_uvmaps=True,
        export_normals=True,
        export_lights=False,
        export_cameras=False,
        convert_world_material=False,
        convert_orientation=True,
        export_global_forward_selection="NEGATIVE_Z",
        export_global_up_selection="Y",
        triangulate_meshes=True,
        merge_parent_xform=True,
        export_custom_properties=False,
        usdz_downscale_size=str(texture) if str(texture) in ("256", "512", "1024", "2048", "4096") else "CUSTOM",
        usdz_downscale_custom_size=texture,
        root_prim_path="/root",
    )


def report(label, before, path):
    size = os.path.getsize(path) if os.path.exists(path) else 0
    print(f"PHONE_ASSET {label} tris {before} -> {total_tris()} size {size}")


def main():
    args = parse_args()
    reset_scene()
    import_glb(os.path.abspath(args.input))
    clean_names()
    before = total_tris()
    decimate(args.max_tris, args.min_object_tris, args.sharp_angle)
    export_usdz(os.path.abspath(args.output), args.texture)
    report(os.path.basename(args.output), before, args.output)


if __name__ == "__main__":
    main()
