"""Check swept clearances on the saved Roadster in a background Blender session.

Run from the Roadster folder with
blender --factory-startup -b roadster.blend --python-exit-code 1 --python scripts/check_motion.py
"""
import math
import sys
from pathlib import Path

import bpy
from mathutils import Matrix
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(bpy.data.filepath).parent / "scripts"))
import rd_tools

objects = bpy.data.objects


def surface(name):
    obj = objects[name]
    mat = obj.matrix_world
    return BVHTree.FromPolygons([mat @ v.co for v in obj.data.vertices],
                                [p.vertices[:] for p in obj.data.polygons])


def check(pose, moving, fixed):
    for name in moving:
        mesh = surface(name)
        for other, obstacle in fixed.items():
            if mesh.overlap(obstacle):
                raise AssertionError(f"{pose}  {name} intersects {other}")


def obstacles(names):
    return {n: surface(n) for n in names}


def main():
    rd_tools.pose()
    # Test independent assemblies only. Panel lips overlap their seals.
    tail = obstacles(["wing_well", "light_tail", "body_rear", "bumper_rear", "body"])
    arms = ["wing_slat"] + [
        f"wing_{part}_{side}"
        for side in ("l", "r")
        for part in ("arm_front", "arm_rear", "knuckle", "mount")
    ]
    recess = {n: tail[n] for n in ("wing_well", "light_tail")}
    lamps = obstacles(["light_head", "headlight_bucket", "light_bar_front"])
    fenders = obstacles(["body_marker", "wheel_fl", "wheel_fr", "body"])
    duct = obstacles(["body_front_duct", "glass", "dash"])
    fans = obstacles(["body_rear", "body_under_duct", "drive_unit"])
    rotors = {n: objects[n].matrix_world.copy() for n in ("fan_1", "fan_2", "fan_3", "fan_4")}
    wing = obstacles(["wing_main", "wing_slat"])
    wheels = obstacles(["wheel_fl", "wheel_fr", "wheel_rl", "wheel_rr"])
    roof = obstacles(["glass", "copv_cabin", "copv_trunk"])
    try:
        for step in range(21):
            t = step / 20
            for mode in ("open", "low_drag", "air_brake"):
                rd_tools.pose(wing=t, wing_state=mode)
                check((mode, t), arms, tail)
                check((mode, t), ["wing_main"], recess)
            rd_tools.pose(headlight=t, bargeboard=t, flap_front=t)
            check(t, ["headlight_cover_l", "headlight_cover_r"], lamps)
            check(t, ["bargeboard_l", "bargeboard_r"], fenders)
            check(t, ["flap_front"], duct)
            rd_tools.pose(door=t, trunk=t, skirt=t)
            check(t, ["door_l", "door_r", "skirt_front", "skirt_rear", "skirt_side_l", "skirt_side_r"], wheels)
            check(t, ["trunk"], roof)
            check(t, ["trunk", "glass_trunk"], wing)
            # The swept blades repeat every 1/11 revolution.
            for name, rest in rotors.items():
                objects[name].matrix_world = rest @ Matrix.Rotation(math.tau * t / 11, 4, "Y")
            bpy.context.view_layer.update()
            check(t, rotors, fans)
    finally:
        for name, rest in rotors.items():
            objects[name].matrix_world = rest
        rd_tools.pose()
    print("Roadster swept clearances passed")


if __name__ == "__main__":
    main()
