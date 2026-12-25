import bpy
from mathutils import Vector
from rd_common import coll


def empty(name, loc, yaxis=None):
    e = bpy.data.objects.get(name)
    if e:
        bpy.data.objects.remove(e, do_unlink=True)
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = 0.15
    e.empty_display_type = "ARROWS"
    coll("car").objects.link(e)
    e.location = loc
    if yaxis is not None:
        y = Vector(yaxis).normalized()
        e.rotation_euler = y.to_track_quat("Y", "Z").to_euler()
    return e


def parent(o, p):
    bpy.context.view_layer.update()
    o.parent = p
    o.matrix_parent_inverse = p.matrix_world.inverted()
