class_name FurnitureMaterials
extends RefCounted

const RUNOFF := ["furniture.gdshader", "furniture_structure.gdshader", "furniture_fence.gdshader", "furniture_truck.gdshader"]
const DIR := "res://scripts/world/furniture/"

const WINDOW_DAY := 0.45
const WINDOW_NIGHT := 5.0

static var _window_gain := WINDOW_DAY
static var _window_night := 0.0
static var _materials := {}
static var _by_name := {}
const LENS_SHARE := 0.5

static var _lamp: ShaderMaterial
static var _panel: ShaderMaterial
static var _panel_scale := 1.0
static var _lamp_energy := 0.0
static var _fixed := {}
static var _wet := false


static func shader(file: String) -> Shader:
	if Graphics.realistic() and file in RUNOFF:
		return Graphics.shader(DIR + file, false, "RAIN_RUNOFF")
	var flag_time := file == "furniture_flag.gdshader" and not Graphics.mobile()
	return Graphics.shader(DIR + file, false, "FLAG_TIME" if flag_time else "")


static func set_wet(value: bool) -> void:
	_wet = value
	for m: ShaderMaterial in _materials.values():
		_runoff(m)


static func _runoff(m: ShaderMaterial) -> void:
	if m.get_meta("gfx_shader") in RUNOFF and Graphics.realistic():
		m.set_shader_parameter("wet", _wet)
		m.set_shader_parameter("runoff", preload("res://env/surfaces/noise.webp"))


static func apply_graphics() -> void:
	for m: ShaderMaterial in _materials.values():
		m.shader = shader(m.get_meta("gfx_shader"))
		_runoff(m)


static func fix_mesh(mesh: Mesh, kit := "") -> void:
	if mesh == null or _fixed.has(mesh.get_instance_id()):
		return
	_fixed[mesh.get_instance_id()] = true
	for i in mesh.get_surface_count():
		var src := mesh.surface_get_material(i)
		if src is StandardMaterial3D:
			mesh.surface_set_material(i, material_for(src as StandardMaterial3D, kit))


static func material_for(src: StandardMaterial3D, kit := "") -> Material:
	var key := src.resource_name
	# Only the structure kit uses these variants of the shared atlases.
	if key == "env_barriers" and kit != "" and not kit.begins_with("concrete_barrier"):
		key = "env_struct_precast"
	if key == "env_structures" and kit == "portal_box":
		key = "env_struct_vent"
	if _by_name.has(key):
		return _by_name[key]
	var m := ShaderMaterial.new()
	var file := "furniture.gdshader"
	match key:
		"env_struct_concrete", "env_struct_concrete_in", "env_struct_precast", "env_structures_in", "env_struct_vent":
			file = "furniture_structure.gdshader"
			m.set_shader_parameter("weather_noise", preload("res://env/surfaces/noise.webp"))
			m.set_shader_parameter("precast", key == "env_struct_precast")
			m.set_shader_parameter("lining", key == "env_structures_in")
			m.set_shader_parameter("vent", key == "env_struct_vent")
		"env_fence", "env_contact":
			file = "furniture_fence.gdshader"
		"env_grass":
			file = "furniture_cutout.gdshader"
		"env_flag":
			file = "furniture_flag.gdshader"
		"env_glass", "env_glass_room", "env_glass_rail":
			file = "furniture_glass.gdshader"
		"env_transporter_glass":
			file = "furniture_truck_glass.gdshader"
		"env_transporter":
			file = "furniture_truck.gdshader"
	m.shader = shader(file)
	m.set_meta("gfx_shader", file)
	_runoff(m)
	_materials[m.get_instance_id()] = m
	_copy_textures(src, m)
	match key:
		"env_glass", "env_glass_room":
			m.set_shader_parameter("interior_gain", _window_gain)
			m.set_shader_parameter("window_night", _window_night)
			if key == "env_glass_room":
				m.set_shader_parameter("room_boost", 2.6)
				m.set_shader_parameter("always_lit", 1.0)
		"env_glass_rail":
			m.set_shader_parameter("glass_f0", Vector3(0.16, 0.19, 0.2))
			m.set_shader_parameter("room_boost", 0.0)
			m.set_shader_parameter("pane_warp", 0.01)
		"env_struct_concrete", "env_struct_precast", "env_struct_vent", "env_struct_stone", "env_struct_brick", "env_structures", "env_struct_concrete_in", "env_struct_brick_in", "env_structures_in":
			# Structure pieces hang below their origin, so the ground-contact darkening
			# would tint all of them; their baked vertex colours carry the shading.
			m.set_shader_parameter("base_dark", 0.0)
			# Steel bearing plates share the pier's instance data. Its ground
			# and cap elevations are not offsets for trimming barrier joints.
			m.set_shader_parameter("joint_trim", false)
			if key.ends_with("_in"):
				# Tunnel linings: lit by their own lamps, not by the floodlights overhead.
				m.set_shader_parameter("flood_gain", 0.0)
		"start_gantry_screen":
			m.set_shader_parameter("tint", src.albedo_color)
			m.set_shader_parameter("roughness_scale", 0.3)
		"env_emissive":
			m.set_shader_parameter("emission_color", Color(1, 1, 1))
			m.set_shader_parameter("emission_energy", lerpf(1.6, 3.4, _window_night))
		"env_fence":
			m.set_shader_parameter("use_normal", 0.0)
			m.set_shader_parameter("vertex_ao", 0.6)
		"env_contact":
			m.set_shader_parameter("use_normal", 0.0)
			m.set_shader_parameter("use_orm", 0.0)
			m.set_shader_parameter("vertex_ao", 0.0)
			m.render_priority = -1
		"env_grass":
			m.set_shader_parameter("use_normal", 0.0)
			m.set_shader_parameter("alpha_cut", src.alpha_scissor_threshold)
			m.set_shader_parameter("tint", Color(0.78, 0.8, 0.7))
		"env_flag":
			m.set_shader_parameter("use_orm", 0.0)
		"lamp_lens", "start_light":
			m.set_shader_parameter("emission_tex", src.albedo_texture)
			m.set_shader_parameter("emission_color", Color(0.94, 0.96, 1.0))
			m.set_shader_parameter("emission_energy", _lamp_energy)
			m.set_shader_parameter("emission_facing", 1.0)
	m.resource_name = key
	_by_name[key] = m
	return m


static func _copy_textures(src: StandardMaterial3D, m: ShaderMaterial) -> void:
	if src.albedo_texture != null:
		m.set_shader_parameter("albedo_tex", src.albedo_texture)
	if src.roughness_texture != null:
		m.set_shader_parameter("orm_tex", src.roughness_texture)
	else:
		m.set_shader_parameter("use_orm", 0.0)
	if src.normal_enabled and src.normal_texture != null:
		m.set_shader_parameter("normal_tex", src.normal_texture)
	else:
		m.set_shader_parameter("use_normal", 0.0)
	if src.emission_enabled and src.emission_texture != null:
		m.set_shader_parameter("emission_tex", src.emission_texture)


static func lamp_material(src: Material) -> ShaderMaterial:
	if _lamp != null:
		return _lamp
	_lamp = ShaderMaterial.new()
	_lamp.shader = shader("furniture_lamp.gdshader")
	_lamp.set_meta("gfx_shader", "furniture_lamp.gdshader")
	_materials[_lamp.get_instance_id()] = _lamp
	var base := src as ShaderMaterial
	if base != null:
		for p in ["albedo_tex", "orm_tex"]:
			_lamp.set_shader_parameter(p, base.get_shader_parameter(p))
	elif src is StandardMaterial3D:
		_copy_textures(src as StandardMaterial3D, _lamp)
	_lamp.set_shader_parameter("use_normal", 0.0)
	_lamp.set_shader_parameter("roughness_scale", 0.4)
	return _lamp


static func set_windows(lamp_energy: float) -> void:
	_window_gain = lerpf(WINDOW_DAY, WINDOW_NIGHT, clampf(lamp_energy / 70.0, 0.0, 1.0))
	_window_night = clampf((lamp_energy - 14.0) / 56.0, 0.0, 1.0)
	for key in ["env_glass", "env_glass_room"]:
		var m: ShaderMaterial = _by_name.get(key)
		if m != null:
			m.set_shader_parameter("interior_gain", _window_gain)
			m.set_shader_parameter("window_night", _window_night)
	var em: ShaderMaterial = _by_name.get("env_emissive")
	if em != null:
		em.set_shader_parameter("emission_energy", lerpf(1.6, 3.4, _window_night))


static func set_lamps(energy: float, panel_scale: float) -> void:
	var m: ShaderMaterial = _by_name.get("lamp_lens")
	if m != null:
		m.set_shader_parameter("emission_energy", energy * LENS_SHARE)
	_lamp_energy = energy * LENS_SHARE
	if _panel != null:
		_panel.set_shader_parameter("panel_scale", panel_scale)
	_panel_scale = panel_scale


static func panel_material(mesh: Mesh) -> ShaderMaterial:
	if _panel != null:
		return _panel
	_panel = ShaderMaterial.new()
	_panel.shader = shader("furniture_led.gdshader")
	_panel.set_meta("gfx_shader", "furniture_led.gdshader")
	_materials[_panel.get_instance_id()] = _panel
	var uv: PackedVector2Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	var lo := Vector2(INF, INF)
	var hi := -lo
	for u in uv:
		lo = lo.min(u)
		hi = hi.max(u)
	_panel.set_shader_parameter("led_rect", Vector4(lo.x, lo.y, maxf(hi.x - lo.x, 0.0001), maxf(hi.y - lo.y, 0.0001)))
	_panel.set_shader_parameter("use_normal", 0.0)
	_panel.set_shader_parameter("use_orm", 0.0)
	_panel.set_shader_parameter("panel_scale", _panel_scale)
	return _panel
