"""Run with blender -b -P art/cars/gt3rs/hd/scripts/export_hd.py."""
import bpy, os, json, io, contextlib, sys
from pathlib import Path

HD = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HD.parents[1]))
import wheel_wells

GLB = str(HD.parents[3] / "game/cars/gt3rs/hd/gt3rs_hd.glb")
bpy.ops.wm.open_mainfile(filepath=str(HD / "gt3rs_hd.blend"))
wheel_wells.fit(roadster=False)
(HD / "work").mkdir(exist_ok=True)
os.makedirs(os.path.dirname(GLB), exist_ok=True)
car = bpy.data.collections["car"]
for o in bpy.data.objects:
    o.select_set(False)
names = []
for o in car.objects:
    # Keep the pivots and their motion metadata in the exported rig.
    if o.type in {"MESH", "EMPTY"}:
        o.hide_set(False); o.hide_render = False
        o.select_set(True)
        names.append(o.name)
bpy.context.view_layer.objects.active = car.objects[names[0]]
with contextlib.redirect_stdout(io.StringIO()):
    bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", use_selection=True, export_apply=True, export_yup=True, export_cameras=False, export_lights=False,
                              export_extras=True, export_animations=False, export_normals=True, export_texcoords=True, export_materials="EXPORT", export_tangents=False,
                              export_image_format="AUTO", export_vertex_color="MATERIAL")
print("GLB", os.path.getsize(GLB))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GLB)
out = {}
for o in bpy.data.objects:
    if o.type == "MESH":
        out[o.name] = dict(tris=len(o.data.loop_triangles), verts=len(o.data.vertices), parent=o.parent.name if o.parent else None, loc=[round(v, 4) for v in o.matrix_world.translation],
                           mats=[s.material.name for s in o.material_slots], uv=len(o.data.uv_layers), col=len(o.data.color_attributes))
    else:
        out[o.name] = dict(type=o.type)
res = dict(size=os.path.getsize(GLB), objects=out, total_tris=sum(v.get("tris", 0) for v in out.values()), total_verts=sum(v.get("verts", 0) for v in out.values()),
           surfaces=sum(len(v.get("mats", [])) for v in out.values()), materials=sorted(m.name for m in bpy.data.materials), images=[(i.name, tuple(i.size)) for i in bpy.data.images])
json.dump(res, open(HD / "work/export.json", "w"), indent=1)
print("EXPORT", json.dumps({k: res[k] for k in ("size", "total_tris", "total_verts", "surfaces", "materials", "images")}))
print("NONMESH", [k for k, v in out.items() if "type" in v])
bpy.ops.wm.save_as_mainfile(filepath=str(HD / "work/reimport.blend"))
