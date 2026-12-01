import bpy, sys, importlib
import common


def L(name):
    if name in sys.modules:
        return importlib.reload(sys.modules[name])
    return importlib.import_module(name)


def rebuild(wheels=False, interior=False):
    L("common")
    M = L("mats")
    M.basic()
    body = L("body")
    r = body.build()
    L("features")
    B = L("build")
    r.update(B.build())
    P = L("parts")
    r.update(P.build_all())
    if interior:
        I = L("interior")
        r.update(I.build_all())
    if interior:
        Bq = L("branding")
        r.update(Bq.build_all())
        Bq.uv_all()
    if wheels:
        W = L("wheels")
        W.build()
    for me in list(bpy.data.meshes):
        if me.users == 0:
            bpy.data.meshes.remove(me)
    common.save()
    return r


def views(path, names=("ref_vl", "ref_hl"), cols=2, tile=(1000, 700)):
    S = L("studio")
    return S.sheet(common.ROOT + "/reviews/" + path, names=names, cols=cols, tile=tile)


GROUPS = {"body": ["body", "body_under", "body_aero", "glass", "wing_main", "wing_flap", "light_head", "light_tail", "light_brake",
                   "light_reverse", "branding", "branding_wheel_fl", "branding_wheel_fr", "branding_wheel_rl", "branding_wheel_rr"],
          "interior": ["interior", "steering_wheel"],
          "wheel_f": ["wheel_fl", "disc_fl", "caliper_fl"], "wheel_r": ["wheel_rl", "disc_rl", "caliper_rl"]}


def validate():
    import bmesh
    out = {"groups": {}, "objects": {}, "materials": set()}
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    for g, names in GROUPS.items():
        out["groups"][g] = sum(common.tri_count(bpy.data.objects[n]) for n in names if bpy.data.objects.get(n))
    total = 0
    for ob in bpy.data.collections["car"].objects:
        if ob.type != "MESH":
            continue
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), depsgraph=dg)
        bm = bmesh.new()
        bm.from_mesh(me)
        nm = sum(1 for e in bm.edges if len(e.link_faces) > 2)
        bd = sum(1 for e in bm.edges if len(e.link_faces) == 1)
        tris = sum(len(f.verts) - 2 for f in bm.faces)
        total += tris
        out["objects"][ob.name] = (tris, bd, nm)
        bm.free()
        bpy.data.meshes.remove(me)
        for m in ob.data.materials:
            out["materials"].add(m.name)
    out["materials"] = sorted(out["materials"])
    out["total"] = total
    return out


def final_renders(gate="gate7"):
    S = L("studio")
    M = L("mats")
    sc = bpy.context.scene
    sc.eevee.taa_render_samples = 64
    paths = []
    for c in ("guards_red", "python_green", "shark_blue", "gt_silver"):
        M.paint(c)
        paths += S.render(gate, names=("hero_f", "hero_r"), suffix="_" + c)
    paths += S.render(gate, names=("side", "front", "rear", "top", "34f", "34r", "cockpit", "seat", "int_top", "wheel_f", "wheel_r"))
    return paths
