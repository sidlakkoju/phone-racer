"""Turn Poly Haven rock scans into the sea stacks and shore boulders (Blender, headless).

    blender -b --factory-startup -P art/env/scripts/shore_rocks.py -- <scans> [names]

<scans> holds each scan's 2K glTF download as <id>/<id>.gltf. Every rock gets a mesh and
packed textures in game/tools/frontier/rocks for the desktop and a light set in
game/env/shore for phones and the web: `_ar` is colour with occlusion in alpha, `_nr` the
OpenGL normal's X and Y and roughness. A rock that stands in the sea also gets `_wash`: how
far each point round it is from the stone at the waterline, 0 to 1 over `WASH` metres
before scaling.
"""
from math import radians
from pathlib import Path
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
import numpy as np

ROOT = Path(__file__).resolve().parents[3]
FULL = ROOT / "game/tools/frontier/rocks"
LITE = ROOT / "game/env/shore"
WASH_SIDE = 96

# scan, how it is turned, waterline as a share of the height (None on land), triangles, light triangles, texture, light texture
UP = Matrix.Identity(4)
ROCKS = {
    # A weathered block the shape of a sea stack, as it lies, on its end and on its side.
    "stack_a": ("boulder_01", UP, 0.10, 24000, 1800, 2048, 512),
    "stack_b": ("boulder_01", Matrix.Rotation(radians(78), 4, "X"), 0.3, 24000, 1800, 0, 0),
    "stack_c": ("boulder_01", Matrix.Rotation(radians(-112), 4, "Y"), 0.24, 24000, 1800, 0, 0),
    "shore_a": ("coast_land_rocks_02", UP, None, 20000, 1500, 2048, 512),
    "shore_b": ("coast_land_rocks_03", UP, None, 20000, 1500, 2048, 512),
    "block": ("namaqualand_boulder_03", UP, None, 6000, 420, 1024, 256),
}


def pixels(path, size, space="sRGB"):
    image = bpy.data.images.load(str(path))
    image.colorspace_settings.name = space
    image.scale(size, size)
    out = np.empty(size * size * 4, dtype=np.float32)
    image.pixels.foreach_get(out)
    return out.reshape(size, size, 4)


def save(array, path, quality=78):
    side = array.shape[0]
    image = bpy.data.images.new(path.stem, side, side, alpha=True)
    image.colorspace_settings.name = "Non-Color"
    image.alpha_mode = "CHANNEL_PACKED"
    image.pixels.foreach_set(array.astype(np.float32).ravel())
    image.file_format = "WEBP"
    image.save(filepath=str(path), quality=quality)
    hd = "true" if FULL in path.parents else "false"
    Path(f"{path}.import").write_text('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[params]\n\n'
        f"compress/mode={0 if quality == 100 else 2}\ncompress/high_quality={hd}\nmipmaps/generate=true\ndetect_3d/compress_to=0\n")


def textures(scan, name, folder, size, lite):
    source = folder / "textures"
    rgba = pixels(source / f"{scan}_diff_2k.jpg", size)
    arm = pixels(source / f"{scan}_arm_2k.jpg", size, "Non-Color")
    normal = pixels(source / f"{scan}_nor_gl_2k.jpg", size, "Non-Color")
    rgba[..., 3] = arm[..., 0]
    out = LITE if lite else FULL
    save(rgba, out / f"{name}_ar.webp")
    if not lite:
        normal[..., 2] = arm[..., 1]
        normal[..., 3] = 1.0
        save(normal, out / f"{name}_nr.webp")


def export(ob, triangles, path):
    copy = ob.copy()
    copy.data = ob.data.copy()
    bpy.context.collection.objects.link(copy)
    bpy.ops.object.select_all(action="DESELECT")
    copy.select_set(True)
    bpy.context.view_layer.objects.active = copy
    copy.modifiers.new("tris", "TRIANGULATE")
    cut = copy.modifiers.new("cut", "DECIMATE")
    cut.ratio = triangles / sum(len(p.vertices) - 2 for p in copy.data.polygons)
    bpy.ops.object.convert(target="MESH")
    copy.data.materials.clear()
    for polygon in copy.data.polygons:
        polygon.use_smooth = True
    copy.name = copy.data.name = path.stem
    bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True, export_materials="NONE", export_yup=True, export_animations=False)
    print("ROCK", path.name, len(copy.data.polygons), [round(v, 2) for v in copy.dimensions], path.stat().st_size, flush=True)
    bpy.data.objects.remove(copy)


def wash(ob, path):
    """Seen from above, x to the right and the scan's -y (the game's +z) down."""
    tree = BVHTree.FromObject(ob, bpy.context.evaluated_depsgraph_get())
    points = np.array([v.co for v in ob.data.vertices])
    near = points[np.abs(points[:, 2]) < 0.1 * np.ptp(points[:, 2])]
    reach = float(np.abs(near[:, :2]).max()) * 1.5
    size = np.zeros((WASH_SIDE, WASH_SIDE, 4))
    size[..., 3] = 1.0
    for j in range(WASH_SIDE):
        for i in range(WASH_SIDE):
            x = ((i + 0.5) / WASH_SIDE * 2 - 1) * reach
            y = ((j + 0.5) / WASH_SIDE * 2 - 1) * reach
            hit = tree.find_nearest(Vector((x, y, 0.0)))
            size[j, i, :3] = min(hit[3] / (reach * 0.5), 1.0)
    save(size, path, 100)
    # FrontierShore.REACH holds these.
    print("WASH", path.name, "reach", round(reach, 3), flush=True)


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    scans = Path(args[0])
    for folder in (FULL, LITE):
        folder.mkdir(parents=True, exist_ok=True)
    for name in args[1:] or ROCKS:
        scan, turn, waterline, triangles, light, size, light_size = ROCKS[name]
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=str(scans / scan / f"{scan}.gltf"))
        first = next(o for o in bpy.data.objects if o.type == "MESH")
        first.data.transform(first.matrix_world)
        # Some scans come with every triangle apart, which can't be simplified.
        mesh = bmesh.new()
        mesh.from_mesh(first.data)
        bmesh.ops.remove_doubles(mesh, verts=mesh.verts, dist=max(first.dimensions) * 1e-5)
        mesh.to_mesh(first.data)
        mesh.free()
        ob = bpy.data.objects.new(name, first.data)
        ob.data.transform(turn)
        bpy.context.collection.objects.link(ob)
        points = np.array([v.co for v in ob.data.vertices])
        low, high = points.min(0), points.max(0)
        middle = (low + high) / 2
        level = low[2] + waterline * (high[2] - low[2]) if waterline else 0.0
        ob.data.transform(Matrix.Translation((-middle[0], -middle[1], -level)))
        export(ob, triangles, FULL / f"{name}.glb")
        export(ob, light, LITE / f"{name}.glb")
        # What a car hits.
        export(ob, 140 if name == "block" else 260, LITE / f"{name}_solid.glb")
        if waterline:
            wash(ob, LITE / f"{name}_wash.webp")
        if size:
            textures(scan, name, scans / scan, size, False)
            textures(scan, name, scans / scan, light_size, True)


main()
