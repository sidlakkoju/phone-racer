import bpy
import bmesh
import os
import sys
import math
import json
import struct
import shutil
import tempfile
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree
import random

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import atlas_layout
from atlas_layout import R

ENV = os.path.dirname(HERE)
REPO = os.path.dirname(os.path.dirname(ENV))
OUT = os.path.join(REPO, "game", "env", "hd")
TEX = os.path.join(ENV, "source", "textures")
if not os.path.isdir(TEX):
    TEX = os.path.join(OUT, "textures")
RENDERS = os.path.join(ENV, "renders")
STATS = os.path.join(ENV, "source", "stats")
CAR = (4.57, 1.9, 1.32)


class MB:
    def __init__(self, min_sides=0):
        self.min_sides = min_sides
        self.v = []
        self.f = []
        self.uv = []
        self.mat = []
        self.xf = [Matrix.Identity(4)]

    def push(self, m):
        self.xf.append(self.xf[-1] @ m)

    def pop(self):
        self.xf.pop()

    def face(self, pts, uvs, mat=0):
        m = self.xf[-1]
        i = len(self.v)
        self.v.extend([tuple(m @ Vector(p)) for p in pts])
        self.f.append(tuple(range(i, i + len(pts))))
        self.uv.append(list(uvs))
        self.mat.append(mat)

    def tris(self):
        return sum(len(f) - 2 for f in self.f)

    def add(self, other, m=None, mat=None):
        m = self.xf[-1] @ (m if m is not None else Matrix.Identity(4))
        i = len(self.v)
        self.v.extend([tuple(m @ Vector(p)) for p in other.v])
        self.f.extend([tuple(k + i for k in f) for f in other.f])
        self.uv.extend(other.uv)
        self.mat.extend(other.mat if mat is None else [mat] * len(other.mat))

    def mirror_x(self, about):
        self.v = [(2 * about - p[0], p[1], p[2]) for p in self.v]
        self.f = [tuple(reversed(f)) for f in self.f]
        self.uv = [list(reversed(u)) for u in self.uv]

    def quad(self, p0, p1, p2, p3, reg, u0=0.0, v0=0.0, u1=1.0, v1=1.0, mat=0):
        r = R[reg] if isinstance(reg, str) else reg
        self.face([p0, p1, p2, p3], [r.uv(u0, v0), r.uv(u1, v0), r.uv(u1, v1), r.uv(u0, v1)], mat)

    def box(self, x0, y0, z0, x1, y1, z1, reg, skip="", mat=0, vr=None, vtop=(0.75, 0.95), fit=False, uoff=0.0):
        r = R[reg]
        strip = r.u_m is not None and not fit
        za, zb = vr if vr else (z0, z1)

        def uvf(a, a0, a1, z):
            u = (a + uoff) if strip else (a - a0) / (a1 - a0)
            return r.uv(u, (z - za) / (zb - za))

        def uvt(x, y):
            u = (x + uoff) if strip else (x - x0) / (x1 - x0)
            return r.uv(u, vtop[0] + (y - y0) / (y1 - y0) * (vtop[1] - vtop[0]))

        if "y-" not in skip:
            self.face([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], [uvf(x0, x0, x1, z0), uvf(x1, x0, x1, z0), uvf(x1, x0, x1, z1), uvf(x0, x0, x1, z1)], mat)
        if "y+" not in skip:
            self.face([(x1, y1, z0), (x0, y1, z0), (x0, y1, z1), (x1, y1, z1)], [uvf(x1, x0, x1, z0), uvf(x0, x0, x1, z0), uvf(x0, x0, x1, z1), uvf(x1, x0, x1, z1)], mat)
        if "x+" not in skip:
            self.face([(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)], [uvf(y0, y0, y1, z0), uvf(y1, y0, y1, z0), uvf(y1, y0, y1, z1), uvf(y0, y0, y1, z1)], mat)
        if "x-" not in skip:
            self.face([(x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1)], [uvf(y1, y0, y1, z0), uvf(y0, y0, y1, z0), uvf(y0, y0, y1, z1), uvf(y1, y0, y1, z1)], mat)
        if "z+" not in skip:
            self.face([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], [uvt(x0, y0), uvt(x1, y0), uvt(x1, y1), uvt(x0, y1)], mat)
        if "z-" not in skip:
            self.face([(x0, y1, z0), (x1, y1, z0), (x1, y0, z0), (x0, y0, z0)], [uvt(x0, y1), uvt(x1, y1), uvt(x1, y0), uvt(x0, y0)], mat)

    def loft(self, sections, us, reg, vs, both=False, mat=0, tile_v=False):
        r = R[reg]

        def uv(u, v):
            if tile_v:
                return (u / r.u_m, v / r.v_m)
            return r.uv(u, v)

        for a in range(len(sections) - 1):
            sa, sb = sections[a], sections[a + 1]
            for i in range(len(sa) - 1):
                pts = [sa[i], sb[i], sb[i + 1], sa[i + 1]]
                uvs = [uv(us[a], vs[i]), uv(us[a + 1], vs[i]), uv(us[a + 1], vs[i + 1]), uv(us[a], vs[i + 1])]
                self.face(pts, uvs, mat)
                if both:
                    self.face(list(reversed(pts)), list(reversed(uvs)), mat)

    def extrude(self, prof, xs, reg, v0=0.0, v1=1.0, both=False, mat=0, uoff=0.0, vs=None):
        if vs is None:
            ln = [0.0]
            for i in range(len(prof) - 1):
                ln.append(ln[-1] + math.hypot(prof[i + 1][0] - prof[i][0], prof[i + 1][1] - prof[i][1]))
            vs = [v0 + (v1 - v0) * l / ln[-1] for l in ln]
        secs = [[(x, p[0], p[1]) for p in prof] for x in xs]
        self.loft(secs, [x + uoff for x in xs], reg, vs, both, mat)

    def tube(self, p0, p1, r0, r1, n, reg, v0=0.0, v1=1.0, cap0=False, cap1=False, along_u=False, uoff=0.0, mat=0, rot=0.0, us=1.0):
        r = R[reg]
        if n > 3:
            n = max(n, self.min_sides)
        p0 = Vector(p0)
        p1 = Vector(p1)
        a = (p1 - p0)
        ln = a.length
        a.normalize()
        ref = Vector((0, 0, 1)) if abs(a.z) < 0.9 else Vector((1, 0, 0))
        e1 = ref.cross(a).normalized()
        e2 = a.cross(e1)
        ring0, ring1 = [], []
        for k in range(n + 1):
            t = rot + 2 * math.pi * k / n
            d = e1 * math.cos(t) + e2 * math.sin(t)
            ring0.append(p0 + d * r0)
            ring1.append(p1 + d * r1)
        circ = 2 * math.pi * max(r0, r1) * us
        for k in range(n):
            if along_u:
                ua, ub = uoff, uoff + ln * (us if r.u_m is None else 1.0)
                va, vb = v0 + (v1 - v0) * k / n, v0 + (v1 - v0) * (k + 1) / n
                uvs = [r.uv(ua, va), r.uv(ua, vb), r.uv(ub, vb), r.uv(ub, va)]
            else:
                ua, ub = uoff + circ * k / n, uoff + circ * (k + 1) / n
                uvs = [r.uv(ua, v0), r.uv(ub, v0), r.uv(ub, v1), r.uv(ua, v1)]
            self.face([tuple(ring0[k]), tuple(ring0[k + 1]), tuple(ring1[k + 1]), tuple(ring1[k])], uvs, mat)
        cuv = [r.uv(uoff + 0.02 + 0.02 * math.cos(2 * math.pi * k / n), 0.9 + 0.05 * math.sin(2 * math.pi * k / n)) for k in range(n)]
        if cap1:
            self.face([tuple(ring1[k]) for k in range(n)], cuv, mat)
        if cap0:
            self.face([tuple(ring0[k]) for k in reversed(range(n))], list(reversed(cuv)), mat)

    def lathe(self, c, prof, n, reg, vs, a0=0.0, a1=2 * math.pi, mat=0, urep=1.0, uoff=0.0):
        r = R[reg]
        secs = []
        us = []
        for k in range(n + 1):
            t = a0 + (a1 - a0) * k / n
            secs.append([(c[0] + p[0] * math.cos(t), c[1] + p[0] * math.sin(t), c[2] + p[1]) for p in prof])
            us.append(t / (2 * math.pi) * urep + uoff)
        for a in range(n):
            for i in range(len(prof) - 1):
                pts = [secs[a][i], secs[a + 1][i], secs[a + 1][i + 1], secs[a][i + 1]]
                uvs = [r.uv(us[a], vs[i]), r.uv(us[a + 1], vs[i]), r.uv(us[a + 1], vs[i + 1]), r.uv(us[a], vs[i + 1])]
                self.face(pts, uvs, mat)

    def panel(self, o, d, a, b, z0, z1, reg, v0=0.0, v1=1.0, uoff=0.0, fit=False, mat=0, fu=None):
        r = R[reg]
        o = Vector(o)
        d = Vector(d)
        zv = Vector((0, 0, 1))
        pts = [tuple(o + d * a + zv * z0), tuple(o + d * b + zv * z0), tuple(o + d * b + zv * z1), tuple(o + d * a + zv * z1)]
        ua, ub = fu if fu else ((0.0, 1.0) if fit else (a + uoff, b + uoff))
        self.face(pts, [r.uv(ua, v0), r.uv(ub, v0), r.uv(ub, v1), r.uv(ua, v1)], mat)

    def deck(self, x0, x1, y0, y1, z, reg, step=2.0, up=True, v0=0.0, v1=1.0, mat=0, z1=None):
        r = R[reg]
        n = max(1, int(round((y1 - y0) / step)))
        zb = z if z1 is None else z1
        for i in range(n):
            ya = y0 + (y1 - y0) * i / n
            yb = y0 + (y1 - y0) * (i + 1) / n
            za = z + (zb - z) * i / n
            zc = z + (zb - z) * (i + 1) / n
            pts = [(x0, ya, za), (x1, ya, za), (x1, yb, zc), (x0, yb, zc)]
            uvs = [r.uv(x0, v0), r.uv(x1, v0), r.uv(x1, v1), r.uv(x0, v1)]
            if not up:
                pts.reverse()
                uvs.reverse()
            self.face(pts, uvs, mat)

    def slab(self, x0, x1, y0, y1, za, zb, th, reg_top, reg_bot, reg_edge=None, step=2.0, v=(0.0, 1.0), vb=(0.3, 0.8)):
        reg_edge = reg_edge or reg_bot
        n = max(1, int(round((y1 - y0) / step)))
        self.deck(x0, x1, y0, y1, za, reg_top, step=step, z1=zb, v0=v[0], v1=v[1])
        self.deck(x0, x1, y0, y1, za - th, reg_bot, step=step, up=False, z1=zb - th, v0=vb[0], v1=vb[1])
        self.quad((x0, y0, za - th), (x1, y0, za - th), (x1, y0, za), (x0, y0, za), reg_edge, x0, 0.4, x1, 0.6)
        self.quad((x1, y1, zb - th), (x0, y1, zb - th), (x0, y1, zb), (x1, y1, zb), reg_edge, x1, 0.4, x0, 0.6)
        for i in range(n):
            ya = y0 + (y1 - y0) * i / n
            yb = y0 + (y1 - y0) * (i + 1) / n
            zc = za + (zb - za) * i / n
            zd = za + (zb - za) * (i + 1) / n
            self.quad((x0, yb, zd - th), (x0, ya, zc - th), (x0, ya, zc), (x0, yb, zd), reg_edge, yb, 0.4, ya, 0.6)
            self.quad((x1, ya, zc - th), (x1, yb, zd - th), (x1, yb, zd), (x1, ya, zc), reg_edge, ya, 0.4, yb, 0.6)

    def truss(self, p0, p1, w, h, panels, lod, reg="steel_white", rc=0.045, rd=0.022, mat=0):
        rc *= [1.0, 1.5, 2.4][lod]
        rd *= [1.0, 1.8, 2.2][lod]
        p0 = Vector(p0)
        p1 = Vector(p1)
        a = (p1 - p0)
        ln = a.length
        a.normalize()
        ref = Vector((0, 0, 1)) if abs(a.z) < 0.9 else Vector((1, 0, 0))
        e1 = ref.cross(a).normalized()
        e2 = a.cross(e1)
        cs = [e1 * (w / 2) + e2 * (h / 2), -e1 * (w / 2) + e2 * (h / 2), -e1 * (w / 2) - e2 * (h / 2), e1 * (w / 2) - e2 * (h / 2)]
        nc = [6, 4, 3][lod]
        for c in cs:
            self.tube(p0 + c, p1 + c, rc, rc, nc, reg, 0.3, 0.7, along_u=True, mat=mat)
        faces = range(4) if lod < 2 else (0, 2)
        for i in range(panels):
            sa = p0 + a * (ln * i / panels)
            sb = p0 + a * (ln * (i + 1) / panels)
            for k in faces:
                c0, c1 = cs[k], cs[(k + 1) % 4]
                if i % 2:
                    c0, c1 = c1, c0
                self.tube(sa + c0, sb + c1, rd * (1.0 if lod < 2 else 1.4), rd * (1.0 if lod < 2 else 1.4), 4 if lod == 0 else 3, reg, 0.3, 0.7, along_u=True, mat=mat)
            if lod == 0:
                for k in range(4):
                    self.tube(sa + cs[k], sa + cs[(k + 1) % 4], rd, rd, 4, reg, 0.3, 0.7, along_u=True, mat=mat)

    def pipe(self, pts, r, n, reg, v0=0.0, v1=1.0, uoff=0.0, mat=0):
        rg = R[reg]
        P = [Vector(p) for p in pts]
        rings = []
        ln = [0.0]
        for i, p in enumerate(P):
            a = (P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]).normalized()
            e1 = Vector((1, 0, 0)) if abs(a.x) < 0.9 else Vector((0, 1, 0))
            e1 = (e1 - a * e1.dot(a)).normalized()
            e2 = a.cross(e1)
            rings.append([tuple(p + (e1 * math.cos(2 * math.pi * k / n) + e2 * math.sin(2 * math.pi * k / n)) * r) for k in range(n + 1)])
            if i:
                ln.append(ln[-1] + (P[i] - P[i - 1]).length)
        circ = 2 * math.pi * r
        for i in range(len(P) - 1):
            va = v0 + (v1 - v0) * ln[i] / ln[-1]
            vb = v0 + (v1 - v0) * ln[i + 1] / ln[-1]
            for k in range(n):
                ua, ub = uoff + circ * k / n, uoff + circ * (k + 1) / n
                self.face([rings[i][k], rings[i][k + 1], rings[i + 1][k + 1], rings[i + 1][k]], [rg.uv(ua, va), rg.uv(ub, va), rg.uv(ub, vb), rg.uv(ua, vb)], mat)

    def poly(self, pts, reg, uvfn, mat=0):
        r = R[reg]
        self.face(pts, [r.uv(*uvfn(p)) for p in pts], mat)


def rot_z(a):
    return Matrix.Rotation(a, 4, "Z")


def trans(x, y, z):
    return Matrix.Translation((x, y, z))


def reset_scene():
    for coll in (bpy.data.objects, bpy.data.meshes, bpy.data.materials, bpy.data.images, bpy.data.cameras, bpy.data.lights, bpy.data.collections, bpy.data.worlds):
        for b in list(coll):
            coll.remove(b)


def image(fname, noncolor=False):
    path = os.path.join(TEX, fname)
    img = bpy.data.images.get(fname) or bpy.data.images.load(path)
    if noncolor:
        img.colorspace_settings.name = "Non-Color"
    return img


def material(name, atlas, alpha=False, emission=False, two_sided=False, orm=True, normal=True, rough=0.5, metal=0.0, vcol=True, blend=False, cutoff=0.3):
    if name in bpy.data.materials:
        return bpy.data.materials[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = image(atlas + ("_albedo.png" if alpha else "_albedo.jpg"))
    tex.location = (-600, 300)
    if vcol:
        vc = nt.nodes.new("ShaderNodeVertexColor")
        vc.layer_name = "Col"
        mx = nt.nodes.new("ShaderNodeMix")
        mx.data_type = "RGBA"
        mx.blend_type = "MULTIPLY"
        mx.inputs[0].default_value = 1.0
        nt.links.new(tex.outputs["Color"], mx.inputs[6])
        nt.links.new(vc.outputs["Color"], mx.inputs[7])
        nt.links.new(mx.outputs[2], bsdf.inputs["Base Color"])
    else:
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if alpha and blend:
        nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
        try:
            mat.surface_render_method = "BLENDED"
        except Exception:
            pass
    elif alpha:
        mth = nt.nodes.new("ShaderNodeMath")
        mth.operation = "GREATER_THAN"
        mth.inputs[1].default_value = cutoff
        nt.links.new(tex.outputs["Alpha"], mth.inputs[0])
        nt.links.new(mth.outputs[0], bsdf.inputs["Alpha"])
        try:
            mat.surface_render_method = "DITHERED"
        except Exception:
            pass
    if orm:
        t2 = nt.nodes.new("ShaderNodeTexImage")
        t2.image = image(atlas + "_orm.jpg", True)
        t2.location = (-900, 0)
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        sep.location = (-600, 0)
        nt.links.new(t2.outputs["Color"], sep.inputs[0])
        nt.links.new(sep.outputs[1], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs[2], bsdf.inputs["Metallic"])
    if normal:
        t3 = nt.nodes.new("ShaderNodeTexImage")
        t3.image = image(atlas + "_normal.jpg", True)
        t3.location = (-900, -300)
        nm = nt.nodes.new("ShaderNodeNormalMap")
        nm.location = (-600, -300)
        nt.links.new(t3.outputs["Color"], nm.inputs["Color"])
        nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    if emission:
        t4 = nt.nodes.new("ShaderNodeTexImage")
        t4.image = image(atlas + "_emission.jpg")
        t4.location = (-600, -600)
        nt.links.new(t4.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = 1.0
    mat.use_backface_culling = not two_sided
    mat["two_sided"] = two_sided
    mat["alpha_clip"] = alpha and not blend
    mat["alpha_blend"] = blend
    mat["cutoff"] = cutoff
    return mat


def collection(name):
    c = bpy.data.collections.get(name)
    if not c:
        c = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(c)
    return c


def to_object(mb, name, mats, coll, smooth_angle=35.0, weld=True, colors=None, uv2=None):
    me = bpy.data.meshes.new(name)
    me.from_pydata(mb.v, [], mb.f)
    if mats:
        for m in mats:
            me.materials.append(m)
        uvl = me.uv_layers.new(name="UVMap")
        flat = [c for face in mb.uv for uv in face for c in uv]
        uvl.data.foreach_set("uv", flat)
        me.polygons.foreach_set("material_index", mb.mat)
    if uv2 is not None:
        u2 = me.uv_layers.new(name="UVMap2")
        u2.data.foreach_set("uv", [c for face in uv2 for uv in face for c in uv])
    if colors is not None:
        ca = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
        for i, c in enumerate(colors):
            ca.data[i].color = c
    me.update()
    if weld:
        bm = bmesh.new()
        bm.from_mesh(me)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0002)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=0.00001)
        bm.to_mesh(me)
        bm.free()
    if mats:
        me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
        me.set_sharp_from_angle(angle=math.radians(smooth_angle))
    me.update()
    ob = bpy.data.objects.new(name, me)
    coll.objects.link(ob)
    return ob


def _vnoise(x, y, seed):
    def h(i, j):
        return random.Random(i * 73856093 ^ j * 19349663 ^ seed * 83492791).random()
    xi, yi = math.floor(x), math.floor(y)
    fx, fy = x - xi, y - yi
    fx = fx * fx * (3 - 2 * fx)
    fy = fy * fy * (3 - 2 * fy)
    a = h(xi, yi) * (1 - fx) + h(xi + 1, yi) * fx
    b = h(xi, yi + 1) * (1 - fx) + h(xi + 1, yi + 1) * fx
    return a * (1 - fy) + b * fy


def _hemi(n, seed=3):
    rng = random.Random(seed)
    out = []
    for i in range(n):
        u, v = (i + rng.random()) / n, rng.random()
        r = math.sqrt(u)
        t = 2 * math.pi * v
        out.append((r * math.cos(t), r * math.sin(t), math.sqrt(max(0.0, 1 - u))))
    return out


def _reach(face, edge):
    a = edge.verts[0].co
    d = (edge.verts[1].co - a).normalized()
    return max(((v.co - a) - d * (v.co - a).dot(d)).length for v in face.verts)


def bevel_object(ob, width, angle=40.0, segments=1):
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    lim = math.radians(angle)
    edges = []
    for e in bm.edges:
        if len(e.link_faces) != 2 or not e.is_convex or e.calc_face_angle(0.0) < lim or e.calc_length() < width * 3:
            continue
        if min(_reach(f, e) for f in e.link_faces) < width * 2.4:
            continue
        edges.append(e)
    if edges:
        bmesh.ops.bevel(bm, geom=edges, offset=width, offset_type="OFFSET", segments=segments, profile=0.5, affect="EDGES", clamp_overlap=True)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0002)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=0.00002)
    bm.to_mesh(me)
    bm.free()
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.set_sharp_from_angle(angle=math.radians(50.0))
    me.update()


def weighted_normals(ob):
    md = ob.modifiers.new("wn", "WEIGHTED_NORMAL")
    md.keep_sharp = True
    md.weight = 80


def bake_ao(ob, dist=1.2, samples=20, strength=0.8, ground=True, grime=None, floor_z=0.0):
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    verts = [v.co.copy() for v in bm.verts]
    polys = [[v.index for v in f.verts] for f in bm.faces]
    if ground:
        n0 = len(verts)
        verts += [Vector((-500, -500, floor_z)), Vector((500, -500, floor_z)), Vector((500, 500, floor_z)), Vector((-500, 500, floor_z))]
        polys.append([n0, n0 + 1, n0 + 2, n0 + 3])
    bvh = BVHTree.FromPolygons(verts, polys, all_triangles=False)
    hemi = _hemi(samples)
    if "Col" in me.color_attributes:
        me.color_attributes.remove(me.color_attributes["Col"])
    cols = [1.0] * (len(me.loops) * 4)
    for f in bm.faces:
        n = f.normal
        if n.length < 0.5:
            continue
        ref = Vector((0, 0, 1)) if abs(n.z) < 0.9 else Vector((1, 0, 0))
        t1 = ref.cross(n).normalized()
        t2 = n.cross(t1)
        c = f.calc_center_median()
        for lp in f.loops:
            p = lp.vert.co.lerp(c, 0.12) + n * 0.012
            occ = 0.0
            for h in hemi:
                d = t1 * h[0] + t2 * h[1] + n * h[2]
                hit = bvh.ray_cast(p, d, dist)
                if hit[0] is not None:
                    occ += 1.0 - 0.6 * (hit[3] / dist)
            val = 1.0 - strength * occ / samples
            val = max(0.05, min(1.0, val))
            i = lp.index * 4
            cols[i] = cols[i + 1] = cols[i + 2] = val
    bm.free()
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    ca.data.foreach_set("color", cols)
    me.color_attributes.active_color = ca
    try:
        me.color_attributes.render_color_index = 0
    except Exception:
        pass
    me.update()


def tri_count(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)


def col_boxes(name, boxes, coll):
    mb = MB()
    for b in boxes:
        x0, y0, z0, x1, y1, z1 = b
        z = [(0, 0)] * 4
        mb.face([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], z)
        mb.face([(x1, y1, z0), (x0, y1, z0), (x0, y1, z1), (x1, y1, z1)], z)
        mb.face([(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)], z)
        mb.face([(x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1)], z)
        mb.face([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], z)
        mb.face([(x0, y1, z0), (x1, y1, z0), (x1, y0, z0), (x0, y0, z0)], z)
    ob = to_object(mb, name, None, coll)
    ob.display_type = "WIRE"
    ob.hide_render = True
    return ob


class Family:
    def __init__(self, name):
        self.name = name
        self.assets = {}
        reset_scene()

    def add(self, asset, builder, mats, col=None, extras=None, smooth=35.0, info=None, bevel=0.0, ao=None, grime=None, bevel1=False, segments=1):
        coll = collection(asset)
        lods = []
        aokw = dict(dist=1.2, samples=20, strength=0.8)
        aokw.update(ao or {})
        for lod in range(3):
            mb = builder(lod)
            ob = to_object(mb, "%s_lod%d" % (asset, lod), mats, coll, smooth)
            if bevel and lod < (2 if bevel1 else 1):
                bevel_object(ob, bevel, segments=segments if lod == 0 else 1)
            if mats:
                weighted_normals(ob)
            bake_ao(ob, grime=grime, **aokw)
            lods.append(ob)
        colob = col_boxes(asset + "_col", col, coll) if col else None
        ex = []
        if extras:
            for nm, spec in extras().items():
                mb, emats, uv2 = spec[:3]
                eo = to_object(mb, nm, emats, coll, smooth, uv2=uv2)
                if len(spec) > 3:
                    weighted_normals(eo)
                    bake_ao(eo, **spec[3])
                else:
                    bake_ao(eo, dist=0.01, samples=1, strength=0.0, ground=False)
                ex.append(eo)
        self.assets[asset] = dict(lods=lods, col=colob, extras=ex, info=info or {})
        return self.assets[asset]

    def objects(self, asset):
        a = self.assets[asset]
        return a["lods"] + ([a["col"]] if a["col"] else []) + a["extras"]

    def stats(self):
        out = {}
        for k, a in self.assets.items():
            lo = a["lods"][0]
            bpy.context.view_layer.update()
            pts = [lo.matrix_world @ Vector(c) for c in lo.bound_box]
            for e in a["extras"]:
                pts += [Vector(c) for c in e.bound_box]
            mn = [min(p[i] for p in pts) for i in range(3)]
            mx = [max(p[i] for p in pts) for i in range(3)]
            mats = sorted({m.name for o in a["lods"] + a["extras"] for m in o.data.materials})
            out[k] = dict(tris=[tri_count(o) for o in a["lods"]], dims=[round(mx[i] - mn[i], 2) for i in range(3)],
                          bmin=[round(v, 2) for v in mn], bmax=[round(v, 2) for v in mx], materials=mats,
                          extras={e.name: tri_count(e) for e in a["extras"]}, col=a["col"].name if a["col"] else None,
                          col_tris=tri_count(a["col"]) if a["col"] else 0, info=a["info"])
        os.makedirs(STATS, exist_ok=True)
        with open(os.path.join(STATS, self.name + ".json"), "w") as f:
            json.dump(out, f, indent=1)
        return out

    def export(self):
        os.makedirs(os.path.join(OUT, "textures"), exist_ok=True)
        for k in self.assets:
            export_glb(k, self.objects(k))

    def save(self):
        for a in self.assets.values():
            for o in a["lods"][1:]:
                o.hide_set(True)
                o.hide_render = True
            if a["col"]:
                a["col"].hide_set(True)
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ENV, self.name + ".blend"), relative_remap=True)

    def show_only(self, asset):
        for k, a in self.assets.items():
            for i, o in enumerate(a["lods"]):
                o.hide_render = not (k == asset and i == 0)
            for o in a["extras"]:
                o.hide_render = k != asset


IMPORT_STUB = """[remap]

importer="scene"
importer_version=1
type="PackedScene"

[params]

meshes/ensure_tangents=true
meshes/generate_lods=false
meshes/create_shadow_meshes=true
"""


def write_import(name):
    path = os.path.join(OUT, name + ".glb.import")
    if os.path.exists(path):
        with open(path) as f:
            txt = f.read()
        if "meshes/generate_lods=true" in txt:
            with open(path, "w") as f:
                f.write(txt.replace("meshes/generate_lods=true", "meshes/generate_lods=false"))
    else:
        with open(path, "w") as f:
            f.write(IMPORT_STUB)


def export_glb(name, objs, extras=False):
    """extras=True also writes the objects' custom properties as glTF extras."""
    for o in bpy.context.scene.objects:
        o.hide_set(False)
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    tmp = tempfile.mkdtemp(prefix="envexp_")
    gl = os.path.join(tmp, name + ".gltf")
    kw = dict(filepath=gl, export_format="GLTF_SEPARATE", use_selection=True, export_apply=True, export_keep_originals=True,
              export_yup=True, export_animations=False, export_cameras=False, export_lights=False, export_tangents=False, export_extras=extras)
    try:
        bpy.ops.export_scene.gltf(export_vertex_color="MATERIAL", **kw)
    except TypeError:
        bpy.ops.export_scene.gltf(**kw)
    with open(gl) as f:
        js = json.load(f)
    for im in js.get("images", []):
        base = os.path.basename(im["uri"].replace("%20", " "))
        src = os.path.join(TEX, base)
        dst = os.path.join(OUT, "textures", base)
        if not os.path.exists(dst) or os.path.getmtime(dst) < os.path.getmtime(src):
            shutil.copyfile(src, dst)
        im["uri"] = "textures/" + base
    for m in js.get("materials", []):
        bm = bpy.data.materials.get(m["name"])
        if bm and bm.get("alpha_clip"):
            m["alphaMode"] = "MASK"
            m["alphaCutoff"] = bm["cutoff"]
        if bm and bm.get("alpha_blend"):
            m["alphaMode"] = "BLEND"
            m.pop("alphaCutoff", None)
        if bm and bm.get("two_sided"):
            m["doubleSided"] = True
    with open(os.path.join(tmp, js["buffers"][0]["uri"]), "rb") as f:
        binb = f.read()
    del js["buffers"][0]["uri"]
    jb = json.dumps(js, separators=(",", ":")).encode()
    jb += b" " * ((4 - len(jb) % 4) % 4)
    binb += b"\0" * ((4 - len(binb) % 4) % 4)
    with open(os.path.join(OUT, name + ".glb"), "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(jb) + 8 + len(binb)))
        f.write(struct.pack("<I4s", len(jb), b"JSON"))
        f.write(jb)
        f.write(struct.pack("<I4s", len(binb), b"BIN\0"))
        f.write(binb)
    write_import(name)
    shutil.rmtree(tmp, ignore_errors=True)


def setup_stage(ground=300.0):
    sc = bpy.context.scene
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            sc.render.engine = eng
            break
        except TypeError:
            continue
    sc.render.resolution_x = 1280
    sc.render.resolution_y = 720
    sc.render.image_settings.file_format = "JPEG"
    sc.render.image_settings.quality = 90
    try:
        sc.eevee.taa_render_samples = 24
        sc.eevee.use_raytracing = True
    except Exception:
        pass
    try:
        sc.view_settings.view_transform = "AgX"
        sc.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass
    w = bpy.data.worlds.new("stage_world")
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    env.image = bpy.data.images.load(os.path.join(ENV, "source", "sky_2k.hdr"))
    mp = nt.nodes.new("ShaderNodeMapping")
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp.inputs["Rotation"].default_value = (0, 0, math.radians(200))
    nt.links.new(tc.outputs["Generated"], mp.inputs["Vector"])
    nt.links.new(mp.outputs["Vector"], env.inputs["Vector"])
    nt.links.new(env.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 1.0
    coll = collection("stage")
    mat = bpy.data.materials.new("stage_asphalt")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(os.path.join(ENV, "source", "cc0", "Asphalt031", "Asphalt031_1K-JPG_Color.jpg"))
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (ground / 3, ground / 3, 1)
    nt.links.new(tc.outputs["UV"], mp.inputs["Vector"])
    nt.links.new(mp.outputs["Vector"], tex.inputs["Vector"])
    mul = nt.nodes.new("ShaderNodeMixRGB")
    mul.blend_type = "MULTIPLY"
    mul.inputs[0].default_value = 1.0
    mul.inputs[2].default_value = (0.5, 0.5, 0.5, 1)
    nt.links.new(tex.outputs["Color"], mul.inputs[1])
    nt.links.new(mul.outputs[0], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.85
    me = bpy.data.meshes.new("stage_ground")
    h = ground / 2
    me.from_pydata([(-h, -h, 0), (h, -h, 0), (h, h, 0), (-h, h, 0)], [], [(0, 1, 2, 3)])
    me.uv_layers.new(name="UVMap")
    for i, uv in enumerate([(0, 0), (1, 0), (1, 1), (0, 1)]):
        me.uv_layers[0].data[i].uv = uv
    me.materials.append(mat)
    g = bpy.data.objects.new("stage_ground", me)
    coll.objects.link(g)
    gm = bpy.data.materials.new("stage_grass")
    gm.use_nodes = True
    gnt = gm.node_tree
    gb = next(n for n in gnt.nodes if n.type == "BSDF_PRINCIPLED")
    gt = gnt.nodes.new("ShaderNodeTexImage")
    gt.image = bpy.data.images.load(os.path.join(ENV, "source", "cc0", "Grass001", "Grass001_1K-JPG_Color.jpg"))
    gtc = gnt.nodes.new("ShaderNodeTexCoord")
    gmp = gnt.nodes.new("ShaderNodeMapping")
    gmp.inputs["Scale"].default_value = (ground / 2.5, ground / 5, 1)
    gnt.links.new(gtc.outputs["UV"], gmp.inputs["Vector"])
    gnt.links.new(gmp.outputs["Vector"], gt.inputs["Vector"])
    gnt.links.new(gt.outputs["Color"], gb.inputs["Base Color"])
    gb.inputs["Roughness"].default_value = 0.9
    vme = bpy.data.meshes.new("stage_verge")
    vme.from_pydata([(-h, 0, 0), (h, 0, 0), (h, h, 0), (-h, h, 0)], [], [(0, 1, 2, 3)])
    vme.uv_layers.new(name="UVMap")
    for i, uv in enumerate([(0, 0), (1, 0), (1, 1), (0, 1)]):
        vme.uv_layers[0].data[i].uv = uv
    vme.materials.append(gm)
    coll.objects.link(bpy.data.objects.new("stage_verge", vme))
    cm = bpy.data.materials.new("stage_car")
    cm.use_nodes = True
    b2 = next(n for n in cm.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b2.inputs["Base Color"].default_value = (0.75, 0.08, 0.05, 1)
    b2.inputs["Roughness"].default_value = 0.35
    mb = MB()
    z = [(0, 0)] * 4
    L, Wd, H = CAR
    for (x0, y0, z0, x1, y1, z1) in ((0, 0, 0.12, L, Wd, 0.75), (L * 0.28, 0.15, 0.75, L * 0.8, Wd - 0.15, H)):
        mb.face([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], z)
        mb.face([(x1, y1, z0), (x0, y1, z0), (x0, y1, z1), (x1, y1, z1)], z)
        mb.face([(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)], z)
        mb.face([(x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1)], z)
        mb.face([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], z)
    car = to_object(mb, "stage_car_box", [cm], coll)
    sun = bpy.data.lights.new("stage_sun", "SUN")
    sun.energy = 3.0
    sun.angle = math.radians(1.0)
    so = bpy.data.objects.new("stage_sun", sun)
    so.rotation_euler = (math.radians(52), 0, math.radians(-35))
    coll.objects.link(so)
    cam = bpy.data.cameras.new("stage_cam")
    co = bpy.data.objects.new("stage_cam", cam)
    coll.objects.link(co)
    sc.camera = co
    return car, co


def look_at(cam, pos, target, lens=35.0):
    cam.location = pos
    d = Vector(target) - Vector(pos)
    cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    cam.data.lens = lens
    cam.data.clip_end = 2000


def render(path):
    os.makedirs(RENDERS, exist_ok=True)
    bpy.context.scene.render.filepath = os.path.join(RENDERS, path)
    bpy.ops.render.render(write_still=True)


def render_family(fam, shots, only=None):
    car, cam = setup_stage()
    verge = bpy.data.objects["stage_verge"]
    for asset, sh in shots.items():
        if only and asset not in only:
            continue
        base = asset if asset in fam.assets else asset.rsplit("_", 1)[0]
        fam.show_only(base)
        dups = []
        for k in range(1, sh.get("repeat", 1)):
            for src in [fam.assets[base]["lods"][0]] + fam.assets[base]["extras"]:
                d = src.copy()
                d.location = (k * sh.get("step", 4.0) + sh.get("repeat_x0", 0.0), 0, 0)
                bpy.data.collections["stage"].objects.link(d)
                dups.append(d)
        for other, off in sh.get("with", []):
            for src in [fam.assets[other]["lods"][0]] + fam.assets[other]["extras"]:
                d = src.copy()
                d.hide_render = False
                d.location = off
                bpy.data.collections["stage"].objects.link(d)
                dups.append(d)
        verge.hide_render = not sh.get("verge", True)
        verge.location = (0, sh.get("verge_y", -0.6), 0.004)
        if asset not in fam.assets:
            fam.show_only(asset.rsplit("_", 1)[0])
        car.location = sh["car"]
        car.rotation_euler = (0, 0, sh.get("car_rot", 0.0))
        look_at(cam, sh["cam"], sh["target"], sh.get("lens", 35.0))
        render(asset + ".jpg")
        if "close_cam" in sh:
            look_at(cam, sh["close_cam"], sh["close_target"], sh.get("close_lens", 50.0))
            render(asset + "_close.jpg")
        for d in dups:
            bpy.data.objects.remove(d)
    stage = bpy.data.collections.get("stage")
    for o in list(stage.objects):
        bpy.data.objects.remove(o)
    bpy.data.collections.remove(stage)
