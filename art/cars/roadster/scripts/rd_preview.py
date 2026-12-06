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


MATCH = {
    "f34": dict(loc=(-5.2, 7.6, 1.35), lens=58, tgt=(0.1, 0.2, 0.52), res=(1500, 1100)),
    "r34": dict(loc=(-6.4, -7.2, 1.45), lens=58, tgt=(0.0, -0.1, 0.5), res=(1500, 1000)),
    "front": dict(loc=(0.0, 12.0, 0.95), lens=95, tgt=(0, 0, 0.6), res=(1500, 800)),
    "rear": dict(loc=(0.0, -9.0, 0.42), lens=70, tgt=(0, 0, 0.62), res=(1500, 1000)),
    "rear_high": dict(loc=(0.0, -6.5, 5.2), lens=70, tgt=(0, -0.3, 0.6), res=(1500, 1000)),
    "front_high": dict(loc=(0.0, 6.5, 5.2), lens=70, tgt=(0, 0.3, 0.6), res=(1500, 1000)),
    "top": dict(loc=(0.0, 0.0, 16.0), lens=95, tgt=(0, 0, 0.5), res=(1600, 900), upx=True),
    "side": dict(loc=(-15.0, 1.2, 1.0), lens=100, tgt=(0, 0, 0.62), res=(1800, 700)),
    "bottom": dict(loc=(0.0, 0.0, -16.0), lens=95, tgt=(0, 0, 0.3), res=(1600, 900), under=True, upx=True),
    "rear_low": dict(loc=(1.3, -5.2, 0.55), lens=50, tgt=(0, -2.2, 0.5), res=(1500, 1000)),
    "rear_close": dict(loc=(0.0, -5.0, 0.6), lens=60, tgt=(0, -2.2, 0.5), res=(1500, 1000)),
    "under_rear": dict(loc=(0.0, -4.2, 0.12), lens=35, tgt=(0, -2.0, 0.35), res=(1500, 1000)),
    "under_34": dict(loc=(-3.2, 4.6, -2.6), lens=40, tgt=(0, 0.2, 0.2), res=(1500, 1000), under=True),
    "pack_front": dict(loc=(2.6, 2.9, 1.0), lens=45, tgt=(0.1, 0.5, 0.2), res=(1500, 900)),
    "cutaway": dict(loc=(-3.4, -3.6, 2.6), lens=40, tgt=(0, -0.2, 0.25), res=(1500, 1000)),
    "cutaway_du": dict(loc=(-1.5, -2.9, 1.2), lens=45, tgt=(0, -1.3, 0.33), res=(1500, 1000)),
    "nose": dict(loc=(-3.3, 5.6, 1.55), lens=70, tgt=(-0.15, 1.9, 0.55), res=(1400, 1050)),
    "dbg_fender": dict(loc=(-2.6, 3.6, 1.9), lens=60, tgt=(-0.6, 1.7, 0.6), res=(1300, 900)),
    "dbg_tip": dict(loc=(-2.4, -3.2, 2.2), lens=60, tgt=(-0.6, -1.3, 0.95), res=(1300, 900)),
    "museum_r34": dict(loc=(3.4, -4.6, 1.5), lens=28, tgt=(0.0, -0.6, 0.6), res=(1500, 1125)),
    "museum_f34": dict(loc=(-3.6, 4.8, 1.45), lens=35, tgt=(0.0, 0.3, 0.55), res=(1500, 1125)),
}


def studio(on=True):
    sc = bpy.context.scene
    setup()
    c = coll("studio")
    for n in ("key", "fill", "st_key", "st_rim", "st_fill", "st_ground"):
        if n in bpy.data.objects:
            bpy.data.objects.remove(bpy.data.objects[n], do_unlink=True)
    bg = sc.world.node_tree.nodes.get("Background")
    if not on:
        setup()
        return
    bg.inputs[1].default_value = 1.0
    nt = sc.world.node_tree
    for n in [n for n in nt.nodes if n.name.startswith("st_")]:
        nt.nodes.remove(n)
    tc = nt.nodes.new("ShaderNodeTexCoord")
    sp = nt.nodes.new("ShaderNodeSeparateXYZ")
    rp = nt.nodes.new("ShaderNodeValToRGB")
    for n, nm in ((tc, "st_tc"), (sp, "st_sp"), (rp, "st_rp")):
        n.name = nm
    e = rp.color_ramp.elements
    e[0].position = 0.0
    e[0].color = (0.10, 0.10, 0.10, 1)
    e[1].position = 1.0
    e[1].color = (1.25, 1.22, 1.16, 1)
    m = rp.color_ramp.elements.new(0.08)
    m.color = (0.34, 0.33, 0.31, 1)
    m2 = rp.color_ramp.elements.new(0.45)
    m2.color = (0.62, 0.60, 0.57, 1)
    nt.links.new(tc.outputs["Generated"], sp.inputs[0])
    nt.links.new(sp.outputs["Z"], rp.inputs[0])
    nt.links.new(rp.outputs[0], bg.inputs[0])
    try:
        sc.eevee.use_raytracing = True
    except AttributeError:
        pass
    me = bpy.data.meshes.new("st_ground")
    me.from_pydata([(-40, -40, -0.001), (40, -40, -0.001), (40, 40, -0.001), (-40, 40, -0.001)], [], [(0, 1, 2, 3)])
    g = bpy.data.objects.new("st_ground", me)
    me.materials.append(mat("ground"))
    c.objects.link(g)
    for name, loc, size, power in (("st_key", (-3.5, 3.5, 6.0), 7.0, 700), ("st_rim", (5.0, -6.0, 4.0), 5.0, 130), ("st_fill", (-7.0, -3.0, 2.5), 6.0, 120)):
        l = bpy.data.lights.new(name, "AREA")
        l.energy = power
        l.specular_factor = 0.15
        l.size = size
        o = bpy.data.objects.new(name, l)
        o.location = loc
        d = Vector((0, 0, 0.5)) - Vector(loc)
        o.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        c.objects.link(o)


def match(names, outdir, tag="m"):
    sc = bpy.context.scene
    for n in names:
        v = MATCH[n]
        cam = sc.camera if sc.camera and sc.camera.name == "pv_cam" else bpy.data.objects["pv_cam"]
        sc.camera = cam
        cam.location = v["loc"]
        d = Vector(v["tgt"]) - Vector(v["loc"])
        cam.rotation_euler = d.to_track_quat("-Z", "X" if v.get("upx") else "Y").to_euler()
        cam.data.type = "PERSP"
        cam.data.lens = v["lens"]
        cam.data.shift_x = 0
        cam.data.shift_y = 0
        cam.data.clip_end = 200
        sc.render.resolution_x, sc.render.resolution_y = v["res"]
        sc.render.resolution_percentage = 100
        sc.render.image_settings.file_format = "JPEG"
        sc.render.image_settings.quality = 90
        sc.render.filepath = outdir + "/" + tag + "_" + n + ".jpg"
        g = bpy.data.objects.get("st_ground")
        bg = sc.world.node_tree.nodes.get("Background")
        old = bg.inputs[1].default_value, tuple(bg.inputs[0].default_value)
        if v.get("under"):
            if g:
                g.hide_render = True
            bg.inputs[0].default_value = (0.5, 0.5, 0.52, 1)
            bg.inputs[1].default_value = 1.0
        bpy.ops.render.render(write_still=True)
        if g:
            g.hide_render = False
        bg.inputs[1].default_value = old[0]
        bg.inputs[0].default_value = old[1]
