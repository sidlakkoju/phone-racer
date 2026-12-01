import bpy, sys, os, json
import numpy as np
sys.path.insert(0, "/Users/siddharthlakkoju/Documents/Code/phone-racer/art/cars/gt3rs/hd/scripts")
import hdlib as H
argv = sys.argv[sys.argv.index("--") + 1:]
blend, outdir, spec = argv[0], argv[1], json.loads(argv[2])
bpy.ops.wm.open_mainfile(filepath=blend)
os.makedirs(outdir, exist_ok=True)
H.studio()
for s in spec:
    hide = s.get("hide", [])
    only = s.get("only")
    for o in H.meshes():
        h = any(k in o.name for k in hide)
        if only is not None:
            h = h or not any(k in o.name for k in only)
        o.hide_render = h
    for key, col in s.get("color", {}).items():
        m = bpy.data.materials.new("dbg_" + key)
        m.use_nodes = True
        nt = m.node_tree
        nt.nodes.clear()
        e = nt.nodes.new("ShaderNodeEmission"); o_ = nt.nodes.new("ShaderNodeOutputMaterial")
        e.inputs["Color"].default_value = (*col, 1)
        nt.links.new(e.outputs[0], o_.inputs[0])
        for o in H.meshes():
            if key in o.name:
                o.data.materials.clear(); o.data.materials.append(m)
    cam = H.cam_free("cam_look", s["eye"], s["at"], s.get("lens", 50))
    if s.get("ortho"):
        cam.data.type = "ORTHO"; cam.data.ortho_scale = s["ortho"]
    else:
        cam.data.type = "PERSP"
    H.render("%s/%s.png" % (outdir, s["name"]), cam, s.get("w", 1600), s.get("h", 1000))
