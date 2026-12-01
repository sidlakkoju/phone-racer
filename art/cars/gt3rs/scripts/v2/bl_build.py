import sys, importlib
import numpy as np
import bpy

V2 = "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/scripts/v2"
if V2 not in sys.path:
    sys.path.insert(0, V2)
import spline, shell, design, edits, cam as C, imgtool as T


def reload_all():
    for m in (spline, shell, edits, design, C, T):
        importlib.reload(m)


def collection(name):
    c = bpy.data.collections.get(name)
    if c is None:
        c = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(c)
    return c


def put_mesh(name, verts, faces, coll="car", smooth=True):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(map(float, v)) for v in verts], [], [tuple(map(int, f)) for f in faces])
    me.update()
    if smooth:
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    ob = bpy.data.objects.get(name)
    if ob is None:
        ob = bpy.data.objects.new(name, me)
        collection(coll).objects.link(ob)
    else:
        old = ob.data
        ob.data = me
        if old.users == 0:
            bpy.data.meshes.remove(old)
    return ob


def grid_mesh(G, mirror=True):
    nu, nv = G.shape[:2]
    V = G.reshape(-1, 3)
    idx = np.arange(nu * nv).reshape(nu, nv)
    F = np.stack([idx[:-1, :-1], idx[:-1, 1:], idx[1:, 1:], idx[1:, :-1]], axis=-1).reshape(-1, 4)
    if not mirror:
        return V, F
    V2 = V.copy(); V2[:, 0] *= -1
    idx2 = idx + nu * nv
    idx2[:, 0] = idx[:, 0]
    F2 = np.stack([idx2[:-1, :-1], idx2[1:, :-1], idx2[1:, 1:], idx2[:-1, 1:]], axis=-1).reshape(-1, 4)
    return np.concatenate([V, V2]), np.concatenate([F, F2])


def build_shell(mu=6, mv=6, name="body_shell"):
    reload_all()
    sh = design.make()
    us, vs, G = sh.eval_grid(mu, mv)
    V, F = grid_mesh(G)
    ob = put_mesh(name, V, F)
    if "paint" in bpy.data.materials and not ob.data.materials:
        ob.data.materials.append(bpy.data.materials["paint"])
    return ob


def setup_cams():
    importlib.reload(C)
    out = {}
    for k, c in C.load_cams().items():
        out[k] = C.to_blender(c, "refcam_" + k)
    return out


def render(cam_name, path, w=2000, h=1125, engine="BLENDER_WORKBENCH", samples=16):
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
