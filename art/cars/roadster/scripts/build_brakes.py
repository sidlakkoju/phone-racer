"""Bake the shared Roadster rotor and the front and rear calipers.

blender --background --factory-startup --python art/cars/roadster/scripts/build_brakes.py

Dimensions in mm, X outboard, Y up and Z towards the rear in the game.
Keep the two origins used by rd_wheels.py. The caliper origin is 14.6 mm
further inboard than the rotor origin on the scaled car.
"""
from math import cos, sin, tau
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector

OUT = Path(__file__).resolve().parents[4] / "game/cars/roadster"
bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name, rgb, metallic, roughness):
    mat = bpy.data.materials.new(name)
    if not mat.node_tree:
        mat.use_nodes = True
    inputs = mat.node_tree.nodes["Principled BSDF"].inputs
    inputs["Base Color"].default_value = (*rgb, 1)
    inputs["Metallic"].default_value = metallic
    inputs["Roughness"].default_value = roughness
    return mat


def ceramic():
    # A polar tile covers 30 degrees of swept surface. Bake the aggregate,
    # burnishing and countersunk drill pattern together so they mip together.
    n = 256
    v, u = (np.indices((n, n)) + 0.5) / n
    rng = np.random.default_rng(312)
    r = 126 + 88 * v
    value = 0.36 + rng.normal(0, 0.053, u.shape) + rng.normal(0, 0.035, (n, 1))
    for size in (2, 4, 8, 16):
        grains = rng.normal(0, 0.031, (n // size, n // size))
        value += grains.repeat(size, axis=0).repeat(size, axis=1)
    value += 0.017 * np.sin(0.68 * r) + 0.011 * np.sin(3.83 * r)
    value *= np.clip((r - 126) / 6, 0.42, 1) * np.clip((214 - r) / 3, 0.52, 1)
    for start, rows in [(0.09, (140, 160, 181, 202)), (0.63, (150, 171, 192))]:
        for i, radius in enumerate(rows):
            d = np.hypot((u - start - 0.062 * i) * r * tau / 12, r - radius)
            value[d < 4.2] *= 0.62
            value[d < 3.6] = 0.67
            value[d < 3.05] = 0.009
    pixels = np.ones((n, n, 4), np.float32)
    pixels[:, :, :3] = value.clip(0, 1)[:, :, None] * (1, 0.979, 0.945)
    img = bpy.data.images.new("ceramic", width=n, height=n, alpha=False)
    img.pixels.foreach_set(pixels.ravel() ** (1 / 2.2))
    img.pack()
    mat = material("ceramic_track", (1, 1, 1), 0.37, 0.43)
    nodes = mat.node_tree.nodes
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = img
    mat.node_tree.links.new(tex.outputs["Color"], nodes["Principled BSDF"].inputs["Base Color"])
    return mat


track = ceramic()
bell = material("brake_bell", (0.045, 0.049, 0.058), 0.68, 0.34)
steel = material("brake_hardware", (0.56, 0.53, 0.48), 0.82, 0.27)
pad = material("brake_pad", (0.01, 0.011, 0.014), 0.29, 0.53)
coat = material("caliper_enamel", (0.89, 0.013, 0.008), 0.19, 0.23)
ink = material("caliper_ink", (0.96, 0.95, 0.93), 0.08, 0.35)


def point(x, y, z):
    return Vector((x, -z, y)) * 0.001


def part(verts, faces, mat, bevel=0):
    mesh = bpy.data.meshes.new(mat.name)
    mesh.from_pydata(verts, [], faces)
    mesh.materials.append(mat)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    # The wordmark is an open sheet. Keep its outward winding on every stroke.
    if mat != ink:
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    if not bevel:
        for edge in bm.edges:
            edge.smooth = edge.calc_face_angle(0) < 0.4
    else:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel * 0.001, segments=3, profile=0.5)
    for face in bm.faces:
        face.smooth = True
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(mat.name, mesh)
    bpy.context.collection.objects.link(obj)
    if bevel:
        obj.modifiers.new("Cast highlights", "WEIGHTED_NORMAL")
    obj.select_set(True)
    return mesh


def turn(profile, mat, count=96, at=(0, 0)):
    # Closed section about the axle. Wind the face UVs continuously past
    # the seam so the drill rows keep their spacing through 360 degrees.
    verts, faces = [], []
    m = len(profile)
    for i in range(count):
        a = tau * i / count
        verts.extend(point(x, at[0] + r * cos(a), at[1] + r * sin(a)) for x, r in profile)
        for j in range(m):
            k = (j + 1) % m
            h, t = i * m, (i + 1) % count * m
            faces.append((h + j, h + k, t + k, t + j))
    mesh = part(verts, faces, mat)
    if mat == track:
        uv = mesh.uv_layers.new().data
        for face in mesh.polygons:
            for loop in face.loop_indices:
                i, j = divmod(mesh.loops[loop].vertex_index, m)
                if not i and face.index // m == count - 1:
                    i = count
                uv[loop].uv = (12 * i / count, (profile[j][1] - 126) / 88)


def casting(outline, back, front, mat=coat, bevel=3):
    # Extrude an outline across the axle. Outlines follow the disc at
    # constant radius, including the cut-ins around the bridge and pads.
    n = len(outline)
    verts = [point(x, r * sin(s / 195), r * cos(s / 195)) for x in (back, front) for s, r in outline]
    faces = [list(range(n)), list(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, j, j + n, i + n))
    part(verts, faces, mat, bevel)


def join(name):
    bpy.context.view_layer.objects.active = bpy.context.selected_objects[0]
    bpy.ops.object.convert(target="MESH")
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = obj.data.name = name
    obj.select_set(False)


# Two friction rings and a recessed, ventilated edge with individual vanes.
for x in (22, 48):
    turn([(x, 126), (x, 212), (x + 2, 214), (x + 10, 214), (x + 12, 212), (x + 12, 126)], track, 120)
turn([(33, 125), (33, 196), (49, 196), (49, 125)], pad)
for i in range(56):
    s = tau * 195 * i / 56
    casting([(s, 195), (s + 5, 195), (s + 9, 211), (s + 4, 211)], 34, 48, bell, 0)

# Floating disc, black anodised hat, stepped mounting face and steel bobbins.
turn([(22, 34), (22, 127), (60, 127), (62, 124), (62, 108), (67, 101),
      (90, 98), (95, 93), (95, 34)], bell)
turn([(62, 123), (62, 126), (63, 125), (63, 123)], steel)
turn([(94, 84), (94, 91), (97, 90), (97, 84)], pad)
turn([(90, 1), (90, 35), (98, 35), (102, 31), (102, 1)], pad, 48)
turn([(98, 18), (98, 29), (104, 29), (105, 27), (105, 18)], steel, 48)
turn([(102, 9), (102, 21), (114, 21), (116, 18), (116, 9)], bell, 12)
turn([(99, 0.1), (99, 12), (117, 12), (119, 10), (119, 0.1)], steel, 24)
for i in range(12):
    a = tau * i / 12
    at = (114 * cos(a), 114 * sin(a))
    turn([(61, 0.1), (61, 11), (64, 11), (64, 0.1)], pad, 14, at)
    turn([(63, 3), (63, 10), (65, 10), (66, 8), (66, 3)], steel, 14, at)
    turn([(65, 3), (65, 6), (69, 6), (70, 5), (70, 3)], steel, 6, at)
for i in range(5):
    a = tau * i / 5
    at = (44 * cos(a), 44 * sin(a))
    turn([(94, 1), (94, 9), (97, 9), (97, 1)], pad, 16, at)
    turn([(95, 0.1), (95, 6), (125, 6), (127, 4), (127, 0.1)], steel, 16, at)
join("Rotor")


def tesla_wordmark(sweep):
    # Flat ink on the raised spine. Each glyph is tangent to its own point
    # on the arc, with the split bars of the E and A kept as separate faces.
    def bar(y):
        return [(-10, y), (-9, y - 1.8), (-7.5, y - 2.5), (7.5, y - 2.5), (9, y - 1.8), (10, y)]

    letters = [
        [bar(7), [(-2.5, 4.5), (-1.5, 3.5), (-1.5, -7), (1.5, -7), (1.5, 3.5), (2.5, 4.5)]],
        [bar(7), bar(1.25), bar(-4.5)],
        [[(-9, 7), (-9, -1.25), (6, -1.25), (6, -4.5), (-9, -4.5), (-8, -6.3),
          (-6.5, -7), (9, -7), (9, 1.25), (-6, 1.25), (-6, 4.5), (9, 4.5),
          (8, 6.3), (6.5, 7)]],
        [[(-8, 7), (-8, -7), (7, -7), (9, -4.5), (-5, -4.5), (-5, 5)]],
        [bar(7), [(-9, 1.25), (-9, -7), (-6, -7), (-6, -1.25),
                  (6, -1.25), (6, -7), (9, -7), (9, 1.25)]],
    ]
    verts, faces = [], []
    for i, glyph in enumerate(letters):
        a = (i - 2) * 0.13 * sweep
        for outline in glyph:
            faces.append(list(range(len(verts), len(verts) + len(outline))))
            for u, v in outline:
                u, v = u * 0.82, v * 0.88
                verts.append(point(126.35, (201 + v) * sin(a) + u * cos(a),
                                   (201 + v) * cos(a) - u * sin(a)))
    part(verts, faces, ink)


def caliper(name, sweep, bleeder):
    # Extend the casting around the rotor without expanding its radius or depth.
    # The rear keeps the same pad clearance, bridge depth and round hardware as the front.
    def cast(outline, back, front, mat=coat, bevel=3):
        casting([(s * sweep, r) for s, r in outline], back, front, mat, bevel)

    # Pad backing plates and two halves of the fixed caliper. The bridges
    # clear the swept edge, leaving open cooling windows between them.
    body = [(-136, 203), (-130, 177), (-115, 169), (-88, 166), (-72, 155),
            (-37, 151), (0, 153), (37, 151), (72, 155), (88, 166), (115, 169),
            (130, 177), (136, 203), (124, 222), (76, 233), (32, 234),
            (16, 230), (-16, 230), (-32, 234), (-76, 233), (-124, 222)]
    for x in (25, 75):
        cast([(-103, 199), (-88, 146), (-32, 142), (32, 142), (88, 146),
              (103, 199), (60, 210), (-60, 210)], x, x + 10, pad, 1.5)
    cast(body, 0, 26, bevel=5)
    cast(body, 84, 110, bevel=6)
    for s in (-105, -39, 39, 105):
        cast([(s - 14, 218), (s + 14, 218), (s + 9, 235), (s - 9, 235)], 6, 106, bevel=5)

    # Piston housings, machined end caps, retaining pins and bleed nipples.
    for sign in (-1, 1):
        shoulder = [(54, 204), (76, 167), (108, 166), (130, 184),
                    (124, 212), (100, 223), (78, 217)]
        cast([(sign * s, r) for s, r in shoulder], 94, 119, bevel=5)
        for s, r, x in [(99, 194, 119), (48, 168, 110)]:
            a = s * sweep / 195
            at = (sign * r * sin(a), r * cos(a))
            turn([(x - 2, 0.1), (x - 2, 9), (x + 2, 9), (x + 2, 0.1)], pad, 16, at)
            turn([(x + 1, 3), (x + 1, 7), (x + 4, 7), (x + 5, 6), (x + 5, 3)], steel, 6, at)
        at = (sign * bleeder[0], bleeder[1])
        turn([(82, 0.1), (82, 11), (99, 11), (103, 9), (103, 0.1)], coat, 16, at)
        turn([(102, 1), (102, 6), (108, 6), (108, 1)], steel, 6, at)
        turn([(107, 0.1), (107, 5), (115, 5), (116, 4), (116, 0.1)], pad, 12, at)

    # Broad raised spine for the enamel wordmark, flanked by relief channels.
    cast([(-88, 208), (-70, 187), (-30, 182), (30, 182), (70, 187),
          (88, 208), (58, 220), (0, 222), (-58, 220)], 101, 126, bevel=5)
    tesla_wordmark(sweep)
    join(name)


# Bleed fittings follow the shoulders around the barrel, with the same axial clearance.
caliper("FrontCaliper", 1.16, (151, 147))
caliper("RearCaliper", 1.08, (143, 155))

bpy.ops.export_scene.gltf(filepath=str(OUT / "brakes.glb"), export_format="GLB",
                          export_animations=False, export_extras=False)
