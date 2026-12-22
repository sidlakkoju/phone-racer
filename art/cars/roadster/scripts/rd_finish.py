"""Roadster close-range finishes and short-range contact shading, baked at export."""
import math
from pathlib import Path

import bpy
from mathutils.bvhtree import BVHTree

TEXTURES = Path(__file__).resolve().parents[1] / "textures"
# Albedo multipliers in linear colour, nap pitch in metres, roughness.
FABRIC = {
    "cabin_suede": ((0.022, 0.024, 0.029), 0.215, 0.91),
    "pillar_suede": ((0.029, 0.031, 0.037), 0.22, 0.93),
    "headliner": ((0.031, 0.033, 0.041), 0.22, 0.94),
    "seat_grey": ((0.28, 0.285, 0.30), 0.16, 0.84),
    "yoke_suede": ((0.88, 0.86, 0.82), 0.102, 0.79),
    "seat_white": ((0.95, 0.945, 0.91), 0.072, 0.65),
    "yoke_hide": ((0.012, 0.014, 0.020), 0.086, 0.46),
}


def image(name):
    path = TEXTURES / (name + ".png")
    im = bpy.data.images.get(path.name) or bpy.data.images.load(str(path))
    im.filepath = "//textures/" + path.name
    return im


def finishes():
    # A saved .blend can still point at the checkout it was built in.
    for im in bpy.data.images:
        if (TEXTURES / im.name).is_file():
            im.filepath = "//textures/" + im.name
            im.reload()
    for name in (*FABRIC, "copv_plate", "seat_script", "tyre_wall", "carbon"):
        m = bpy.data.materials[name]
        nt = m.node_tree
        bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
        for node in list(nt.nodes):
            if node.type not in ("OUTPUT_MATERIAL", "BSDF_PRINCIPLED"):
                nt.nodes.remove(node)

        def texture(key, y=0):
            node = nt.nodes.new("ShaderNodeTexImage")
            node.image = image(key)
            node.location = (-850, y)
            return node.outputs["Color"]

        def bump(key, strength):
            n = nt.nodes.new("ShaderNodeNormalMap")
            n.location = (-480, -380)
            n.inputs["Strength"].default_value = strength
            img = texture(key + "_n", -380)
            img.node.image.colorspace_settings.name = "Non-Color"
            nt.links.new(img, n.inputs["Color"])
            nt.links.new(n.outputs["Normal"], bsdf.inputs["Normal"])

        if name == "yoke_hide":
            # The leather hub has a fine grain but no mottled suede pile.
            color, _, rough = FABRIC[name]
            bsdf.inputs["Base Color"].default_value = (*color, 1)
            bsdf.inputs["Roughness"].default_value = rough
            bump("microsuede", .12)
        elif name in FABRIC:
            key = "nappa" if name == "seat_white" else "microsuede"
            color, _, rough = FABRIC[name]
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.location = (-480, 30)
            mix.inputs[0].default_value = 1.0
            mix.inputs[7].default_value = (*color, 1)
            nt.links.new(texture(key), mix.inputs[6])
            nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
            bsdf.inputs["Roughness"].default_value = rough
            bump(key, {"seat_white": 0.78, "seat_grey": 0.48}.get(name, 0.23))
        elif name == "carbon":
            nt.links.new(texture("carbon_weave"), bsdf.inputs["Base Color"])
            bump("carbon_weave", .36)
        elif name == "tyre_wall":
            nt.links.new(texture("tyre_sidewall"), bsdf.inputs["Base Color"])
            bump("tyre_sidewall", 0.85)
        else:
            tex = texture("insignia")
            nt.links.new(tex, bsdf.inputs["Base Color"])
            if name == "seat_script":
                nt.links.new(tex, bsdf.inputs["Emission Color"])
                bsdf.inputs["Emission Strength"].default_value = 1.8


def upholstery_uv(obj):
    me = obj.data
    uv = (me.uv_layers.active or me.uv_layers.new()).data
    for p in me.polygons:
        name = me.materials[p.material_index].name
        if name in FABRIC:
            pitch = FABRIC[name][1]
            ax = max(range(3), key=lambda i: abs(p.normal[i]))
            a, b = [(1, 2), (0, 2), (0, 1)][ax]
            for l in p.loop_indices:
                q = me.vertices[me.loops[l].vertex_index].co
                uv[l].uv = (q[a]/pitch, q[b]/pitch)
        elif name == "seat_script":
            # The badge stands off the upholstery, on the inclined backrest.
            for l in p.loop_indices:
                q = me.vertices[me.loops[l].vertex_index].co
                u = float(q.x < p.center.x)
                v = float(q.z > p.center.z)
                uv[l].uv = (u, (3 + 142*v)/512)


def contacts():
    """Bake soft creases with a cosine-weighted hemisphere. No fixed sun direction.

    The yoke, doors and interchangeable passenger parts only occlude themselves.
    Keeping these separate avoids ghosts when the doors move or the trim changes.
    """
    from rd_cabin import CABIN
    dirs = []
    for i in range(32):
        a = 2.39996323 * i
        r = math.sqrt((i+0.5)/32)
        dirs.append((r*math.cos(a), r*math.sin(a), math.sqrt(1-r*r)))
    # Bake the shadow inside each spoke pocket in wheel space so that
    # it follows the spokes as they rotate past the stationary caliper.
    wheels = ["wheel_" + key for key in ("fl", "fr", "rl", "rr")]
    # Do not bake an arm or a seal into the part that slides past it.
    exterior = ["body_front", "body_front_duct", "body_rear", "body_blade",
                "wing_well", "wing_main", "headlight_bucket", "body_marker"]
    exterior += ["fan_%d" % i for i in range(1, 5)]
    for name in CABIN + ["copv_cabin", "copv_trunk"] + wheels + exterior:
        obj = bpy.data.objects[name]
        me = obj.data
        if name in CABIN or name.startswith("copv_"):
            upholstery_uv(obj)
        if name == "screen":
            continue
        verts = [v.co.copy() for v in me.vertices]
        tree = BVHTree.FromPolygons(verts, [p.vertices[:] for p in me.polygons])
        layer = me.color_attributes.new(name="Contact", type="BYTE_COLOR", domain="POINT")
        for v in me.vertices:
            n = v.normal
            tangent = n.orthogonal().normalized()
            bitangent = n.cross(tangent)
            origin = v.co + n * 0.0012
            occ = 0.0
            for x, y, z in dirs:
                dist = tree.ray_cast(origin, tangent*x + bitangent*y + n*z, 0.19)[3]
                if dist is not None:
                    occ += (1.0 - dist/0.19)**2
            shade = max(0.14, 1.0 - 1.15 * occ/len(dirs))
            if name == "body_rear":
                # The plenum behind each opening sees very little of the sky.
                shade *= 1.0 - .78 * min(1, max(0, (v.co.y + 2.255)/.175))
            elif name.startswith("fan_"):
                shade *= .36
            if name in ("dash", "interior", "door_card_l", "door_card_r"):
                shade *= 0.31 + 0.69 * min(1, max(0, (v.co.z - 0.29)/0.46))
            layer.data[v.index].color = (shade, shade, shade, 1)
