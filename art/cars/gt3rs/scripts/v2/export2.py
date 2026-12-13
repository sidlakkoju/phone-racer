import bpy, os, io, contextlib, sys
from pathlib import Path

CARS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(CARS))
import wheel_wells

GLB = str(CARS.parents[1] / "game/cars/gt3rs/gt3rs.glb")


def tri_count(ob):
    dg = bpy.context.evaluated_depsgraph_get()
    oe = ob.evaluated_get(dg)
    me = oe.to_mesh()
    n = sum(len(p.vertices) - 2 for p in me.polygons)
    oe.to_mesh_clear()
    return n


def export(path=GLB):
    # The saved scene has absolute texture paths from the original checkout.
    for image in bpy.data.images:
        local = CARS / "gt3rs/textures" / (image.name + ".png")
        if local.is_file():
            image.filepath = str(local)
            image.reload()
    col = bpy.data.collections["car"]
    bpy.ops.object.select_all(action="DESELECT")
    names = []
    for ob in col.objects:
        if ob.type != "MESH":
            continue
        ob.hide_set(False); ob.hide_render = False
        ob.select_set(True)
        names.append(ob.name)
        if ob.data.name != ob.name:
            old = bpy.data.meshes.get(ob.name)
            if old is not None and old is not ob.data:
                old.name = ob.name + "_old"
            ob.data.name = ob.name
    bpy.context.view_layer.objects.active = col.objects[names[0]]
    kw = dict(filepath=path, export_format="GLB", use_selection=True, export_apply=True, export_yup=True,
              export_cameras=False, export_lights=False, export_extras=False, export_animations=False,
              export_normals=True, export_texcoords=True, export_materials="EXPORT")
    props = bpy.ops.export_scene.gltf.get_rna_type().properties
    if "export_vertex_color" in props:
        kw["export_vertex_color"] = "ACTIVE"
    if "export_active_vertex_color_when_no_material" in props:
        kw["export_active_vertex_color_when_no_material"] = True
    if "export_all_vertex_colors" in props:
        kw["export_all_vertex_colors"] = False
    with wheel_wells.porsche_export(), contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        bpy.ops.export_scene.gltf(**kw)
        tris = {n: tri_count(bpy.data.objects[n]) for n in names}
    mats = sorted({s.material.name for n in names for s in bpy.data.objects[n].material_slots if s.material})
    return {"path": path, "size": os.path.getsize(path), "tris": tris, "total": sum(tris.values()), "materials": mats}
