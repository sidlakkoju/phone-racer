import bpy, sys, os
import numpy as np
sys.path.insert(0, "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/hd/scripts")
import hdlib as H
import imgtool as T
bpy.ops.wm.open_mainfile(filepath=H.HD + "/work/stage0.blend")
os.makedirs(H.HD + "/work/tex", exist_ok=True)
tiles = []
for im in sorted(bpy.data.images, key=lambda i: int(i.name.split("_")[1]) if "_" in i.name else 99):
    if im.size[0] == 0: continue
    a = np.array(im.pixels[:]).reshape(im.size[1], im.size[0], im.channels)[::-1]
    rgb = a[:, :, :3]
    al = a[:, :, 3:4] if im.channels == 4 else np.ones_like(rgb[:, :, :1])
    print(im.name, im.size[:], im.channels, "alpha min %.2f mean %.2f" % (al.min(), al.mean()), im.file_format)
    t = T.resize(np.ascontiguousarray((rgb * al + 0.5 * (1 - al) * np.array([1, 0, 1])).astype(np.float32)), 384, 384)
    T.text(t, 4, 4, im.name.split("_")[1], (1, 1, 0), 4)
    tiles.append(t)
while len(tiles) % 5: tiles.append(np.zeros_like(tiles[0]))
rows = [np.concatenate(tiles[i:i + 5], axis=1) for i in range(0, len(tiles), 5)]
T.save(H.HD + "/work/tex/sheet.png", np.concatenate(rows, axis=0))
for m in bpy.data.materials:
    if not m.node_tree: continue
    for n in m.node_tree.nodes:
        if n.type == "TEX_IMAGE" and n.image:
            for l in n.outputs["Color"].links + n.outputs["Alpha"].links:
                print("  ", m.name, n.image.name, "->", l.to_node.name, l.to_socket.name)
