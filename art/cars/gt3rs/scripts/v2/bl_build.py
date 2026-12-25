import sys, importlib
import bpy

V2 = "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/scripts/v2"
if V2 not in sys.path:
    sys.path.insert(0, V2)
import cam as C


def collection(name):
    c = bpy.data.collections.get(name)
    if c is None:
        c = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(c)
    return c


def setup_cams():
    importlib.reload(C)
    out = {}
    for k, c in C.load_cams().items():
        out[k] = C.to_blender(c, "refcam_" + k)
    return out


def render(cam_name, path, w=2000, h=1125, engine="BLENDER_WORKBENCH"):
    sc = bpy.context.scene
    sc.camera = bpy.data.objects[cam_name]
    sc.render.resolution_x = w; sc.render.resolution_y = h; sc.render.resolution_percentage = 100
    sc.render.engine = engine
    sc.render.filepath = path
    sc.render.image_settings.file_format = "PNG"
    if engine == "BLENDER_WORKBENCH":
        sh = sc.display.shading
        sh.light = "STUDIO"; sh.color_type = "SINGLE"; sh.single_color = (0.75, 0.75, 0.78)
        sh.show_cavity = True; sh.show_specular_highlight = True; sh.show_shadows = False
        sc.display.render_aa = "8"
    bpy.ops.render.render(write_still=True)
    return path


def silhouette(cam_name, path, w=2000, h=1125):
    sc = bpy.context.scene
    sc.camera = bpy.data.objects[cam_name]
    sc.render.resolution_x = w; sc.render.resolution_y = h; sc.render.resolution_percentage = 100
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    sh = sc.display.shading
    sh.light = "FLAT"; sh.color_type = "SINGLE"; sh.single_color = (1, 1, 1)
    sh.show_cavity = False; sh.show_shadows = False
    sc.display.render_aa = "OFF"
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    sc.render.film_transparent = False
    sc.render.image_settings.color_mode = "RGB"
    return path
