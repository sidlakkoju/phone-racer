import bpy, sys, json, importlib
import numpy as np
from mathutils import Matrix
sys.path.insert(0, "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/hd/scripts")
import hdlib as H, classify as C

Z_SHIFT = 0.0
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=H.SRC, merge_vertices=True)
ms = H.meshes()
for o in ms:
    M = o.matrix_world.copy()
    o.data.transform(M)
    if M.determinant() < 0:
        o.data.flip_normals()
for o in ms:
    o.parent = None
    o.matrix_world = Matrix.Identity(4)
for o in list(bpy.data.objects):
    if o.type != "MESH":
        bpy.data.objects.remove(o)
rims = [o for o in ms if "wheels_chrome_1" in o.name]
cy = np.array([sum(H.bounds(o)) / 2 for o in rims])
yf = cy[cy[:, 1] < 0][:, 1].mean(); yr = cy[cy[:, 1] > 0][:, 1].mean()
s = 2.457 / (yr - yf)
T = Matrix.Translation((0, (yf + yr) / 2 * s, Z_SHIFT)) @ Matrix.Diagonal((-s, -s, s, 1))
info = dict(scale=s, native_wheelbase=float(yr - yf), native_hub_z=float(cy[:, 2].mean()), native_hub_x=float(np.abs(cy[:, 0]).mean()), z_shift=Z_SHIFT, y_shift=float((yf + yr) / 2 * s))
dropped = 0
for o in ms:
    o.data.transform(T)
    o.data.update()
    if C.dropped(o.name):
        dropped += H.tris(o)
        bpy.data.objects.remove(o)
        continue
    stem, tok = C.parse(o.name)
    imgs = []
    for sl in o.material_slots:
        if sl.material and sl.material.node_tree:
            imgs += [n.image.name for n in sl.material.node_tree.nodes if n.type == "TEX_IMAGE" and n.image]
    o["stem"] = stem; o["tok"] = tok
    o["rig"] = C.rig(stem, tok, imgs)
    o["mat"] = C.material(stem, tok, imgs)
    o["src_mat"] = o.material_slots[0].material.name if o.material_slots else ""
info["dropped_variant_tris"] = dropped
info["tris"] = sum(H.tris(o) for o in H.meshes())
info["verts"] = sum(len(o.data.vertices) for o in H.meshes())
json.dump(info, open(H.HD + "/work/stage1.json", "w"), indent=1)
bpy.ops.wm.save_as_mainfile(filepath=H.HD + "/work/stage1.blend")
print("INFO", json.dumps(info))
