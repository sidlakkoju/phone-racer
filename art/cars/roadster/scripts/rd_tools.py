import bpy
import builtins
import importlib
import io
import contextlib
import json
import os
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WIP = ROOT + "/renders/wip"
GLB = os.path.normpath(ROOT + "/../../../game/cars/roadster/roadster.glb")
STRAY = ("body_seams_rear", "body_slot_front", "body_blade_back")
VIEWS = json.load(open(ROOT + "/scripts/views.json"))
_RAKE = {}
_REST = {}


def rebuild():
    import rd_common, rd_lines, rd_details, run_all, rd_preview, rd_mats
    if bpy.context.window:
        bpy.context.window.scene = bpy.data.scenes["Scene"]
    for m in (rd_common, rd_lines, rd_details):
        importlib.reload(m)
    run_all.reload_all()
    rd_lines._FIT.clear()
    run_all.build()
    _REST.clear()
    for n in STRAY:
        ob = bpy.data.objects.get(n)
        if ob:
            bpy.data.objects.remove(ob, do_unlink=True)
    importlib.reload(rd_mats)
    rd_mats.apply()
    import rd_finish
    importlib.reload(rd_finish)
    rd_finish.finishes()
    rd_finish.contacts()
    trim()
    rd_preview.studio(True)
    look()


def look():
    sc = bpy.context.scene
    try:
        sc.view_settings.view_transform = "AgX"
        sc.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass
    sc.view_settings.exposure = -0.1
    bg = [n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND"]
    if bg:
        bg[0].inputs[1].default_value = 0.32
    for n, e in (("st_key", 1.0), ("st_fill", 0.55), ("st_rim", 1.3)):
        o = bpy.data.objects.get(n)
        if o and "e0" not in o:
            o["e0"] = o.data.energy
        if o:
            o.data.energy = o["e0"] * e


def trim(rocket=True):
    for n, tr in (("seat_r", "thrust"), ("copv_cabin", "rocket")):
        o = bpy.data.objects.get(n)
        if o:
            o["trim"] = tr
            hide = (tr == "thrust") == rocket
            o.hide_render = hide
            o.hide_viewport = hide


def shots(names, tag="wip"):
    import rd_preview
    rd_preview.MATCH.update(VIEWS)
    rd_preview.match(list(names), WIP, tag=tag)


def wb(names, tag="wb"):
    sc = bpy.context.scene
    eng = sc.render.engine
    sc.render.engine = "BLENDER_WORKBENCH"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    sh.show_shadows = False
    try:
        shots(names, tag=tag)
    finally:
        sc.render.engine = eng


def rake(on, at=(-6.0, -4.0, 3.0), tgt=(0.0, -1.6, 0.9)):
    sc = bpy.context.scene
    bg = [n for n in sc.world.node_tree.nodes if n.type == "BACKGROUND"][0]
    key, fill, rim = (bpy.data.objects[n] for n in ("st_key", "st_fill", "st_rim"))
    if on:
        _RAKE["s"] = (bg.inputs[1].default_value, key.location.copy(), key.rotation_euler.copy(), key.data.energy, fill.data.energy, rim.data.energy)
        bg.inputs[1].default_value = _RAKE["s"][0] * 0.12
        key.location = at
        key.rotation_euler = (key.location - Vector(tgt)).to_track_quat("Z", "Y").to_euler()
        key.data.energy = _RAKE["s"][3] * 1.3
        fill.data.energy = 0.0
        rim.data.energy = 0.0
    elif "s" in _RAKE:
        s = _RAKE.pop("s")
        bg.inputs[1].default_value = s[0]
        key.location, key.rotation_euler, key.data.energy = s[1], s[2], s[3]
        fill.data.energy, rim.data.energy = s[4], s[5]


def export(save=True):
    hidden = [o for o in bpy.data.collections["car"].objects if o.hide_viewport]
    for o in hidden:
        o.hide_viewport = False
    bpy.context.view_layer.update()
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in bpy.data.collections["car"].objects:
        o.select_set(True)
    with contextlib.redirect_stdout(io.StringIO()):
        bpy.ops.export_scene.gltf(filepath=GLB, export_format="GLB", export_vertex_color="ACTIVE", use_selection=True, export_apply=True, export_yup=True, export_extras=True, export_cameras=False, export_lights=False)
        for o in hidden:
            o.hide_viewport = True
        if save:
            bpy.ops.wm.save_mainfile()
    return round(os.path.getsize(GLB) / 1e6, 2)


def view(name, loc, tgt, lens=50, res=(1500, 950)):
    VIEWS[name] = {"loc": list(loc), "tgt": list(tgt), "lens": lens, "res": list(res)}
    json.dump(VIEWS, open(ROOT + "/scripts/views.json", "w"), indent=0)


def pose(**amt):
    from mathutils import Quaternion
    import math
    axes = {"X": Vector((1, 0, 0)), "Y": Vector((0, 1, 0)), "Z": Vector((0, 0, 1))}
    for h in bpy.data.objects:
        if h.type != "EMPTY" or "open_axis" not in h:
            continue
        key = "wing" if h.name.startswith("wing_") else h.name.replace("_hinge", "").replace("_pivot", "")
        a = amt.get(key, amt.get(key.rsplit("_", 1)[0]))
        if a is None and "deploys_with" in h:
            a = amt.get(h["deploys_with"].replace("_hinge", "").replace("_pivot", ""))
        if a is None:
            a = amt.get("all", 0.0)
        if h.name not in _REST:
            _REST[h.name] = (h.rotation_euler.to_quaternion(), h.location.copy())
        q0, l0 = _REST[h.name]
        deg = h.get(str(amt.get("wing_state", "open")) + "_deg", h["open_deg"]) if h.name.startswith("wing") else h["open_deg"]
        if "pitch_start" in h:
            a = max(0, (a - h["pitch_start"]) / (1 - h["pitch_start"]))
            a = a * a * (3 - 2 * a)
        h.rotation_euler = (q0 @ Quaternion(axes[h["open_axis"]], math.radians(deg) * a)).to_euler()
        h.location = l0 + Vector((0, 0, h.get("raise_m", 0.0) * a))
    signed = {"X": Vector((1, 0, 0)), "Y": Vector((0, 1, 0)), "Z": Vector((0, 0, 1)), "+X": Vector((1, 0, 0)), "+Y": Vector((0, 1, 0)), "+Z": Vector((0, 0, 1)),
              "-X": Vector((-1, 0, 0)), "-Y": Vector((0, -1, 0)), "-Z": Vector((0, 0, -1))}
    for h in bpy.data.objects:
        if "deploy_m" not in h or "open_axis" in h:
            continue
        key = next((k for k in ("wing", "skirt") if h.name.startswith(k)), None)
        if h.name in ("skirt_front", "skirt_rear") and "skirt_end" in amt:
            key = "skirt_end"
        a = amt.get(key) if key else None
        if a is None:
            a = amt.get("all", 0.0) if key == "wing" else 0.0
        if h.name not in _REST:
            _REST[h.name] = (h.rotation_euler.to_quaternion(), h.location.copy())
        q0, l0 = _REST[h.name]
        h.location = l0 + (q0 @ signed[str(h.get("deploy_axis", h.get("deploy_axis_blender", "-Z")))]) * h["deploy_m"] * a
    bpy.context.view_layer.update()


def install():
    for f in (rebuild, shots, wb, rake, export, view, pose, look):
        setattr(builtins, f.__name__, f)
    builtins.VIEWS = VIEWS
    builtins.fixmats = lambda: None
