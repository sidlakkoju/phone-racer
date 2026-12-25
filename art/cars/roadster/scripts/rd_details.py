import bpy
import bmesh
import math
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
from rd_common import *


def body_bvh():
    o = bpy.data.objects["body"]
    bm = bmesh.new()
    bm.from_mesh(o.data)
    bmesh.ops.transform(bm, matrix=o.matrix_world, verts=bm.verts)
    t = BVHTree.FromBMesh(bm)
    return t, bm


def project(tree, p, direction=(0, 0, -1), start=3.0):
    d = Vector(direction).normalized()
    origin = Vector(p) - d * start
    hit = tree.ray_cast(origin, d)
    if hit[0] is None:
        return None, None
    return hit[0], hit[1]


def thruster_bell(name, pos, direction, re, length, rt, pipe_r, pipe_len, ring_r, ring=0.018, mats=None, bezel=0.0):
    bm = bmesh.new()
    a1, a2 = math.tan(math.radians(52)), math.tan(math.radians(2))

    def bell(rt_, re_, ln, n=14):
        tm = (re_ - a2 * ln - rt_) / (a1 - a2)
        rm = rt_ + a1 * tm
        out = []
        for i in range(n + 1):
            s_ = i / n
            out.append((ln - (2 * (1 - s_) * s_ * tm + s_ * s_ * ln), (1 - s_) ** 2 * rt_ + 2 * (1 - s_) * s_ * rm + s_ * s_ * re_))
        return out

    lathe(bm, bell(rt, re, length), segs=32, axis="y", mat_index=1)
    inner = bell(rt - 0.003, re - 0.002, length - 0.002)
    lathe(bm, [(0.0, re), (0.0, re - 0.002)] + inner[::-1], segs=32, axis="y", mat_index=0)
    ln = length
    lathe(bm, [(ln - 0.002, rt - 0.003), (ln + 0.04, (rt - 0.003) * 0.85), (ln + 0.04, 0.0005)], segs=32, axis="y", mat_index=1)
    lathe(bm, [(ln, rt), (ln, ring_r), (ln + ring * 0.33, ring_r), (ln + ring * 0.33, ring_r - 0.005), (ln + ring * 0.67, ring_r - 0.005), (ln + ring * 0.67, ring_r), (ln + ring, ring_r), (ln + ring, pipe_r)], segs=32, axis="y", mat_index=2)
    lathe(bm, [(ln + ring, pipe_r), (ln + ring + pipe_len, pipe_r), (ln + ring + pipe_len, 0.0005)], segs=32, axis="y", mat_index=3)
    if bezel:
        lathe(bm, [(0.0, re - 0.002), (-0.0012, re), (-0.0012, re + bezel), (0.004, re + bezel + 0.0015)], segs=32, axis="y", mat_index=2)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj(name, bm, mats or ["titanium", "trim_black", "aluminium", "trim_black"], angle=40)
    o.location = pos
    o.rotation_euler = Vector((0, -1, 0)).rotation_difference(Vector(direction).normalized()).to_euler()
    o["exhaust_axis_godot"] = "+Z"
    return o


def thruster_stack(name, pos, direction, mats=None, extra=None):
    # the front down-thruster as it hangs under its fairing: a wide collar, a beaded neck and a short
    # bell that flares a little to the exit. The origin is the centre of the exit, as in thruster_bell.
    # extra(bm) can add brackets in the nozzle's own frame (y up the nozzle from the exit)
    bm = bmesh.new()
    lathe(bm, [(0.0, 0.0355), (0.012, 0.0338), (0.028, 0.0322), (0.044, 0.0311), (0.058, 0.0305)], segs=32, axis="y", mat_index=1)
    lathe(bm, [(0.058, 0.0305), (0.058, 0.0335), (0.064, 0.0335), (0.064, 0.0290), (0.071, 0.0290), (0.072, 0.0325), (0.076, 0.0325), (0.077, 0.0290), (0.084, 0.0290)], segs=32, axis="y", mat_index=2)
    lathe(bm, [(0.084, 0.0290), (0.084, 0.0385), (0.086, 0.0405), (0.112, 0.0405), (0.114, 0.0385), (0.114, 0.022)], segs=32, axis="y", mat_index=2)
    lathe(bm, [(0.114, 0.022), (0.175, 0.022), (0.175, 0.0005)], segs=32, axis="y", mat_index=3)
    lathe(bm, [(0.0, 0.0355), (0.0, 0.0335), (0.012, 0.0318), (0.030, 0.0300), (0.056, 0.0285), (0.074, 0.016), (0.090, 0.012), (0.090, 0.0005)], segs=32, axis="y", mat_index=0)
    if extra is not None:
        extra(bm)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj(name, bm, mats or ["titanium", "trim_black", "aluminium", "trim_black"], angle=40)
    o.location = pos
    o.rotation_euler = Vector((0, -1, 0)).rotation_difference(Vector(direction).normalized()).to_euler()
    o["exhaust_axis_godot"] = "+Z"
    return o


def cut_port(obj, c, n, R, sides=24):
    c = Vector(c)
    n = Vector(n).normalized()
    t = n.orthogonal().normalized()
    b = n.cross(t)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    dirs = [t * math.cos(2 * math.pi * k / sides) + b * math.sin(2 * math.pi * k / sides) for k in range(sides)]

    def near(f):
        ce = f.calc_center_median()
        if abs((ce - c).dot(n)) > 0.06:
            return False
        rad = max((v.co - ce).length for v in f.verts)
        d = ce - c
        return (d - n * d.dot(n)).length < rad + R * 1.3

    for r in dirs:
        fs = [f for f in bm.faces if near(f)]
        geom = list({v for f in fs for v in f.verts}) + list({e for f in fs for e in f.edges}) + fs
        bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=c + r * R, plane_no=r, clear_inner=False, clear_outer=False)
    kill = []
    for f in bm.faces:
        d = f.calc_center_median() - c
        if abs(d.dot(n)) < 0.06 and all(d.dot(r) < R + 1e-5 for r in dirs):
            kill.append(f)
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    bm.to_mesh(obj.data)
    bm.free()
    return len(kill)


def cut_side_poly(obj, sx, poly, xmin=0.6):
    pts = [Vector((0.0, y, z)) for y, z in poly]
    cen = sum(pts, Vector()) / len(pts)
    planes = []
    for k in range(len(pts)):
        a, b = pts[k], pts[(k + 1) % len(pts)]
        e = b - a
        nrm = Vector((0.0, e.z, -e.y)).normalized()
        if nrm.dot(cen - a) > 0:
            nrm = -nrm
        planes.append((a, nrm))
    ys = [q.y for q in pts]
    zs = [q.z for q in pts]
    bm = bmesh.new()
    bm.from_mesh(obj.data)

    def near(f):
        ce = f.calc_center_median()
        if ce.x * sx < xmin:
            return False
        rad = max((v.co - ce).length for v in f.verts)
        return min(ys) - rad < ce.y < max(ys) + rad and min(zs) - rad < ce.z < max(zs) + rad

    for a, nrm in planes:
        fs = [f for f in bm.faces if near(f)]
        geom = list({v for f in fs for v in f.verts}) + list({e for f in fs for e in f.edges}) + fs
        bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=Vector((0.0, a.y, a.z)), plane_no=nrm, clear_inner=False, clear_outer=False)
    kill = []
    for f in bm.faces:
        ce = f.calc_center_median()
        if ce.x * sx < xmin:
            continue
        q = Vector((0.0, ce.y, ce.z))
        if all((q - a).dot(nrm) < 1e-5 for a, nrm in planes):
            kill.append(f)
    bmesh.ops.delete(bm, geom=kill, context="FACES")
    bm.to_mesh(obj.data)
    bm.free()
    return len(kill)
