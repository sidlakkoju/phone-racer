import os
import numpy as np
import bpy
import imgtool as T, cam as C, trim, bodygen as BG, overlay as OV

ROOT = C.ROOT
ATLAS = ROOT + "/textures/decals_atlas.png"
N = 2048
DECAL_PX = (1606, 1358, 2446, 1474)
DECAL_ROWS = (700, 700 + 283)
SW = {"black": (0.325, 0.925), "silver": (0.425, 0.925), "red": (0.525, 0.925), "white": (0.625, 0.925)}
CREST_UV = (0.0, 0.6875, 0.25, 1.0)


def load_rgba(path):
    import OpenImageIO as oiio
    b = oiio.ImageBuf(path)
    return np.asarray(b.get_pixels(oiio.FLOAT)).copy()


def cut_door_script(A):
    """Cuts the door script out of the side photo into its rows of the atlas."""
    ph = OV.photo("side")
    x0, y0, x1, y1 = DECAL_PX
    c = ph[y0:y1, x0:x1]
    r, g, b = c[..., 0], c[..., 1], c[..., 2]
    red = np.clip((r - 1.35 * np.maximum(g, b)) / np.maximum(r, 1e-3) * 4.0, 0, 1)
    red = np.clip((red - 0.25) / 0.5, 0, 1)
    h = DECAL_ROWS[1] - DECAL_ROWS[0]
    al = T.resize(np.repeat(red[:, :, None], 3, axis=2).astype(np.float32), N, h)[..., 0]
    A[DECAL_ROWS[0]:DECAL_ROWS[1], :, :] = 0
    A[DECAL_ROWS[0]:DECAL_ROWS[1], :, 0] = 0.62
    A[DECAL_ROWS[0]:DECAL_ROWS[1], :, 1] = 0.03
    A[DECAL_ROWS[0]:DECAL_ROWS[1], :, 2] = 0.03
    A[DECAL_ROWS[0]:DECAL_ROWS[1], :, 3] = al
    T.save(ATLAS, A)


def build_atlas():
    A = load_rgba(ATLAS)
    if A.shape[2] == 3:
        A = np.concatenate([A, np.ones(A.shape[:2] + (1,), np.float32)], axis=2)
    if os.path.exists(OV.PHOTOS["side"]):
        cut_door_script(A)
    elif np.ptp(A[DECAL_ROWS[0]:DECAL_ROWS[1], :, 3]) < 0.5:
        raise FileNotFoundError("%s has no door script, and cutting it again needs the side photo %s" % (ATLAS, OV.PHOTOS["side"]))
    else:
        print("No side photo: keeping the door script already in decals_atlas.png")
    img = bpy.data.images.get("decals_atlas")
    if img is None:
        img = bpy.data.images.load(ATLAS); img.name = "decals_atlas"
    else:
        img.filepath = ATLAS; img.reload()
    m = bpy.data.materials.get("decals") or bpy.data.materials.new("decals")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = next((n for n in nt.nodes if n.type == "TEX_IMAGE"), None) or nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    try:
        m.surface_render_method = "BLENDED"
    except Exception:
        pass
    return img


class Brand:
    def __init__(self):
        self.V = []; self.F = []; self.UV = []

    def quad_grid(self, P, UV):
        P = np.asarray(P, float); UV = np.asarray(UV, float)
        nu, nv = P.shape[:2]
        base = len(self.V)
        self.V += [tuple(p) for p in P.reshape(-1, 3)]
        uvf = UV.reshape(-1, 2)
        for i in range(nu - 1):
            for j in range(nv - 1):
                ids = [i * nv + j, (i + 1) * nv + j, (i + 1) * nv + j + 1, i * nv + j + 1]
                self.F.append([base + k for k in ids]); self.UV.append([tuple(uvf[k]) for k in ids])

    def text(self, body, size, place, color, shear=0.0, spacing=1.0, flip=False):
        cu = bpy.data.curves.new("_txt", "FONT")
        cu.body = body; cu.size = size; cu.shear = shear; cu.space_character = spacing
        cu.align_x = "CENTER"; cu.align_y = "CENTER"; cu.resolution_u = 2
        ob = bpy.data.objects.new("_txt", cu)
        bpy.context.scene.collection.objects.link(ob)
        dg = bpy.context.evaluated_depsgraph_get(); dg.update()
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
        bpy.data.objects.remove(ob); bpy.data.curves.remove(cu)
        base = len(self.V)
        pts = [place(v.co.x, v.co.y) for v in me.vertices]
        if any(p is None for p in pts):
            bpy.data.meshes.remove(me); return False
        self.V += [tuple(p) for p in pts]
        for poly in me.polygons:
            ids = list(poly.vertices)
            if flip:
                ids = ids[::-1]
            self.F.append([base + k for k in ids]); self.UV.append([SW[color]] * len(ids))
        bpy.data.meshes.remove(me)
        return True

    def finish(self, name):
        me = bpy.data.meshes.new(name)
        me.from_pydata(self.V, [], self.F)
        me.update()
        uv = me.uv_layers.new(name="UVMap")
        k = 0
        for poly, uvs in zip(me.polygons, self.UV):
            for li, t in zip(poly.loop_indices, uvs):
                uv.data[li].uv = t
        me.materials.append(bpy.data.materials["decals"])
        ob = bpy.data.objects.get(name)
        if ob is None:
            ob = bpy.data.objects.new(name, me); BG.B.collection("car").objects.link(ob)
        else:
            old = ob.data; ob.data = me
            if old.users == 0:
                bpy.data.meshes.remove(old)
        return ob


def build():
    import parts2
    build_atlas()
    H = BG.build.last
    S = parts2.Surf(H)
    Bd = Brand()
    x0, y0, x1, y1 = DECAL_PX
    nu, nv = 28, 5
    us = np.linspace(0, 1, nu); vs = np.linspace(0, 1, nv)
    px = np.array([[(x0 + (x1 - x0) * u, y0 + (y1 - y0) * v) for v in vs] for u in us]).reshape(-1, 2)
    prm, hit = trim.photo_to_param("side", px, H["G"], -1)
    P = []
    for q in prm:
        p, n = S._interp(q)
        P.append(p + n * 0.0022)
    P = np.array(P) * np.array([-1, 1, 1])
    P = P.reshape(nu, nv, 3)
    v_top = 1 - DECAL_ROWS[0] / N; v_bot = 1 - DECAL_ROWS[1] / N
    UV = np.array([[(u, v_top + (v_bot - v_top) * v) for v in vs] for u in us])
    Bd.quad_grid(P, UV)
    Pr = P[::-1] * np.array([-1, 1, 1])
    Bd.quad_grid(Pr, UV)
    p, n = S.photo("front", (1605.5, 1338), 1)
    if p is not None:
        p = p * np.array([0, 1, 1]); n = n * np.array([0, 1, 1]); n /= np.linalg.norm(n)
        ux = np.array([1.0, 0, 0]); uy = np.cross(n, ux); uy /= np.linalg.norm(uy)
        if uy[1] > 0:
            uy = -uy
        w, h = 0.058, 0.0725
        c = p + n * 0.002
        u0, v0, u1, v1 = CREST_UV
        quad = np.array([[c + ux * w / 2 + uy * h / 2, c + ux * w / 2 - uy * h / 2], [c - ux * w / 2 + uy * h / 2, c - ux * w / 2 - uy * h / 2]])
        Bd.quad_grid(quad, np.array([[(u0, v0), (u0, v1)], [(u1, v0), (u1, v1)]]))

    def rear_place(zc, sx=1.0):
        def place(u, v):
            p, n = S.xz(u * sx, zc + v, -3.0)
            if p is None:
                return None
            return p + np.array([0, -0.004, 0])
        return place
    pb, nb = S.photo("rear", (1587, 1010), -1)
    zl = float(pb[2]) if pb is not None else 0.70
    Bd.text("PORSCHE", 0.030, rear_place(zl, 2.1), "black", spacing=2.4, flip=True)
    pg, ng = S.photo("rear", (1587, 1070), -1)
    zg = float(pg[2]) if pg is not None else 0.62
    Bd.text("GT3 RS", 0.034, rear_place(zg), "red", shear=0.3, spacing=1.0, flip=True)
    ob = Bd.finish("branding")
    return ob
