import json, math, os
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CAMS = ROOT + "/blueprint/cameras.json"


def rot_from_euler(yaw, pitch, roll):
    cy, sy = math.cos(yaw), math.sin(yaw)
    cp, sp = math.cos(pitch), math.sin(pitch)
    cr, sr = math.cos(roll), math.sin(roll)
    Rz = np.array([[cy, -sy, 0], [sy, cy, 0], [0, 0, 1]])
    Rx = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]])
    Ry = np.array([[cr, 0, sr], [0, 1, 0], [-sr, 0, cr]])
    return Rz @ Rx @ Ry


class Cam:
    def __init__(self, pos, yaw, pitch, roll, f, cx, cy, w, h, name=""):
        self.pos = np.asarray(pos, float)
        self.yaw, self.pitch, self.roll = yaw, pitch, roll
        self.f, self.cx, self.cy, self.w, self.h = f, cx, cy, w, h
        self.name = name

    def R(self):
        return rot_from_euler(self.yaw, self.pitch, self.roll)

    def project(self, P):
        P = np.atleast_2d(np.asarray(P, float))
        R = self.R()
        q = (P - self.pos) @ R
        d = q[:, 1]
        u = self.cx + self.f * q[:, 0] / d
        v = self.cy - self.f * q[:, 2] / d
        return np.c_[u, v], d

    def ray(self, uv):
        uv = np.atleast_2d(np.asarray(uv, float))
        q = np.c_[(uv[:, 0] - self.cx) / self.f, np.ones(len(uv)), -(uv[:, 1] - self.cy) / self.f]
        return q @ self.R().T

    def backproject(self, uv, axis, value):
        dirs = self.ray(uv)
        t = (value - self.pos[axis]) / dirs[:, axis]
        return self.pos + dirs * t[:, None]

    def params(self):
        return [*self.pos, self.yaw, self.pitch, self.roll, self.f, self.cx, self.cy]

    def to_dict(self):
        return dict(pos=list(map(float, self.pos)), yaw=self.yaw, pitch=self.pitch, roll=self.roll, f=self.f, cx=self.cx, cy=self.cy, w=self.w, h=self.h, name=self.name)

    @staticmethod
    def from_dict(d):
        return Cam(d["pos"], d["yaw"], d["pitch"], d["roll"], d["f"], d["cx"], d["cy"], d["w"], d["h"], d.get("name", ""))


def load_cams():
    try:
        return {k: Cam.from_dict(v) for k, v in json.load(open(CAMS)).items()}
    except FileNotFoundError:
        return {}


def save_cam(name, cam):
    try:
        d = json.load(open(CAMS))
    except FileNotFoundError:
        d = {}
    cam.name = name
    d[name] = cam.to_dict()
    json.dump(d, open(CAMS, "w"), indent=1)


def lm(fun, x0, iters=60, lam=1e-3):
    x = np.asarray(x0, float).copy()
    r = fun(x)
    cost = float(r @ r)
    for _ in range(iters):
        J = np.zeros((len(r), len(x)))
        for i in range(len(x)):
            h = 1e-6 * max(1.0, abs(x[i]))
            xp = x.copy(); xp[i] += h
            J[:, i] = (fun(xp) - r) / h
        A = J.T @ J
        g = J.T @ r
        ok = False
        for _ in range(12):
            try:
                dx = np.linalg.solve(A + lam * np.diag(np.diag(A) + 1e-12), -g)
            except np.linalg.LinAlgError:
                lam *= 10; continue
            rn = fun(x + dx)
            cn = float(rn @ rn)
            if cn < cost:
                x, r, cost = x + dx, rn, cn
                lam = max(lam / 3, 1e-9); ok = True
                break
            lam *= 4
        if not ok:
            break
    return x, cost


def to_blender(cam, name):
    import bpy
    from mathutils import Matrix
    cd = bpy.data.cameras.get(name) or bpy.data.cameras.new(name)
    ob = bpy.data.objects.get(name)
    if ob is None:
        ob = bpy.data.objects.new(name, cd)
        col = bpy.data.collections.get("refcams") or bpy.data.collections.new("refcams")
        if col.name not in bpy.context.scene.collection.children:
            bpy.context.scene.collection.children.link(col)
        col.objects.link(ob)
    ob.data = cd
    cd.type = "PERSP"
    cd.sensor_fit = "HORIZONTAL"
    cd.sensor_width = 36.0
    cd.lens = cam.f * 36.0 / cam.w
    cd.shift_x = -(cam.cx - cam.w / 2) / cam.w
    cd.shift_y = (cam.cy - cam.h / 2) / cam.w
    cd.clip_start = 0.1
    cd.clip_end = 200
    R = cam.R()
    M = np.eye(4)
    M[:3, 0] = R[:, 0]
    M[:3, 1] = R[:, 2]
    M[:3, 2] = -R[:, 1]
    M[:3, 3] = cam.pos
    ob.matrix_world = Matrix(M.tolist())
    return ob


def shoot(name, path, transparent=True, fmt="PNG"):
    import bpy
    cam = load_cams()[name]
    ob = to_blender(cam, "ref_" + name)
    sc = bpy.context.scene
    sc.camera = ob
    sc.render.resolution_x, sc.render.resolution_y = cam.w, cam.h
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = transparent
    sc.render.image_settings.file_format = fmt
    sc.render.image_settings.color_mode = "RGBA" if fmt == "PNG" else "RGB"
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    sc.render.film_transparent = False
    sc.render.image_settings.color_mode = "RGB"
