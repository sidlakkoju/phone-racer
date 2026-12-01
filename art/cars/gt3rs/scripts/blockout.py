import bpy, bmesh, math
from mathutils import Matrix
import common
from common import *

WHEELS = {"fl": (-0.815, 1.2285, 0.350, 0.275), "fr": (0.815, 1.2285, 0.350, 0.275),
          "rl": (-0.791, -1.2285, 0.367, 0.335), "rr": (0.791, -1.2285, 0.367, 0.335)}


def wheels():
    for k, (x, y, r, w) in WHEELS.items():
        bm = bmesh.new()
        bmesh.ops.create_cone(bm, cap_ends=True, segments=32, radius1=r, radius2=r, depth=w,
                              matrix=Matrix.Rotation(math.pi / 2, 4, "Y"))
        ob = object_from_bmesh("wheel_" + k, bm)
        bm.free()
        ob.location = (x, y, r)
        set_mat(ob, "rubber")


def box(name, lo, hi, material):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co.x = lo[0] + (v.co.x + 0.5) * (hi[0] - lo[0])
        v.co.y = lo[1] + (v.co.y + 0.5) * (hi[1] - lo[1])
        v.co.z = lo[2] + (v.co.z + 0.5) * (hi[2] - lo[2])
    ob = object_from_bmesh(name, bm)
    bm.free()
    set_mat(ob, material)
    return ob


def wing():
    box("wing_main", (-0.90, -2.22, 1.285), (0.90, -1.93, 1.31), "carbon")
    box("wing_flap", (-0.90, -2.30, 1.295), (0.90, -2.22, 1.322), "carbon")
    box("wing_up_l", (-0.38, -2.10, 0.95), (-0.35, -1.98, 1.30), "carbon")
    box("wing_up_r", (0.35, -2.10, 0.95), (0.38, -1.98, 1.30), "carbon")
