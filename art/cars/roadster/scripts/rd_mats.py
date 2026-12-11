import bpy

SPEC = {
    "copv": dict(rough=.285, metal=.24, coat=.52, coat_rough=.22),
    "wheel_hub": dict(color=(.080,.082,.094), metal=.81, rough=.31),
    "rim_disc": dict(color=(.74,.735,.72), metal=.28, rough=.33, coat=.48, coat_rough=.16),
    "tyre_wall": dict(metal=0, rough=.71),
    "paint": dict(color=(0.90, 0.90, 0.885), rough=0.40, metal=0.0, coat=0.30, coat_rough=0.28),
    # Gold Glazed glass: heavily tinted, with the copper coating that gives a gold sheen. From outside the
    # cabin is only just visible; the windscreen is lighter so the driver can see out
    # The tint is carried by the reflection, not the surface colour: a mostly metallic copper base has almost
    # no diffuse part, so sunlight cannot light it up as an orange haze, and what it mirrors comes back gold
    "glass": dict(color=(0.125, 0.068, 0.030), rough=0.05, metal=0.92, alpha=0.94, coat=0.7, coat_rough=0.02, view=(0.10, 0.06, 0.035)),
    "glass_ws": dict(color=(0.11, 0.062, 0.030), rough=0.04, metal=0.88, alpha=0.76, coat=0.7, coat_rough=0.02, view=(0.10, 0.06, 0.035)),
    "screen": dict(color=(0.010, 0.010, 0.012), rough=0.08, metal=0.0, emit=(0.0, 0.0, 0.0), estr=0.0, coat=0.5, coat_rough=0.05),
    "pillar_suede": dict(color=(0.036, 0.036, 0.039), rough=0.97, metal=0.0),
    "headliner": dict(color=(0.046, 0.046, 0.050), rough=1.0, metal=0.0),
    "glass_dark": dict(color=(0.012, 0.010, 0.010), rough=0.06, metal=0.0, coat=0.5, coat_rough=0.05),
    "carbon": dict(rough=0.46, metal=0.2, coat=0.3, coat_rough=0.15),
    "gloss_black": dict(color=(0.010, 0.010, 0.012), rough=0.10, metal=0.0, coat=0.6, coat_rough=0.05),
    "trim_black": dict(color=(0.018, 0.018, 0.020), rough=0.6, metal=0.0),
    "light_marker": dict(color=(0.22, 0.006, 0.003), rough=0.21, metal=0.42, emit=(0.60, 0.014, 0.002), estr=0.14, coat=0.5, coat_rough=0.05),
    "light_tail": dict(color=(0.30, 0.0, 0.0), rough=0.15, metal=0.0, emit=(1.0, 0.03, 0.015), estr=4.0),
    "lens": dict(color=(0.85, 0.87, 0.90), rough=0.05, metal=0.0, emit=(1.0, 1.0, 1.0), estr=1.2),
    "silver_dark": dict(color=(0.26, 0.27, 0.29), rough=0.34, metal=1.0),
    "titanium": dict(color=(0.70, 0.56, 0.36), rough=0.28, metal=1.0),
    "plate": dict(color=(0.78, 0.78, 0.77), rough=0.4, metal=0.0),
    "wheel_frame": dict(color=(0.70, 0.71, 0.73), rough=0.42, metal=0.85),
    "wheel_gold": dict(color=(0.67, 0.39, 0.17), rough=0.25, metal=1.0),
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
    # the glass panels carry a few slivers of paint at their corners. The game hides the glass in the
    # cockpit view only if every surface of the object is transparent, so they must not stay paint
    for p in o.data.polygons:
        if p.material_index not in (wi, gi):
            p.material_index = gi
    for p in o.data.polygons:
        if p.material_index == gi and p.center.y > RL.Y_ROOF_F and abs(p.normal.x) < 0.6:
            p.material_index = wi


def apply():
    split_windshield()
    bpy.data.materials["sunshade"].use_backface_culling = True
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
