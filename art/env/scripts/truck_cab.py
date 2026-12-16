"""Sculpted cab, open window frames and interior for the paddock transporter."""
import math
from mathutils import Vector
from envlib import trans


def rounded_ring(rear, front, width, z, radius, steps):
    pts = []
    for cx, cy, start in ((front - radius, -width + radius, -90),
                          (front - radius, width - radius, 0),
                          (rear + radius, width - radius, 90),
                          (rear + radius, -width + radius, 180)):
        for i in range(steps + 1):
            a = math.radians(start + 90 * i / steps)
            pts.append((cx + radius * math.cos(a), cy + radius * math.sin(a), z))
    return pts


def shell(t, sections, finish, openings=(), caps=(True, True)):
    steps = (6, 3, 1)[t.lod]
    rows = [rounded_ring(*s, steps) for s in sections]
    if caps[0]:
        t.face(rows[0][::-1], finish)
    for a, b in zip(rows, rows[1:]):
        for i in range(len(a)):
            # The straight faces between the four rounded corner strips.
            side = (i + 1) // (steps + 1) - 1 if (i + 1) % (steps + 1) == 0 else -1
            if side in openings:
                continue
            j = (i + 1) % len(a)
            t.face([a[i], a[j], b[j], b[i]], finish)
    if caps[1]:
        t.face(rows[-1], finish)


def frame(t, outer, inner, finish):
    for i in range(len(outer)):
        j = (i + 1) % len(outer)
        t.face([outer[i], outer[j], inner[j], inner[i]], finish)


def text(t, value, origin, size, right, up, finish):
    """Built-in Blender font, triangulated into the same shared surface."""
    if t.lod > 0:
        return
    import bpy
    curve = bpy.data.curves.new("transporter_letters", "FONT")
    curve.body, curve.size, curve.align_x = value, size, "CENTER"
    curve.resolution_u = 2
    obj = bpy.data.objects.new("transporter_letters", curve)
    bpy.context.scene.collection.objects.link(obj)
    mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    o, u, v = Vector(origin), Vector(right), Vector(up)
    for poly in mesh.polygons:
        t.face([tuple(o + u * mesh.vertices[i].co.x + v * mesh.vertices[i].co.y) for i in poly.vertices], finish)
    bpy.data.meshes.remove(mesh)
    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.curves.remove(curve)


def cabin(t):
    # Pressed cab body. Convex surfaces catch a continuous highlight around
    # the corner instead of the wide diagonal face of a chamfered box.
    shell(t, [(13.82, 16.08, 1.20, 1.24, 0.22),
              (13.82, 16.11, 1.22, 1.52, 0.24),
              (13.82, 16.09, 1.22, 1.94, 0.24),
              (13.84, 16.015, 1.21, 2.22, 0.22)], "paint", openings=(0,), caps=(True, False))
    # Front and both side openings are real holes, including at LOD1.
    shell(t, [(13.84, 16.015, 1.21, 2.22, 0.22),
              (13.86, 15.775, 1.17, 3.27, 0.21)], "paint", openings=(0, 1, 3), caps=(False, False))
    # High sleeper roof: upright forehead and a short radiused top edge.
    # The front stays above the screen rather than retreating into a dome.
    shell(t, [(13.86, 15.775, 1.17, 3.27, 0.21),
              (13.86, 15.82, 1.19, 3.43, 0.19),
              (13.87, 15.79, 1.18, 3.64, 0.18),
              (13.90, 15.72, 1.15, 3.79, 0.19),
              (13.95, 15.58, 1.08, 3.87, 0.20)], "paint")

    # Windscreen has a shallow compound bow, black ceramic edge and rubber seal.
    windshield = lambda u, v: (16.015 - 0.24 * v + 0.045 * (1 - u * u),
                               u * (0.99 - 0.03 * v), 2.22 + 1.05 * v)
    outer = [windshield(u, v) for u, v in ((-1, 0), (1, 0), (1, 1), (-1, 1))]
    inner = [windshield(u, v) for u, v in ((-0.956, 0.045), (0.956, 0.045), (0.956, 0.955), (-0.956, 0.955))]
    frame(t, outer, inner, "black")
    nx, nz = (12, 4) if t.lod == 0 else (6, 2)
    for i in range(nx):
        for j in range(nz):
            u0, u1 = -0.956 + 1.912 * i / nx, -0.956 + 1.912 * (i + 1) / nx
            v0, v1 = 0.045 + 0.91 * j / nz, 0.045 + 0.91 * (j + 1) / nz
            t.glass([windshield(u0, v0), windshield(u1, v0), windshield(u1, v1), windshield(u0, v1)])

    for side in (-1, 1):
        sy = lambda x, z: (x, side * (1.21 - (z - 2.22) / 1.05 * 0.04), z)
        # Rounded driver window and a broad solid sleeper pillar behind it.
        outer = [sy(x, z) for x, z in ((14.06, 2.22), (14.95, 2.22),
                 (15.795, 2.22), (15.68, 2.68), (15.565, 3.27),
                 (14.82, 3.27), (14.07, 3.27), (14.065, 2.68))]
        inner = [sy(x, z) for x, z in ((14.60, 2.39), (15.22, 2.34),
                 (15.61, 2.37), (15.58, 2.67), (15.43, 3.165),
                 (14.77, 3.20), (14.60, 3.12), (14.56, 2.73))]
        if side > 0:
            outer.reverse()
            inner.reverse()
        frame(t, outer, inner, "paint")
        center = sum((Vector(p) for p in inner), Vector()) / len(inner)
        glass = [tuple(center + (Vector(p) - center) * 0.965) for p in inner]
        frame(t, inner, glass, "black")
        t.glass(glass)

        # Pressed wheel surround fills the corner above the wheel, with an
        # actual curved opening and black liner behind the painted arch lip.
        n = (20, 10, 6)[t.lod]
        arc = [(15.05 + 0.62 * math.cos(math.pi - math.pi * i / n),
                0.535 + 0.62 * math.sin(math.pi - math.pi * i / n)) for i in range(n + 1)]
        t.side(arc + [(15.79, 1.29), (14.32, 1.29)], side * 1.211, "paint")
        t.arch(15.05, side, 0.575, 0.62, 0.86, 1.235, "rubber")
        t.arch(15.05, side, 0.62, 0.65, 1.21, 1.252, "paint")
        # Continuous cheek between the curved wheel opening and the bumper.
        cheek = [(15.05 + 0.65 * math.cos(math.pi / 2 - math.pi * i / (2 * n)),
                  0.535 + 0.65 * math.sin(math.pi / 2 - math.pi * i / (2 * n))) for i in range(n + 1)]
        cheek += [(15.89, 0.40), (15.90, 0.54), (15.92, 0.99), (15.96, 1.24), (15.05, 1.24)]
        cheek = [(x, side * (1.22 - max(0, z - 0.99) * 0.08), z) for x, z in cheek]
        t.face(cheek if side < 0 else cheek[::-1], "paint")
        ya, yb = sorted((side * 1.15, side * 1.23))
        t.box((13.84, ya, 0.46), (14.41, yb, 1.24), "graphite")
        for z in (0.48, 0.76, 1.04):
            t.box((13.91, ya, z), (14.39, yb + (0.015 if side > 0 else 0), z + 0.035), "alloy")
            if t.lod == 0:
                for k in range(9):
                    x = 13.95 + k * 0.048
                    t.box((x, ya - 0.003, z + 0.036), (x + 0.022, yb + 0.003, z + 0.040), "black")
        # Door seam wraps down to the access step and wheel opening.
        if t.lod < 2:
            p = [(14.48, 3.09), (14.43, 2.08), (14.38, 1.33), (14.36, 1.28), (14.44, 1.18)]
            for a, b in zip(p, p[1:]):
                t.tube((a[0], side * 1.226, a[1]), (b[0], side * 1.226, b[1]), 0.006, "seam", 4)
            t.box((14.49, min(side * 1.225, side * 1.243), 2.015), (14.72, max(side * 1.225, side * 1.243), 2.075), "black")
            t.box((14.53, min(side * 1.245, side * 1.255), 2.035), (14.70, max(side * 1.245, side * 1.255), 2.057), "alloy")
            # Cab rear air deflector, separate from the trailer front wall.
            t.box((13.65, min(side * 1.13, side * 1.19), 1.31), (13.85, max(side * 1.13, side * 1.19), 3.76), "paint")
            for z in (2.31, 2.92):
                t.tube((15.55, side * 1.19, z), (15.72, side * 1.48, z), 0.024, "graphite", 8)
            for za, zb in ((2.26, 2.43), (2.45, 2.97)):
                # Mirror housings use their own local centre for rounded edges.
                t.mb.push(trans(0, side * 1.49, 0))
                shell(t, [(15.66, 15.81, 0.080, za, 0.035),
                          (15.64, 15.83, 0.105, za + 0.04, 0.045),
                          (15.64, 15.83, 0.105, zb - 0.04, 0.045),
                          (15.66, 15.81, 0.080, zb, 0.035)], "graphite")
                t.face([(15.634, -0.075, za + 0.025), (15.634, -0.075, zb - 0.025),
                        (15.634, 0.075, zb - 0.025), (15.634, 0.075, za + 0.025)], "mirror")
                t.mb.pop()
        t.mark((14.80, side * 1.232, 1.74), 0.38, 0.38, (-side, 0, 0), region="team_logo")

    fascia(t)
    if t.lod < 2:
        interior(t)
        # Rubber wiper blades rest across the lower, curved windscreen.
        for y in (-0.55, 0.36):
            t.tube((16.074, y, 2.25), (16.006, y + 0.16, 2.48), 0.009, "black", 6)
            t.tube((16.036, y - 0.16, 2.39), (15.99, y + 0.40, 2.56), 0.012, "rubber", 6)
        for y in (-0.94, 0.94):
            t.box((15.982, y - 0.045, 3.335), (15.993, y + 0.045, 3.367), "lens")
        # Two restrained roof-mounted aerials.
        for y in (-0.88, 0.88):
            t.tube((14.15, y, 3.86), (14.16, y, 3.98), 0.009, "graphite", 6)
    # Deep aerodynamic visor with swept, rounded ends, retained at every LOD.
    shell(t, [(15.65, 15.99, 1.12, 3.235, 0.09),
              (15.65, 15.98, 1.19, 3.365, 0.12),
              (15.68, 15.92, 1.18, 3.415, 0.11)], "graphite")
    t.mark((15.808, 0, 3.535), 1.65, 0.20625, (0, 1, 0), (-0.03 / 0.21, 0, 1))


def fascia(t):
    # The service panel and grille share the cab's bowed front surface.
    levels = [(1.24, 16.08, 0.98), (1.52, 16.11, 0.98),
              (1.94, 16.09, 0.98), (2.22, 16.015, 0.99)]

    def point(y, z, offset=0):
        for (za, xa, wa), (zb, xb, wb) in zip(levels, levels[1:]):
            if z <= zb + 1e-6:
                a = (z - za) / (zb - za)
                x, w = xa + (xb - xa) * a, wa + (wb - wa) * a
                return (x + 0.025 * (1 - (y / w) ** 2) + offset, y, z)

    for za, zb, wa, wb in ((1.24, 1.28, 0.98, 0.98), (2.015, 2.22, 0.983, 0.99)):
        for i in range(12):
            u, v = -1 + i / 6, -1 + (i + 1) / 6
            t.face([point(u * wa, za), point(v * wa, za),
                    point(v * wb, zb), point(u * wb, zb)], "paint")
    for side in (-1, 1):
        for za, zb in ((1.28, 1.52), (1.52, 1.94), (1.94, 2.015)):
            wa, wb = (0.80 + (z - 1.28) * 0.14 / 0.735 for z in (za, zb))
            ea, eb = (0.98 + max(0, z - 1.94) * 0.01 / 0.28 for z in (za, zb))
            pts = [point(side * ea, za), point(side * wa, za),
                   point(side * wb, zb), point(side * eb, zb)]
            t.face(pts if side < 0 else pts[::-1], "paint")
    hole = [point(y, z) for y, z in ((-0.80, 1.28), (0.80, 1.28),
                                    (0.94, 2.015), (-0.94, 2.015))]
    back = [(x - 0.09, y, z) for x, y, z in hole]
    frame(t, hole, back, "graphite")
    t.face(back, "grille")
    # Broad painted wings with a bright leading edge. Each tier dips toward
    # the centre, giving the front its characteristic layered, sculpted shape.
    for z, width in ((1.34, 0.81), (1.55, 0.85), (1.77, 0.89), (1.98, 0.94)):
        count = 12 if t.lod < 2 else 6
        for i in range(count):
            ya, yb = -width + 2 * width * i / count, -width + 2 * width * (i + 1) / count
            za, zb = (z + 0.055 * (abs(y) / width) ** 1.5 for y in (ya, yb))
            # The top tier stays below the service-panel lip at its ends.
            if z > 1.9:
                za, zb = z, z
            t.face([point(ya, za - 0.085, 0.012), point(yb, zb - 0.085, 0.012),
                    point(yb, zb, 0.024), point(ya, za, 0.024)], "paint")
            t.face([point(ya, za, 0.024), point(yb, zb, 0.024),
                    point(yb, zb + 0.018, -0.018), point(ya, za + 0.018, -0.018)], "alloy")
            t.face([point(ya, za - 0.085, -0.035), point(yb, zb - 0.085, -0.035),
                    point(yb, zb - 0.085, 0.012), point(ya, za - 0.085, 0.012)], "graphite")
    # Circular manufacturer-style medallion with an original diamond monogram.
    t.tube((16.111, 0, 1.965), (16.144, 0, 1.965), 0.172, "alloy", 40)
    t.tube((16.145, 0, 1.965), (16.15, 0, 1.965), 0.145, "graphite", 40)
    diamond = [(16.156, 0, 2.08), (16.156, 0.092, 1.965),
               (16.156, 0, 1.85), (16.156, -0.092, 1.965)]
    for a, b in zip(diamond, diamond[1:] + diamond[:1]):
        t.tube(a, b, 0.013, "alloy", 6)

    # White bumper with a recessed central intake, flared outer cheeks and a
    # narrow dark lower lip. The intake is an opening, not a black box overlay.
    shell(t, [(15.74, 16.12, 1.16, 0.36, 0.15),
              (15.72, 16.18, 1.22, 0.54, 0.18),
              (15.72, 16.16, 1.22, 0.99, 0.20),
              (15.74, 16.08, 1.20, 1.24, 0.22)], "paint", openings=(0,))
    bumper_levels = [(0.36, 16.12, 1.01), (0.54, 16.18, 1.04),
                     (0.99, 16.16, 1.02), (1.24, 16.08, 0.98)]

    def bumper(y, z, offset=0):
        for (za, xa, _), (zb, xb, _) in zip(bumper_levels, bumper_levels[1:]):
            if z <= zb + 1e-6:
                return (xa + (xb - xa) * (z - za) / (zb - za) + offset, y, z)

    outer = [(0, 0.36), (1.01, 0.36), (1.04, 0.54), (1.02, 0.99),
             (0.98, 1.24), (0, 1.24), (-0.98, 1.24), (-1.02, 0.99),
             (-1.04, 0.54), (-1.01, 0.36)]
    inner = [(0, 0.42), (0.68, 0.42), (0.70, 0.47), (0.62, 0.78),
             (0.54, 0.84), (0, 0.84), (-0.54, 0.84), (-0.62, 0.78),
             (-0.70, 0.47), (-0.68, 0.42)]
    frame(t, [bumper(y, z) for y, z in outer], [bumper(y, z) for y, z in inner], "paint")
    inset = [bumper(y * 0.96, z, -0.075) for y, z in inner]
    frame(t, [bumper(y, z) for y, z in inner], inset, "graphite")
    t.face(inset, "grille")
    for z in (0.49, 0.60, 0.71):
        w = 0.66 - (z - 0.49) * 0.2
        t.box((16.11, -w, z), (16.125, w, z + 0.018), "graphite")
    t.box((16.15, -0.25, 0.425), (16.167, 0.25, 0.535), "plate")
    text(t, "PR  026", (16.168, 0, 0.442), 0.079, (0, 1, 0), (0, 0, 1), "black")

    for side in (-1, 1):
        # Swept lamp housings follow the outer corner of the bumper. The
        # hooked LED guide surrounds rectangular reflector compartments.
        def lamp(y, z, depth=0):
            sections = [(0.54, 16.18, 1.22, 0.18), (0.99, 16.16, 1.22, 0.20),
                        (1.24, 16.08, 1.20, 0.22), (1.52, 16.11, 1.22, 0.24)]
            for (za, xa, wa, ra), (zb, xb, wb, rb) in zip(sections, sections[1:]):
                if z <= zb:
                    a = (z - za) / (zb - za)
                    x, w, r = xa + (xb - xa) * a, wa + (wb - wa) * a, ra + (rb - ra) * a
                    if y > w - r:
                        x += math.sqrt(max(0, r * r - (y - w + r) ** 2)) - r
                    return (x + depth, side * y, z)
        shape = [(0.70, 0.86), (1.125, 0.88), (1.155, 1.47),
                 (1.045, 1.45), (0.99, 1.12), (0.77, 1.05)]
        # Tessellate the housing over the actual curved bumper surface; a
        # single non-planar polygon would cut through the painted corner.
        from mathutils.geometry import tessellate_polygon
        points = [Vector((y, z, 0)) for y, z in shape]
        triangles = tessellate_polygon([points])
        # Blender 5.3 returns vertex indices; older versions return vectors.
        for triangle in triangles:
            triangle = tuple(points[v] if isinstance(v, int) else v for v in triangle)
            patches = [triangle]
            for _ in range(2 if t.lod < 2 else 1):
                refined = []
                for a, b, c in patches:
                    ab, bc, ca = (a + b) / 2, (b + c) / 2, (c + a) / 2
                    refined.extend(((a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca)))
                patches = refined
            for patch in patches:
                pts = [lamp(v.x, v.y, 0.018) for v in patch]
                t.face(pts if side > 0 else pts[::-1], "graphite")
        # Reflector facets are rectangular, avoiding the earlier round eyes.
        for ya, yb, za, zb in ((0.78, 0.94, 0.92, 1.015), (0.97, 1.09, 0.94, 1.055)):
            pts = [lamp(ya, za, 0.026), lamp(yb, za, 0.026),
                   lamp(yb, zb, 0.026), lamp(ya, zb, 0.026)]
            t.face(pts if side > 0 else pts[::-1], "alloy")
            pts = [lamp(ya + 0.012, za + 0.012, 0.029), lamp(yb - 0.012, za + 0.012, 0.029),
                   lamp(yb - 0.012, zb - 0.012, 0.029), lamp(ya + 0.012, zb - 0.012, 0.029)]
            t.face(pts if side > 0 else pts[::-1], "lens")
        guide = [(0.75, 0.885), (0.93, 0.89), (1.10, 1.07), (1.13, 1.40)]
        for a, b in zip(guide, guide[1:]):
            t.tube(lamp(*a, 0.036), lamp(*b, 0.036), 0.018, "lens", 6)
        t.tube(lamp(1.135, 1.20, 0.038), lamp(1.15, 1.40, 0.038), 0.012, "amber", 6)
        # Separate lower fog light and tow-eye recess, with a painted surround.
        pts = [bumper(side * y, z, 0.019) for y, z in ((0.82, 0.48), (1.00, 0.49), (1.015, 0.67), (0.82, 0.68))]
        t.face(pts if side > 0 else pts[::-1], "graphite")
        pts = [bumper(side * y, z, 0.023) for y, z in ((0.855, 0.515), (0.97, 0.52), (0.97, 0.64), (0.855, 0.64))]
        t.face(pts if side > 0 else pts[::-1], "lens")
        if t.lod < 2:
            # Press lines split the bumper cheeks and run back into the arch.
            for a, b in zip([(0.73, 0.40), (0.77, 0.75), (0.72, 0.82)],
                            [(0.77, 0.75), (0.72, 0.82), (0.68, 1.18)]):
                t.tube(bumper(side * a[0], a[1], 0.008), bumper(side * b[0], b[1], 0.008), 0.004, "seam", 4)
    if t.lod == 0:
        for y in (-0.62, 0.62):
            t.tube(point(y, 2.15, 0.006), point(y, 2.17, 0.006), 0.011, "black", 8)


def interior(t):
    t.box((13.91, -1.1, 1.35), (15.91, 1.1, 1.46), "black")
    # The back wall and roof liner face into the cab.
    t.face([(13.90, -1.10, 1.45), (13.90, 1.10, 1.45), (13.90, 1.10, 3.23), (13.90, -1.10, 3.23)], "cloth")
    t.face([(13.92, -1.10, 3.25), (13.92, 1.10, 3.25), (15.69, 1.10, 3.25), (15.69, -1.10, 3.25)], "cloth")
    shell(t, [(15.30, 15.90, 1.08, 1.87, 0.12), (15.23, 15.93, 1.08, 2.14, 0.12),
              (15.32, 15.92, 1.07, 2.22, 0.10)], "graphite")
    t.box((15.26, -0.91, 2.14), (15.48, -0.33, 2.27), "black")
    for side in (-1, 1):
        inner_door = [(14.0, side * 1.12, 1.45), (15.75, side * 1.12, 1.45),
                      (15.75, side * 1.12, 2.20), (14.0, side * 1.12, 2.20)]
        t.face(inner_door if side > 0 else inner_door[::-1], "graphite")
        t.mb.push(trans(0, side * 0.64, 0))
        shell(t, [(14.35, 15.00, 0.30, 1.55, 0.11), (14.36, 15.02, 0.31, 1.68, 0.11)], "cloth")
        shell(t, [(14.30, 14.52, 0.29, 1.67, 0.08), (14.23, 14.46, 0.30, 2.36, 0.09),
                  (14.25, 14.44, 0.25, 2.46, 0.09)], "cloth")
        shell(t, [(14.26, 14.43, 0.18, 2.48, 0.07), (14.26, 14.43, 0.18, 2.66, 0.07)], "cloth")
        t.box((14.30, -0.35, 1.82), (14.83, -0.28, 1.89), "black")
        t.box((14.30, 0.28, 1.82), (14.83, 0.35, 1.89), "black")
        t.mb.pop()
    # Driver's wheel is tilted toward the seat, not a vertical disk on the glass.
    c = Vector((15.18, -0.64, 2.19))
    u, v = Vector((0, 1, 0)), Vector((-0.65, 0, 0.76))
    count = 32 if t.lod == 0 else 16
    pts = [c + 0.225 * (u * math.cos(math.tau * i / count) + v * math.sin(math.tau * i / count)) for i in range(count)]
    for a, b in zip(pts, pts[1:] + pts[:1]):
        t.tube(tuple(a), tuple(b), 0.017, "black", 6)
    for i in (0, count // 2, 3 * count // 4):
        t.tube(tuple(c), tuple(pts[i]), 0.022, "graphite", 6)
    t.box((15.14, -0.73, 2.14), (15.22, -0.55, 2.24), "black")
    # Pleated sleeper curtain and the small central infotainment display.
    for j in range(20 if t.lod == 0 else 8):
        y = -1.04 + j * (2.08 / (20 if t.lod == 0 else 8))
        t.tube((13.94, y, 1.68), (13.94, y, 3.05), 0.023, "cloth", 6)
    t.box((15.27, -0.12, 2.09), (15.30, 0.18, 2.27), "black")
