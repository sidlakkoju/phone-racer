import bpy, sys, math, json
import numpy as np
from mathutils import Matrix, Vector

ROOT = "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs"
HD = ROOT + "/hd"
SRC = ROOT + "/reference/sketchfab/porsche_gt3_rs.glb"
sys.path.insert(0, ROOT + "/scripts/v2")

RIG = {"fl": (-0.815, 1.2285, 0.350), "fr": (0.815, 1.2285, 0.350), "rl": (-0.791, -1.2285, 0.367), "rr": (0.791, -1.2285, 0.367)}


def meshes():
    return [o for o in bpy.data.objects if o.type == "MESH"]


def bounds(o):
    M = np.array(o.matrix_world)
    n = len(o.data.vertices)
    co = np.empty(n * 3)
    o.data.vertices.foreach_get("co", co)
    P = co.reshape(-1, 3) @ M[:3, :3].T + M[:3, 3]
    return P.min(0), P.max(0)


def tris(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


def look_at(ob, eye, target):
    eye = Vector(eye); target = Vector(target)
    d = (target - eye).normalized()
    ob.location = eye
    ob.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def studio(strength=1.0):
    sc = bpy.context.scene
    w = bpy.data.worlds.get("hdworld") or bpy.data.worlds.new("hdworld")
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    nt.nodes.clear()
    bg = nt.nodes.new("ShaderNodeBackground")
    out = nt.nodes.new("ShaderNodeOutputWorld")
    sky = nt.nodes.new("ShaderNodeTexGradient")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Rotation"].default_value = (0, math.radians(90), 0)
    mp.inputs["Location"].default_value = (0.5, 0, 0)
    nt.links.new(tc.outputs["Generated"], mp.inputs["Vector"])
    nt.links.new(mp.outputs["Vector"], sky.inputs["Vector"])
    nt.links.new(sky.outputs["Fac"], ramp.inputs["Fac"])
    ramp.color_ramp.elements[0].position = 0.35
    ramp.color_ramp.elements[0].color = (0.25, 0.25, 0.27, 1)
    ramp.color_ramp.elements[1].position = 0.75
    ramp.color_ramp.elements[1].color = (1.0, 1.0, 1.0, 1)
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = strength
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])
    for name, loc, e in (("hd_key", (-4, 5, 6), 3.0), ("hd_fill", (5, -4, 4), 1.5)):
        if name not in bpy.data.objects:
            ld = bpy.data.lights.new(name, "SUN")
            ld.energy = e
            lo = bpy.data.objects.new(name, ld)
            sc.collection.objects.link(lo)
            look_at(lo, loc, (0, 0, 0.5))


def render(path, cam, w=2000, h=1125, engine="BLENDER_EEVEE", transparent=False):
    sc = bpy.context.scene
    sc.camera = cam
    sc.render.resolution_x = w; sc.render.resolution_y = h; sc.render.resolution_percentage = 100
    try:
        sc.render.engine = engine
    except Exception:
        sc.render.engine = "BLENDER_EEVEE_NEXT"
    sc.render.film_transparent = transparent
    sc.render.dither_intensity = 1.0
    sc.render.image_settings.color_mode = "RGBA" if transparent else "RGB"
    sc.render.image_settings.file_format = "PNG"
    sc.render.filepath = path
    sc.view_settings.view_transform = "Standard"
    bpy.ops.render.render(write_still=True)


def cam_free(name, eye, target, lens=50):
    cd = bpy.data.cameras.get(name) or bpy.data.cameras.new(name)
    ob = bpy.data.objects.get(name)
    if ob is None:
        ob = bpy.data.objects.new(name, cd)
        bpy.context.scene.collection.objects.link(ob)
    cd.lens = lens
    cd.clip_start = 0.05; cd.clip_end = 200
    look_at(ob, eye, target)
    return ob


def ref_cams():
    import cam as C
    out = {}
    for k, c in C.load_cams().items():
        ob = C.to_blender(c, "refcam_" + k)
        out[k] = (ob, c)
    return out
