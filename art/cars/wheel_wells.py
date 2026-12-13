"""Fit wheel tubs in Blender, in metres after the car's scale step (+Y forward)."""
import math
from contextlib import contextmanager

import bmesh
import bpy
from mathutils import Vector


def cut(bm, planes):
    """Subtract a convex opening from sheet meshes, including long floor triangles.

    Split only faces that reach the opening. After each split the outside
    pieces are finished and the inside pieces go on to the next plane.
    """
    faces = list(bm.faces)
    for n, d in planes:
        faces = [f for f in faces if any(n.dot(v.co) < d for v in f.verts)]
        if not faces:
            return
    for n, d in planes:
        crossing = [f for f in faces if any(n.dot(v.co) > d for v in f.verts)]
        if crossing:
            edges = {e for f in crossing for e in f.edges}
            verts = {v for e in edges for v in e.verts}
            result = bmesh.ops.bisect_plane(bm, geom=crossing + list(edges) + list(verts),
                                            dist=0.00001, plane_co=n * d, plane_no=n)
            split = {f for f in result["geom"] if isinstance(f, bmesh.types.BMFace)}
            faces = (set(faces) - set(crossing)) | split
        faces = [f for f in faces if f.is_valid and n.dot(f.calc_center_median()) < d]
    bmesh.ops.delete(bm, geom=faces, context="FACES")


def profile(y, z, radius, top):
    # Vertical returns below the hub leave room for droop. Above the hub
    # sweep the tyre shoulder through steering lock, with a flat crown at
    # maximum bump. The shoulder sweeps a larger radius than the tread.
    yield y + radius, 0.125
    for i in range(33):
        a = math.pi * i / 32
        yield y + radius * math.cos(a), min(z + radius * math.sin(a), top)
    yield y - radius, 0.125


def liner(bm, side, inner, outer, path, lip):
    # A closed back and a rolled inside corner, facing the tyre.
    def row(x, inset):
        mid = (path[0][0] + path[-1][0]) / 2
        return [bm.verts.new((side * x, y + (mid - y) * inset, z - (z - .125) * inset))
                for y, z in path]

    prev = row(inner, .05)
    bm.faces.new(prev if side > 0 else prev[::-1])
    # Roll the outer edge back behind the fender to hide the cut ends of
    # the shell and the sill. The front openings widen towards the floor.
    for x, inset in [(inner + .009, .012), (inner + .027, 0), (outer, 0), (outer + .004, -.006)]:
        ring = row(x, inset)
        if inset < 0:
            for v in ring:
                v.co.x = side * (outer + .004 + lip * min(1, (.76 - v.co.z) / .21))
        for i in range(len(ring) - 1):
            face = (prev[i], ring[i], ring[i + 1], prev[i + 1])
            bm.faces.new(face if side > 0 else face[::-1]).smooth = True
        prev = ring


def fit(roadster):
    # Carry the lip up for bump travel, tapering the change away before
    # the vents. The Roadster's rear lip already clears the tyre.
    obj = bpy.data.objects
    for name in ("body", "body_under", "body_aero"):
        if name not in obj:
            continue
        for v in obj[name].data.vertices:
            p = v.co
            front = p.y > 0
            hub = obj["wheel_fr" if front else "wheel_rr"].location
            r = math.hypot(p.y - hub.y, p.z - hub.z)
            if roadster and not front:
                continue
            if abs(p.x) > .82 and p.z > hub.z and r < .44:
                lift = .026 if front else .030
                falloff = min(1, (.44 - r) / .08)
                p.z += lift * falloff * min(1, (p.z - hub.z) / .23) * min(1, (abs(p.x) - .82) / .07)

    # Clip the inner shell, ducts and floor back to the same opening as
    # the liner. Keep the painted lip outboard of the cut intact.
    names = ["body_under"]
    if roadster:
        names.extend(["body", "dash", "interior"])
    elif "body_aero" in obj:
        names.append("body_aero")
    meshes = {}
    for name in names:
        bm = bmesh.new()
        bm.from_mesh(obj[name].data)
        meshes[name] = bm
    for key in ("fl", "fr", "rl", "rr"):
        x, y, z = obj["wheel_" + key].location
        side = math.copysign(1, x)
        if key[0] == "f":
            # At 60 degrees the inner shoulder reaches x = 0.453 m.
            inner, outer = .435, .891
            radius, bump = (.368, .022) if roadster else (.372, .015)
            lip = .046 if roadster else .027
        else:
            inner, outer = (.641, .948) if roadster else (.58, .925)
            radius, bump = .378, .018
            lip = .01
        top = 2 * z + bump + .009
        path = list(profile(y, z + bump, radius, top))
        planes = [(Vector((-side, 0, 0)), -inner + .002)]
        for (y0, z0), (y1, z1) in zip(path, path[1:]):
            n = Vector((0, z1 - z0, y0 - y1)).normalized()
            planes.append((n, n.y * y0 + n.z * z0 + .002))
        for name, bm in meshes.items():
            # Only the lower, carbon part of the Roadster shell runs under
            # the wheels. The GT3 RS fallback has vanes across the opening.
            limits = []
            if name == "body":
                limits = [(Vector((0, 0, 1)), .27)]
            if name not in ("body_aero", "interior"):
                limits.append((Vector((side, 0, 0)), outer + .006))
            cut(bm, limits + planes)
        liner(meshes["body_under"], side, inner, outer, path, lip)
    for name, bm in meshes.items():
        bm.to_mesh(obj[name].data)
        bm.free()


@contextmanager
def porsche_export():
    """The interactive fallback exporter may be run repeatedly on the same source."""
    originals = {}
    try:
        for name in ("body", "body_under", "body_aero"):
            obj = bpy.data.objects[name]
            originals[obj] = obj.data
            obj.data = obj.data.copy()
        fit(roadster=False)
        yield
    finally:
        for obj, original in originals.items():
            copy = obj.data
            obj.data = original
            bpy.data.meshes.remove(copy)
