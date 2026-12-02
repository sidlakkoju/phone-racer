import bpy
import math
from mathutils import Vector
from rd_common import coll, mat

VIEWS = {
    "side": dict(loc=(-12, 0.07, 0.62), ortho=5.2),
    "side_r": dict(loc=(12, 0.07, 0.62), ortho=5.2),
    "front": dict(loc=(0, 12, 0.62), ortho=3.0),
    "rear": dict(loc=(0, -12, 0.62), ortho=3.0),
    "top": dict(loc=(0, 0.07, 12), ortho=5.2),
    "f34": dict(loc=(-3.6, 5.2, 1.5), lens=50, tgt=(0, 0.2, 0.5)),
    "r34": dict(loc=(-4.0, -5.0, 1.7), lens=50, tgt=(0, -0.2, 0.5)),
    "r34low": dict(loc=(2.2, -4.2, 0.6), lens=35, tgt=(0, -1.6, 0.55)),
    "high": dict(loc=(-3.0, -4.5, 4.5), lens=50, tgt=(0, 0, 0.5)),
    "open": dict(loc=(-4.6, -3.6, 2.6), lens=45, tgt=(0, -0.2, 0.7)),
    "cockpit": dict(loc=(-0.38, -0.25, 0.98), lens=18, tgt=(-0.2, 1.2, 0.72)),
    "fronthigh": dict(loc=(0, 5.5, 1.6), lens=50, tgt=(0, 0.5, 0.6)),
}


def setup():
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    if not sc.world:
        sc.world = bpy.data.worlds.new("World")
    sc.world.use_nodes = True
    bg = sc.world.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.55, 0.57, 0.6, 1)
    bg.inputs[1].default_value = 0.45
    c = coll("studio")
    for n in ("key", "fill"):
        if n in bpy.data.objects:
            bpy.data.objects.remove(bpy.data.objects[n], do_unlink=True)
    if True:
        for name, rot, e in (("key", (55, 0, -50), 2.4), ("fill", (65, 0, 150), 0.7)):
            l = bpy.data.lights.new(name, "SUN")
            l.energy = e
            l.angle = math.radians(20)
            o = bpy.data.objects.new(name, l)
            o.rotation_euler = [math.radians(a) for a in rot]
            c.objects.link(o)
    if "pv_cam" not in bpy.data.objects:
        cam = bpy.data.objects.new("pv_cam", bpy.data.cameras.new("pv_cam"))
        c.objects.link(cam)
    sc.camera = bpy.data.objects["pv_cam"]
    sc.view_settings.view_transform = "AgX"


def shot(view, path, res=(1500, 750), tgt=None):
    setup()
    sc = bpy.context.scene
    cam = sc.camera
    v = VIEWS[view] if isinstance(view, str) else view
    cam.location = v["loc"]
    t = Vector(tgt or v.get("tgt") or (0, v["loc"][1] if abs(v["loc"][0]) > 5 or v["loc"][2] > 5 else 0, v["loc"][2] if v["loc"][2] < 5 else 0))
    d = t - Vector(v["loc"])
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    if "ortho" in v:
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = v["ortho"]
    else:
        cam.data.type = "PERSP"
        cam.data.lens = v.get("lens", 50)
    cam.data.clip_end = 100
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.resolution_percentage = 100
    sc.render.filepath = path
    sc.render.image_settings.file_format = "JPEG"
    sc.render.image_settings.quality = 85
    bpy.ops.render.render(write_still=True)
