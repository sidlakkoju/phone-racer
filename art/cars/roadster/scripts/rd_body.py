import bpy
import bmesh
import math
from mathutils import Vector
from rd_common import *

ST_Y = [2.27, 2.05, 1.62, 1.36, 0.86, 0.40, 0.00, -0.40, -1.05, -1.41, -1.85, -2.12, -2.25]

L = {}
L[0] = [(0, .15), (0, .12), (0, .12), (0, .12), (0, .12), (0, .12), (0, .12), (0, .12), (0, .12), (0, .14), (0, .22), (0, .30, -1.90), (0, .585, -1.93)]
L[1] = [(.60, .15, 2.23), (.70, .12), (.82, .12), (.84, .12), (.86, .12), (.87, .12), (.88, .12), (.88, .12), (.88, .13), (.86, .16), (.84, .24), (.84, .32, -1.90), (.84, .585, -1.93)]
L[2] = [(.69, .19, 2.20), (.865, .15), (.975, .14), (.985, .14), (.99, .14), (.99, .14), (.99, .14), (.99, .14), (.995, .16), (.995, .24), (.975, .30), (.965, .36), (.95, .42, -2.20)]
L[3] = [(.70, .255, 2.19), (.87, .26), (.985, .265), (.99, .265), (.995, .265, .80), (.995, .265), (.995, .27), (.995, .28, -.19), (1.0, .40), (1.0, .52), (.995, .58), (.975, .58), (.955, .57, -2.20)]
L[4] = [(.69, .40, 2.20), (.875, .50), (.985, .66), (.995, .63), (1.0, .59, .875), (1.0, .61), (1.0, .63), (1.0, .66, -.30), (1.0, .75), (1.0, .80), (.995, .845), (.975, .80, -2.10), (.96, .60, -2.21)]
L[5] = [(.655, .43, 2.225), (.80, .535), (.90, .735), (.875, .76, 1.32), (.875, .80, .887), (.875, .85), (.875, .89), (.87, .93, -.367), (.62, .995), (.62, .975), (.62, .915), (.62, .85), (.62, .585)]
L[6] = [(.62, .435, 2.245), (.66, .535), (.68, .715), (.81, .775, 1.33), (.75, .885), (.64, 1.01), (.60, 1.10), (.57, 1.10), (.60, 1.0), (.59, .98), (.58, .92), (.58, .85), (.58, .585)]
L[7] = [(.56, .44), (.545, .53), (.48, .70, 1.60), (.76, .79, 1.36), (.70, .91), (.595, 1.035), (.555, 1.115), (.53, 1.115), (.50, 1.035), (.42, .99), (.33, .925), (.30, .85), (.30, .585)]
L[8] = [(0, .45), (0, .54), (0, .70), (0, .80, 1.40), (0, .975), (0, 1.07), (0, 1.14), (0, 1.15), (0, 1.065), (0, .995), (0, .925), (0, .85), (0, .585)]

LCREASE = [0, .5, 1, 1, 1, 1, .9, .9, 0]
NS = len(ST_Y)
NL = 9


def pt(i, j):
    p = L[j][i]
    y = p[2] if len(p) > 2 else ST_Y[i]
    return Vector((p[0], y, p[1]))


def strip_mat(i, j):
    if j <= 2:
        return 2
    if j == 5 and 3 <= i <= 7:
        return 1
    if j == 7 and 2 <= i <= 10:
        return 1
    return 0


def strip_panel(i, j):
    if 4 <= i <= 6 and j in (3, 4, 5):
        return 1
    if 8 <= i <= 10 and j in (4, 5, 6, 7):
        return 2
    return 0


def build_body(level=2):
    wipe(["body", "glass", "door_", "trunk", "_tmp"])
    bm = bmesh.new()
    cr = bm.edges.layers.float.new("crease_edge")
    pan = bm.faces.layers.int.new("panel")
    V = [[bm.verts.new(pt(i, j)) for j in range(NL)] for i in range(NS)]
    for i in range(NS - 1):
        for j in range(NL - 1):
            f = bm.faces.new((V[i][j], V[i][j + 1], V[i + 1][j + 1], V[i + 1][j]))
            f.material_index = strip_mat(i, j)
            f[pan] = strip_panel(i, j)
    for i in (0, NS - 1):
        vs = [V[i][j] for j in range(NL)]
        if i == 0:
            vs = vs[::-1]
        f = bm.faces.new(vs)
        f.material_index = 2
    bm.edges.ensure_lookup_table()
    for i in range(NS - 1):
        for j in range(NL):
            e = bm.edges.get((V[i][j], V[i + 1][j]))
            if e:
                e[cr] = LCREASE[j]
    for i in (0, NS - 1):
        for j in range(NL - 1):
            e = bm.edges.get((V[i][j], V[i][j + 1]))
            if e:
                e[cr] = 1.0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = new_obj("_tmp_body", bm, ["paint", "glass", "trim_black"], smooth=False)
    m = o.modifiers.new("mirror", "MIRROR")
    m.use_clip = True
    m.merge_threshold = 0.0005
    s = o.modifiers.new("sub", "SUBSURF")
    s.levels = level
    s.render_levels = level
    apply_mods(o)
    cut_arches(o)
    for p in o.data.polygons:
        p.use_smooth = True
    o.data.set_sharp_from_angle(angle=math.radians(18))
    o.name = "body"
    return o


def cut_arches(o):
    bm = bmesh.new()
    for sx in (1, -1):
        for (y, r) in ((FA, FR + 0.045), (RA, RR + 0.045)):
            lathe(bm, [(sx * 0.52, r), (sx * 1.2, r)], segs=40, axis="x", center=(0, y, r - 0.045), mat_index=0, cap=True)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    c = new_obj("_tmp_cut", bm, ["trim_black"], smooth=False)
    mi = len(o.data.materials)
    b = o.modifiers.new("arch", "BOOLEAN")
    b.operation = "DIFFERENCE"
    b.object = c
    b.solver = "EXACT"
    b.material_mode = "TRANSFER"
    apply_mods(o)
    bpy.data.objects.remove(c, do_unlink=True)
