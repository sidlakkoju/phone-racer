import bpy, os
import common
from common import *

GLB = "/Users/siddharthlakkoju/Documents/Code/phone-racer/game/cars/gt3rs/gt3rs.glb"


def export(path=GLB):
    col = bpy.data.collections["car"]
    bpy.ops.object.select_all(action="DESELECT")
    names = []
    for ob in col.objects:
        if ob.type != "MESH":
            continue
        ob.hide_set(False)
        ob.select_set(True)
        names.append(ob.name)
    bpy.context.view_layer.objects.active = col.objects[names[0]]
    kw = dict(filepath=path, export_format="GLB", use_selection=True, export_apply=True, export_yup=True,
              export_cameras=False, export_lights=False, export_extras=False, export_animations=False,
              export_normals=True, export_texcoords=True, export_materials="EXPORT")
    props = bpy.ops.export_scene.gltf.get_rna_type().properties
    if "export_vertex_color" in props:
        kw["export_vertex_color"] = "ACTIVE"
        if "export_active_vertex_color_when_no_material" in props:
            kw["export_active_vertex_color_when_no_material"] = True
    for n in names:
        o = bpy.data.objects[n]
        if o.data.name != n:
            old = bpy.data.meshes.get(n)
            if old is not None and old is not o.data:
                old.name = n + "_old"
            o.data.name = n
    if "export_all_vertex_colors" in props:
        kw["export_all_vertex_colors"] = False
    import io, contextlib
    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        bpy.ops.export_scene.gltf(**kw)
    tris = {}
    for n in names:
        tris[n] = tri_count(bpy.data.objects[n])
    return {"path": path, "size": os.path.getsize(path), "tris": tris, "total": sum(tris.values())}
