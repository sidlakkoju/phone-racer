import bpy, bmesh, math
import numpy as np
from mathutils import Vector

ROOT = "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs"


def pchip(xs, ys):
    xs = np.asarray(xs, float)
    ys = np.asarray(ys, float)
    order = np.argsort(xs)
    xs = xs[order]
    ys = ys[order]
    h = np.diff(xs)
    d = np.diff(ys) / h
    n = len(xs)
    m = np.zeros(n)
    m[0] = d[0]
    m[-1] = d[-1]
    for i in range(1, n - 1):
        if d[i - 1] * d[i] <= 0:
            m[i] = 0.0
        else:
            w1 = 2 * h[i] + h[i - 1]
            w2 = h[i] + 2 * h[i - 1]
            m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])

    def f(x):
        x = float(min(max(x, xs[0]), xs[-1]))
        i = int(np.searchsorted(xs, x) - 1)
        i = min(max(i, 0), n - 2)
        t = (x - xs[i]) / h[i]
        h00 = 2 * t**3 - 3 * t**2 + 1
        h10 = t**3 - 2 * t**2 + t
        h01 = -2 * t**3 + 3 * t**2
        h11 = t**3 - t**2
        return float(h00 * ys[i] + h10 * h[i] * m[i] + h01 * ys[i + 1] + h11 * h[i] * m[i + 1])

    return f


def curve(pairs):
    return pchip([p[0] for p in pairs], [p[1] for p in pairs])


def get_collection(name):
    c = bpy.data.collections.get(name)
    if c is None:
        c = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(c)
    return c


def remove_object(name):
    o = bpy.data.objects.get(name)
    if o is not None:
        me = o.data
        bpy.data.objects.remove(o, do_unlink=True)
        if me is not None and me.users == 0 and isinstance(me, bpy.types.Mesh):
            bpy.data.meshes.remove(me)


def new_object(name, verts, faces, collection="car", edges=()):
    remove_object(name)
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], list(edges), [tuple(f) for f in faces])
    me.update()
    ob = bpy.data.objects.new(name, me)
    get_collection(collection).objects.link(ob)
    return ob


def object_from_bmesh(name, bm, collection="car"):
    remove_object(name)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    me.update()
    ob = bpy.data.objects.new(name, me)
    get_collection(collection).objects.link(ob)
    return ob


def grid_faces(ni, nj, wrap_j=False, flip=False):
    faces = []
    for i in range(ni - 1):
        for j in range(nj - 1 if not wrap_j else nj):
            a = i * nj + j
            b = i * nj + (j + 1) % nj
            c = (i + 1) * nj + (j + 1) % nj
            d = (i + 1) * nj + j
            faces.append((a, d, c, b) if flip else (a, b, c, d))
    return faces


def shade_smooth(ob, smooth=True):
    for p in ob.data.polygons:
        p.use_smooth = smooth


def eval_mesh_copy(ob):
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    oe = ob.evaluated_get(dg)
    return bpy.data.meshes.new_from_object(oe, depsgraph=dg)


def tri_count(ob):
    dg = bpy.context.evaluated_depsgraph_get()
    oe = ob.evaluated_get(dg)
    me = oe.to_mesh()
    n = sum(len(p.vertices) - 2 for p in me.polygons)
    oe.to_mesh_clear()
    return n


def mat(name):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
        m.use_nodes = True
    return m


def set_mat(ob, name):
    ob.data.materials.clear()
    ob.data.materials.append(mat(name))


def save():
    bpy.ops.wm.save_as_mainfile(filepath=ROOT + "/gt3rs.blend")
