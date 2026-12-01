import bpy, bmesh, math, os
import numpy as np
from mathutils import Vector
import common, features, build, wheels
from common import *

TEX = ROOT + "/textures"
SW = {"black": (0.325, 0.925), "silver": (0.425, 0.925), "red": (0.525, 0.925), "white": (0.625, 0.925)}
CREST_UV = (0.0, 0.6875, 0.25, 1.0)


def save_image(name, arr, path, colorspace="sRGB"):
    h, w = arr.shape[:2]
    img = bpy.data.images.get(name)
    if img is not None:
        bpy.data.images.remove(img)
    img = bpy.data.images.new(name, w, h, alpha=True)
    img.pixels.foreach_set(arr[::-1].astype(np.float32).ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    img.colorspace_settings.name = colorspace
    return img


def crest_pixels(W=512, H=640):
    ys, xs = np.mgrid[0:H, 0:W]
    x = (xs + 0.5) / W * 2 - 1
    y = 1.25 - (ys + 0.5) / H * 2.5
    def shield(x, y, sx, top, bot):
        t = np.clip((top - y) / (top - bot), 0, 1)
        half = sx * np.where(t < 0.45, 1.0, np.sqrt(np.clip(1 - (np.clip(t - 0.45, 0, 1) / 0.55) ** 2.2, 0, 1)))
        return (np.abs(x) < half) & (y < top + 0.04 * np.cos(x * 1.5)) & (y > bot)
    outer = shield(x, y, 0.93, 1.12, -1.2)
    inner = shield(x, y, 0.86, 1.05, -1.12)
    gold = np.array([0.72, 0.56, 0.22])
    red = np.array([0.62, 0.04, 0.04])
    blk = np.array([0.02, 0.02, 0.02])
    rgb = np.zeros((H, W, 3))
    a = np.zeros((H, W))
    a[outer] = 1
    rgb[outer] = blk
    rgb[inner] = gold
    band = inner & (y > 0.78)
    for k in range(7):
        cx = -0.54 + 0.18 * k
        rgb[band & (np.abs(x - cx) < 0.055) & (np.abs(y - 0.90) < 0.07)] = blk
    rgb[inner & (np.abs(y - 0.76) < 0.02)] = blk
    body = inner & (y < 0.74)
    q_tl = body & (x < 0) & (y > -0.15)
    q_br = body & (x > 0) & (y < -0.15)
    for q in (q_tl, q_br):
        stripe = (np.floor((y + 2) / 0.15) % 2) == 0
        rgb[q & stripe] = red
        rgb[q & ~stripe] = blk
    for q, cx, cy in ((body & (x > 0) & (y > -0.15), 0.45, 0.3), (body & (x < 0) & (y < -0.15), -0.42, -0.6)):
        for off in (-0.22, 0.0, 0.22):
            line = np.abs((x - cx - off) - 0.12 * np.sin(5 * (y - cy))) < 0.035
            rgb[q & line & (np.abs(y - cy) < 0.36)] = blk
    rgb[body & (np.abs(x) < 0.02)] = blk
    rgb[body & (np.abs(y + 0.15) < 0.02)] = blk
    cs_o = shield(x, y + 0.02, 0.34, 0.28, -0.62)
    cs_i = shield(x, y + 0.02, 0.29, 0.23, -0.56)
    rgb[cs_o] = blk
    rgb[cs_i] = gold
    def ell(cx, cy, rx, ry, ang=0.0):
        ca, sa = math.cos(ang), math.sin(ang)
        dx, dy = x - cx, y - cy
        u = dx * ca + dy * sa
        v = -dx * sa + dy * ca
        return (u / rx) ** 2 + (v / ry) ** 2 < 1
    horse = ell(0.0, -0.2, 0.15, 0.09, 0.5) | ell(0.07, -0.02, 0.05, 0.12, -0.3) | ell(0.12, 0.09, 0.07, 0.04, 0.2) | \
        ell(-0.1, -0.36, 0.03, 0.12, 0.2) | ell(-0.03, -0.38, 0.03, 0.11, -0.2) | ell(0.16, -0.12, 0.03, 0.1, -0.9) | ell(-0.17, -0.2, 0.03, 0.1, 0.9)
    rgb[cs_i & horse] = blk
    out = np.zeros((H, W, 4))
    out[..., :3] = rgb
    out[..., 3] = a
    return out


def atlas():
    N = 2048
    A = np.zeros((N, N, 4), dtype=np.float32)
    A[0:640, 0:512] = crest_pixels()
    cols = {"black": (0.012, 0.012, 0.012), "silver": (0.75, 0.75, 0.76), "red": (0.6, 0.02, 0.02), "white": (0.95, 0.95, 0.95)}
    for k, (u, v) in SW.items():
        px = int(u * N)
        py = int((1 - v) * N)
        A[py - 60:py + 60, px - 60:px + 60, :3] = cols[k]
        A[py - 60:py + 60, px - 60:px + 60, 3] = 1
    os.makedirs(TEX, exist_ok=True)
    img = save_image("decals_atlas", A, TEX + "/decals_atlas.png")
    m = mat("decals")
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    for nd in [nd for nd in nt.nodes if nd.type == "TEX_IMAGE"]:
        nt.nodes.remove(nd)
    t = nt.nodes.new("ShaderNodeTexImage")
    t.name = "atlas"
    t.image = img
    nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
    nt.links.new(t.outputs["Alpha"], b.inputs["Alpha"])
    b.inputs["Roughness"].default_value = 0.4
    try:
        m.surface_render_method = "BLENDED"
    except Exception:
        pass
    return img


def carbon_texture():
    N = 256
    cells = 16
    c = N // cells
    ys, xs = np.mgrid[0:N, 0:N]
    cx = xs // c
    cy = ys // c
    warp = ((cx + cy) % 4) < 2
    fx = (xs % c) / c
    fy = (ys % c) / c
    shade = np.where(warp, 0.5 + 0.5 * np.sin(fx * math.pi), 0.5 + 0.5 * np.sin(fy * math.pi))
    base = np.where(warp, 0.030, 0.016) + 0.02 * shade
    A = np.ones((N, N, 4), dtype=np.float32)
    A[..., 0] = base
    A[..., 1] = base
    A[..., 2] = base * 1.05
    img = save_image("carbon_weave", A, TEX + "/carbon_weave.png")
    m = mat("carbon")
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    for nd in [nd for nd in nt.nodes if nd.type == "TEX_IMAGE"]:
        nt.nodes.remove(nd)
    t = nt.nodes.new("ShaderNodeTexImage")
    t.name = "weave"
    t.image = img
    nt.links.new(t.outputs["Color"], b.inputs["Base Color"])
    return img


def box_uv(ob, scale=0.06, only=None):
    me = ob.data
    uv = me.uv_layers.get("UVMap") or me.uv_layers.new(name="UVMap")
    idx = None if only is None else [i for i, m in enumerate(me.materials) if m and m.name in only]
    for p in me.polygons:
        if idx is not None and p.material_index not in idx:
            for li in p.loop_indices:
                uv.data[li].uv = (0.0, 0.0)
            continue
        n = p.normal
        ax = max(range(3), key=lambda k: abs(n[k]))
        for li in p.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            if ax == 0:
                u, v = co.y, co.z
            elif ax == 1:
                u, v = co.x, co.z
            else:
                u, v = co.x, co.y
            uv.data[li].uv = (u / scale, v / scale)


def text_mesh(body, size=1.0, shear=0.0, spacing=1.0, bold=0.0):
    cu = bpy.data.curves.new("_txt", "FONT")
    cu.body = body
    cu.size = size
    cu.shear = shear
    cu.space_character = spacing
    cu.offset = bold
    cu.align_x = "CENTER"
    cu.align_y = "CENTER"
    cu.resolution_u = 3
    ob = bpy.data.objects.new("_txt", cu)
    bpy.context.scene.collection.objects.link(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    bpy.data.objects.remove(ob)
    bpy.data.curves.remove(cu)
    return me


class Brand:
    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")

    def add_text(self, me, place, color, flip=False):
        vm = {}
        for v in me.vertices:
            p = place(v.co.x, v.co.y)
            if p is None:
                bpy.data.meshes.remove(me)
                return
            vm[v.index] = self.bm.verts.new(p)
        for poly in me.polygons:
            vs = [vm[i] for i in poly.vertices]
            if flip:
                vs.reverse()
            try:
                f = self.bm.faces.new(vs)
            except ValueError:
                continue
            for l in f.loops:
                l[self.uv].uv = SW[color]
        bpy.data.meshes.remove(me)

    def add_quad(self, pts, uvs):
        vs = [self.bm.verts.new(p) for p in pts]
        f = self.bm.faces.new(vs)
        for l, uv in zip(f.loops, uvs):
            l[self.uv].uv = uv
        return f

    def finish(self):
        ob = object_from_bmesh(self.name, self.bm, "car")
        self.bm.free()
        ob.data.materials.append(mat("decals"))
        return ob


def crest_quad(Bd, c, ux, uy, n, w, h, off=0.0015):
    u0, v0, u1, v1 = CREST_UV
    c = Vector(c) + Vector(n) * off
    ux = Vector(ux).normalized() * (w / 2)
    uy = Vector(uy).normalized() * (h / 2)
    return Bd.add_quad([c - ux - uy, c + ux - uy, c + ux + uy, c - ux + uy], [(u0, v0), (u1, v0), (u1, v1), (u0, v1)])


def build_all():
    src = build.SRC["src"]
    atlas()
    Bd = Brand("branding")
    p = src.ray((0, 2.02, 3), (0, 0, -1))
    p2 = src.ray((0, 2.06, 3), (0, 0, -1))
    slope = (p2 - p).normalized()
    nrm = Vector((0, -slope.z, slope.y))
    if nrm.z < 0:
        nrm = -nrm
    crest_quad(Bd, p, (-1, 0, 0), -slope, nrm, 0.052, 0.065, 0.002)

    def rear(z0, h):
        def place(u, v):
            hit = src.ray((u, -3, z0 + v), (0, 1, 0))
            if hit is None:
                return None
            return (u, hit.y - 0.0025, z0 + v)
        return place
    Bd.add_text(text_mesh("PORSCHE", 0.046, 0.0, 1.6, 0.0008), rear(0.744, 0.03), "silver")
    Bd.add_text(text_mesh("GT3 RS", 0.040, 0.25, 1.05, 0.0008), rear(0.66, 0.04), "black")

    def side(sx, y0, z0):
        def place(u, v):
            y = y0 + sx * u
            hit = src.ray((sx * 3, y, z0 + v), (-sx, 0, 0))
            if hit is None:
                return None
            return (hit.x + sx * 0.002, y, z0 + v)
        return place
    for sx in (-1, 1):
        Bd.add_text(text_mesh("GT3 RS", 0.27, 0.35, 0.95, 0.007), side(sx, 0.03, 0.38), "black")
    ob = Bd.finish()
    out = {"branding": tri_count(ob)}
    for key, pos in wheels.POS.items():
        S = wheels.SPEC[key[0]]
        sx = 1 if key[1] == "r" else -1
        a_hub = S["ah"] - S["hub"]
        W = Brand("branding_wheel_" + key)
        crest_quad(W, (sx * (a_hub + 0.0145), 0, 0), (0, sx, 0), (0, 0, 1), (sx, 0, 0), 0.044, 0.055, 0.0008)
        wo = W.finish()
        wo.location = pos
        out[wo.name] = tri_count(wo)
    return out


def uv_all():
    carbon_texture()
    for name in ("body", "body_aero", "wing_main", "wing_flap", "interior", "steering_wheel"):
        ob = bpy.data.objects.get(name)
        if ob is not None:
            box_uv(ob, 0.06, only=("carbon",))
