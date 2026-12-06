import bpy
from mathutils import Matrix

# The build scripts work in design units that came out 2.6 % larger than the real car
# (wheelbase 2.8986 against the real 2.825 m). This last build step brings every part
# to real size about the ground origin, so the wheels stay on the ground.
REAL = 2.825 / 2.8986
LENGTHS = ("raise_m", "deploy_m", "arm_length_m", "travel_m")


def apply(s=REAL):
    objs = list(bpy.data.collections["car"].objects)
    done = set()
    for o in objs:
        if o.data is not None and hasattr(o.data, "transform") and o.data.name not in done:
            o.data.transform(Matrix.Scale(s, 4))
            done.add(o.data.name)
        o.location = o.location * s
        m = o.matrix_parent_inverse.copy()
        m.translation = m.translation * s
        o.matrix_parent_inverse = m
        for k in LENGTHS:
            if k in o:
                o[k] = o[k] * s
    bpy.context.view_layer.update()
    bpy.data.collections["car"]["real_scale"] = s
    return s


def numbers():
    from mathutils import Vector
    ob = bpy.data.objects
    car = [o for o in bpy.data.collections["car"].objects if o.type == "MESH"]
    w = {n: ob["wheel_" + n].matrix_world.translation for n in ("fl", "fr", "rl", "rr")}
    out = {
        "wheelbase": w["fl"].y - w["rl"].y,
        "track_front": w["fr"].x - w["fl"].x,
        "track_rear": w["rr"].x - w["rl"].x,
        "axle_mid_y": (w["fl"].y + w["rl"].y) / 2,
    }
    for n, key in (("fl", "front"), ("rl", "rear")):
        o = ob["wheel_" + n]
        bb = [o.matrix_world @ Vector(c) for c in o.bound_box]
        out["radius_" + key] = (max(b.z for b in bb) - min(b.z for b in bb)) / 2
        out["width_" + key] = max(b.x for b in bb) - min(b.x for b in bb)
    skip = ("wing_arm", "wing_strut", "wing_rod", "skirt", "thruster_down")
    lo, hi = Vector((9, 9, 9)), Vector((-9, -9, -9))
    for o in car:
        if o.name.startswith(skip):
            continue
        for c in o.bound_box:
            p = o.matrix_world @ Vector(c)
            lo = Vector((min(lo.x, p.x), min(lo.y, p.y), min(lo.z, p.z)))
            hi = Vector((max(hi.x, p.x), max(hi.y, p.y), max(hi.z, p.z)))
    out["length"], out["width"], out["height"] = hi.y - lo.y, hi.x - lo.x, hi.z
    return {k: round(v, 4) for k, v in out.items()}
