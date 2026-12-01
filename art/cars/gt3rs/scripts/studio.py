import bpy, math, os
from mathutils import Vector
import common
from common import *


def clear_default():
    for n in ("Cube", "Light", "Camera"):
        o = bpy.data.objects.get(n)
        if o is not None:
            bpy.data.objects.remove(o, do_unlink=True)


def look_at(ob, target):
    d = Vector(target) - ob.location
    ob.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def camera(name, loc, target, ortho=None, lens=70):
    o = bpy.data.objects.get(name)
    if o is None:
        cam = bpy.data.cameras.new(name)
        o = bpy.data.objects.new(name, cam)
        get_collection("studio").objects.link(o)
    o.location = loc
    look_at(o, target)
    if ortho:
        o.data.type = "ORTHO"
        o.data.ortho_scale = ortho
    else:
        o.data.type = "PERSP"
        o.data.lens = lens
    o.data.clip_start = 0.05
    o.data.clip_end = 200
    return o


def world(mode="studio"):
    w = bpy.data.worlds.get("studio") or bpy.data.worlds.new("studio")
    bpy.context.scene.world = w
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    nt.links.new(geo.outputs["Incoming"], sep.inputs[0])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    mp = nt.nodes.new("ShaderNodeMapRange")
    mp.inputs[1].default_value = -1
    mp.inputs[2].default_value = 1
    nt.links.new(sep.outputs["Z"], mp.inputs[0])
    if mode == "stripes":
        wave = nt.nodes.new("ShaderNodeMath")
        wave.operation = "MULTIPLY"
        wave.inputs[1].default_value = 40
        nt.links.new(mp.outputs[0], wave.inputs[0])
        fr = nt.nodes.new("ShaderNodeMath")
        fr.operation = "FRACT"
        nt.links.new(wave.outputs[0], fr.inputs[0])
        st = nt.nodes.new("ShaderNodeMath")
        st.operation = "GREATER_THAN"
        st.inputs[1].default_value = 0.5
        nt.links.new(fr.outputs[0], st.inputs[0])
        nt.links.new(st.outputs[0], bg.inputs["Color"])
        bg.inputs["Strength"].default_value = 1.2
    else:
        nt.links.new(mp.outputs[0], ramp.inputs[0])
        e = ramp.color_ramp.elements
        e[0].position = 0.0
        e[0].color = (0.02, 0.02, 0.022, 1)
        e[1].position = 1.0
        e[1].color = (0.55, 0.57, 0.6, 1)
        e[0].color = (0.30, 0.30, 0.31, 1)
        e[1].color = (0.25, 0.26, 0.28, 1)
        for pos, col in ((0.49, (0.45, 0.45, 0.46, 1)), (0.51, (0.95, 0.96, 0.98, 1)), (0.60, (0.55, 0.57, 0.60, 1)), (0.74, (0.50, 0.52, 0.55, 1)),
                         (0.78, (1.6, 1.6, 1.6, 1)), (0.88, (1.6, 1.6, 1.6, 1)), (0.92, (0.35, 0.36, 0.38, 1))):
            el = e.new(pos)
            el.color = col
        nt.links.new(ramp.outputs[0], bg.inputs["Color"])
        bg.inputs["Strength"].default_value = 0.55
    nt.links.new(bg.outputs[0], out.inputs[0])


def lights():
    specs = [("key", (-4, 6, 6), 500, 6), ("fill", (6, 2, 4), 150, 8), ("rim", (0, -7, 5), 300, 6), ("top", (0, 0, 7), 150, 9)]
    for name, loc, power, size in specs:
        o = bpy.data.objects.get(name)
        if o is None:
            l = bpy.data.lights.new(name, "AREA")
            o = bpy.data.objects.new(name, l)
            get_collection("studio").objects.link(o)
        o.data.energy = power
        o.data.size = size
        o.location = loc
        look_at(o, (0, 0, 0.5))


def ground():
    if bpy.data.objects.get("ground") is None:
        s = 40
        ob = new_object("ground", [(-s, -s, 0), (s, -s, 0), (s, s, 0), (-s, s, 0)], [(0, 1, 2, 3)], "studio")
        m = mat("ground")
        b = m.node_tree.nodes.get("Principled BSDF")
        b.inputs["Base Color"].default_value = (0.25, 0.25, 0.26, 1)
        b.inputs["Roughness"].default_value = 0.6
        ob.data.materials.append(m)


def setup():
    clear_default()
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.render.resolution_x = 1600
    sc.render.resolution_y = 900
    sc.render.resolution_percentage = 100
    sc.render.image_settings.file_format = "PNG"
    try:
        sc.eevee.use_raytracing = True
        sc.eevee.taa_render_samples = 32
    except Exception:
        pass
    sc.view_settings.view_transform = "Standard"
    world()
    lights()
    ground()
    cams()


def cams():
    camera("cam_side", (-20, 0, 0.7), (0, 0, 0.7), ortho=5.4)
    camera("cam_side_r", (20, 0, 0.7), (0, 0, 0.7), ortho=5.4)
    camera("cam_front", (0, 20, 0.7), (0, 0, 0.7), ortho=3.2)
    camera("cam_rear", (0, -20, 0.7), (0, 0, 0.7), ortho=3.2)
    camera("cam_top", (0, 0, 20), (0, 0, 0), ortho=5.4)
    bpy.data.objects["cam_top"].rotation_euler = (0, 0, math.radians(-90))
    camera("cam_34f", (-5.6, 7.6, 2.3), (0, 0.0, 0.55), lens=70)
    camera("cam_34r", (5.8, -7.4, 2.5), (0, 0.0, 0.55), lens=70)
    camera("cam_34low", (-4.6, 7.2, 0.9), (0, 0.0, 0.55), lens=60)
    camera("cam_wheel_f", (-3.2, 2.6, 0.6), (-0.8, 1.23, 0.36), lens=85)
    camera("cam_wheel_r", (-3.2, -0.2, 0.6), (-0.8, -1.23, 0.37), lens=85)
    camera("cam_cockpit", (-0.365, -0.45, 1.05), (-0.33, 1.0, 0.84), lens=18)
    camera("cam_int_door", (-1.6, 0.25, 1.25), (0.1, -0.2, 0.7), lens=35)
    camera("cam_int_top", (0.0, 1.9, 1.75), (0.0, -0.3, 0.75), lens=35)
    camera("cam_int_rear", (0.55, -1.6, 1.5), (-0.2, 0.2, 0.75), lens=30)
    camera("cam_hero_f", (-4.3, 6.4, 1.45), (0.0, 0.1, 0.55), lens=55)
    camera("cam_hero_r", (-4.6, -6.3, 1.6), (0.0, -0.1, 0.6), lens=55)
    camera("cam_seat", (-1.3, 0.75, 1.35), (0.1, -0.35, 0.75), lens=28)
    camera("cam_34rl", (-5.8, -7.4, 1.6), (0, 0.0, 0.55), lens=70)


def render(gate, names=("side", "front", "rear", "top", "34f", "34r"), suffix="", res=(1600, 900)):
    sc = bpy.context.scene
    sc.render.resolution_x, sc.render.resolution_y = res
    d = ROOT + "/reviews/" + gate
    os.makedirs(d, exist_ok=True)
    out = []
    for n in names:
        sc.camera = bpy.data.objects["cam_" + n]
        sc.render.filepath = d + "/" + n + suffix + ".png"
        bpy.ops.render.render(write_still=True)
        out.append(sc.render.filepath)
    return out


def sheet(path, names=("side", "top", "34f", "34r"), cols=2, tile=(800, 450), samples=16):
    import numpy as np
    sc = bpy.context.scene
    sc.render.resolution_x, sc.render.resolution_y = tile
    old = sc.eevee.taa_render_samples
    sc.eevee.taa_render_samples = samples
    tmp = ROOT + "/reviews/_tmp.png"
    tiles = []
    for n in names:
        sc.camera = bpy.data.objects["cam_" + n]
        sc.render.filepath = tmp
        bpy.ops.render.render(write_still=True)
        img = bpy.data.images.load(tmp)
        a = np.empty(tile[0] * tile[1] * 4, dtype=np.float32)
        img.pixels.foreach_get(a)
        tiles.append(a.reshape(tile[1], tile[0], 4).copy())
        bpy.data.images.remove(img)
    rows = (len(names) + cols - 1) // cols
    W, H = tile[0] * cols, tile[1] * rows
    canvas = np.zeros((H, W, 4), dtype=np.float32)
    canvas[..., 3] = 1
    for k, t in enumerate(tiles):
        r, c = divmod(k, cols)
        y0 = H - (r + 1) * tile[1]
        canvas[y0:y0 + tile[1], c * tile[0]:(c + 1) * tile[0]] = t
    out = bpy.data.images.new("sheet", W, H)
    out.pixels.foreach_set(canvas.ravel())
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out.filepath_raw = path
    out.file_format = "PNG"
    out.save()
    bpy.data.images.remove(out)
    sc.eevee.taa_render_samples = old
    sc.render.resolution_x, sc.render.resolution_y = 1600, 900
    return path


def overlay(photo, out, cam_loc, ortho, size, target, k=2):
    import numpy as np
    sc = bpy.context.scene
    cam = camera("cam_overlay", cam_loc, target, ortho=ortho)
    W, H = size[0] * k, size[1] * k
    sc.render.resolution_x, sc.render.resolution_y = W, H
    sc.camera = cam
    tmp = ROOT + "/reviews/_tmp.png"
    sc.render.filepath = tmp
    old = sc.eevee.taa_render_samples
    sc.eevee.taa_render_samples = 16
    bpy.ops.render.render(write_still=True)
    sc.eevee.taa_render_samples = old
    img = bpy.data.images.load(tmp)
    a = np.empty(W * H * 4, dtype=np.float32)
    img.pixels.foreach_get(a)
    R = a.reshape(H, W, 4).copy()
    bpy.data.images.remove(img)
    ph = bpy.data.images.load(photo)
    pw, phh = ph.size
    b = np.empty(pw * phh * 4, dtype=np.float32)
    ph.pixels.foreach_get(b)
    P = b.reshape(phh, pw, 4)
    bpy.data.images.remove(ph)
    P = np.repeat(np.repeat(P, k, axis=0), k, axis=1)[:H, :W]
    canvas = np.zeros((H * 3, W, 4), dtype=np.float32)
    canvas[..., 3] = 1
    canvas[2 * H:3 * H, :, :3] = P[..., :3]
    canvas[H:2 * H, :, :3] = R[..., :3]
    canvas[0:H, :, :3] = 0.5 * P[..., :3] + 0.5 * R[..., :3]
    o = bpy.data.images.new("ov", W, H * 3)
    o.pixels.foreach_set(canvas.ravel())
    o.filepath_raw = out
    o.file_format = "PNG"
    o.save()
    bpy.data.images.remove(o)
    sc.render.resolution_x, sc.render.resolution_y = 1600, 900
    return out
