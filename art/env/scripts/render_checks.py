import os
import sys
import math
import random
import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import envlib
from envlib import OUT, setup_stage, look_at, render, collection

LIB = {}
PLACED = []


def load(name):
    if name in LIB:
        return LIB[name]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, name + ".glb"))
    objs = {}
    for o in set(bpy.data.objects) - before:
        if o.type == "MESH":
            objs[o.name.split(".")[0]] = o
            o.hide_render = True
            o.hide_viewport = True
        o.parent = None
    LIB[name] = objs
    return objs


def place(name, loc, rot=0.0, lod=0, extras=True, only=None):
    objs = load(name)
    out = []
    for k, o in objs.items():
        if only:
            if k != only:
                continue
        elif k.endswith("_col") or (("_lod" in k) and not k.endswith("_lod%d" % lod)):
            continue
        d = o.copy()
        d.hide_render = False
        d.hide_viewport = False
        d.matrix_world = envlib.trans(*loc) @ envlib.rot_z(rot) @ o.matrix_world
        bpy.context.scene.collection.objects.link(d)
        out.append(d)
        PLACED.append(d)
    return out


def lineup():
    rng = random.Random(4)
    var = ["", "_b", "_c"]
    place("armco_start", (-3, 2, 0))
    for k in range(15):
        place("armco" + rng.choice(var), (4 * k, 2, 0))
    place("armco_end", (60, 2, 0))
    for k in range(6):
        place("sponsor_board_%d" % (k + 1), (8 + 6 * k, 4.2, 0))
    for k in range(6):
        place(("tyre_wall_painted" + rng.choice(["", "_b"])) if k in (2, 3) else ("tyre_wall" + rng.choice(var)), (64 + 4 * k, 2, 0))
    for k in range(16):
        place("concrete_fence" + rng.choice(var), (88 + 4 * k, 2, 0))
    for k in range(10):
        place("concrete_barrier" + rng.choice(var), (64 + 4 * k, -12, 0), math.pi)
    for n, x in ((300, 20), (200, 120), (100, 220)):
        place("braking_board_%d" % n, (x * 0.2 + 16, 0.9, 0))
    place("corner_board_03", (62, 0.9, 0))
    place("marshal_post", (56, 5.0, 0))
    place("floodlight", (30, 9, 0))
    place("grandstand", (90, 8, 0))
    place("flag_pole", (84, 6, 0))
    place("start_gantry", (150, -5, 0))


def main():
    envlib.reset_scene()
    car, cam = setup_stage(1200.0)
    verge = bpy.data.objects["stage_verge"]
    verge.location = (0, 0.6, 0.004)
    v2 = verge.copy()
    v2.rotation_euler = (0, 0, math.pi)
    v2.location = (0, -10.6, 0.004)
    bpy.data.collections["stage"].objects.link(v2)
    car.hide_render = True
    lineup()
    cam.data.sensor_width = 36
    for dist in (40, 150):
        look_at(cam, (64 - dist, -1.5, 1.1), (90, 1.5, 1.3), 35.0)
        render("lineup_%dm.jpg" % dist)
    look_at(cam, (52, -6.0, 1.1), (100, 2.5, 1.6), 25.7)
    render("lineup_tyres_fence.jpg")
    look_at(cam, (-12, -1.5, 1.1), (30, 2.2, 0.9), 25.7)
    render("lineup_armco_near.jpg")
    for o in PLACED:
        bpy.data.objects.remove(o)
    PLACED.clear()
    cm = bpy.data.materials.new("col_view")
    cm.use_nodes = True
    b = next(n for n in cm.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (1.0, 0.35, 0.0, 1)
    b.inputs["Alpha"].default_value = 0.45
    try:
        cm.surface_render_method = "BLENDED"
    except Exception:
        pass
    sets = {"lod_check_barriers": [("armco", 6), ("tyre_wall", 6), ("concrete_fence", 6), ("sponsor_board_1", 8)],
            "lod_check_buildings": [("marshal_post", 6), ("start_gantry", 4), ("floodlight", 8)]}
    for fn, items in sets.items():
        made = []
        y = 0.0
        for name, step in items:
            rz = math.pi / 2 if name == "start_gantry" else 0.0
            for lod in range(3):
                made += place(name, (lod * step, y, 0), rz, lod)
            made += place(name, (3 * step, y, 0), rz, 0)
            for c in place(name, (3 * step, y, 0), rz, only=name + "_col"):
                c.data = c.data.copy()
                c.data.materials.clear()
                c.data.materials.append(cm)
                made.append(c)
            y += 7.0 if fn.endswith("barriers") else 20.0
        if fn.endswith("barriers"):
            look_at(cam, (13, -19, 9), (13, 9, 0.5), 30)
        else:
            look_at(cam, (14, -42, 14), (14, 22, 6), 30)
        verge.hide_render = True
        v2.hide_render = True
        render(fn + ".jpg")
        for o in made:
            bpy.data.objects.remove(o)


if __name__ == "__main__":
    main()
