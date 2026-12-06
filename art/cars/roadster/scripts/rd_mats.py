import bpy

SPEC = {
    "paint": dict(color=(0.90, 0.90, 0.885), rough=0.40, metal=0.0, coat=0.30, coat_rough=0.28),
    # Gold Glazed glass: a copper coating like a spacesuit visor. Warm see-through tint with a gold sheen
    "glass": dict(color=(0.27, 0.15, 0.075), rough=0.04, metal=0.35, alpha=0.58, coat=0.7, coat_rough=0.02, view=(0.26, 0.15, 0.085)),
    "glass_ws": dict(color=(0.26, 0.15, 0.08), rough=0.03, metal=0.25, alpha=0.40, coat=0.7, coat_rough=0.02, view=(0.26, 0.15, 0.085)),
    "glass_dark": dict(color=(0.012, 0.010, 0.010), rough=0.06, metal=0.0, coat=0.5, coat_rough=0.05),
    "carbon": dict(rough=0.46, metal=0.2, coat=0.3, coat_rough=0.15),
    "gloss_black": dict(color=(0.010, 0.010, 0.012), rough=0.10, metal=0.0, coat=0.6, coat_rough=0.05),
    "trim_black": dict(color=(0.018, 0.018, 0.020), rough=0.6, metal=0.0),
    "light_marker": dict(color=(0.30, 0.07, 0.015), rough=0.15, metal=0.0, emit=(1.0, 0.28, 0.04), estr=0.35, coat=0.5, coat_rough=0.05),
    "light_tail": dict(color=(0.30, 0.0, 0.0), rough=0.15, metal=0.0, emit=(1.0, 0.03, 0.015), estr=4.0),
    "lens": dict(color=(0.85, 0.87, 0.90), rough=0.05, metal=0.0, emit=(1.0, 1.0, 1.0), estr=1.2),
    "silver_dark": dict(color=(0.26, 0.27, 0.29), rough=0.34, metal=1.0),
    "titanium": dict(color=(0.70, 0.56, 0.36), rough=0.28, metal=1.0),
    "plate": dict(color=(0.78, 0.78, 0.77), rough=0.4, metal=0.0),
    "wheel_frame": dict(color=(0.42, 0.43, 0.45), rough=0.22, metal=1.0),
    "wheel_gold": dict(color=(0.80, 0.58, 0.30), rough=0.25, metal=1.0),
}


def split_windshield():
    import rd_lines as RL
    o = bpy.data.objects.get("glass")
    g = bpy.data.materials.get("glass")
    if o is None or g is None:
        return
    w = bpy.data.materials.get("glass_ws")
    if w is None:
        w = g.copy()
        w.name = "glass_ws"
    names = [m.name for m in o.data.materials]
    if "glass_ws" not in names:
        o.data.materials.append(w)
        names.append("glass_ws")
    wi, gi = names.index("glass_ws"), names.index("glass")
    for p in o.data.polygons:
        if p.material_index == gi and p.center.y > RL.Y_ROOF_F and abs(p.normal.x) < 0.6:
            p.material_index = wi


def apply():
    split_windshield()
    for name, p in SPEC.items():
        m = bpy.data.materials.get(name)
        if m is None or not m.use_nodes:
            continue
        b = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if b is None:
            continue
        if "color" in p and not b.inputs["Base Color"].is_linked:
            b.inputs["Base Color"].default_value = (*p["color"], 1)
        if "rough" in p:
            b.inputs["Roughness"].default_value = p["rough"]
        if "metal" in p:
            b.inputs["Metallic"].default_value = p["metal"]
        if "coat" in p:
            b.inputs["Coat Weight"].default_value = p["coat"]
            b.inputs["Coat Roughness"].default_value = p.get("coat_rough", 0.1)
        if "emit" in p:
            b.inputs["Emission Color"].default_value = (*p["emit"], 1)
            b.inputs["Emission Strength"].default_value = p["estr"]
        if "alpha" in p:
            b.inputs["Alpha"].default_value = p["alpha"]
            m.surface_render_method = "BLENDED"
            m.use_backface_culling = False
        c = p.get("view", p.get("color"))
        if c:
            m.diffuse_color = (*c, 1.0)
