class_name FurnitureMaterials
extends RefCounted

const DIR := "res://scripts/world/furniture/"
const GRIME := FurnitureCatalog.HD_DIR + "/textures/world_grime_mask.png"
const LAMP_DAY := 0.0
const LAMP_NIGHT := 14.0

static var _materials := {}
static var _by_name := {}
static var _lamp: ShaderMaterial
static var _fixed := {}


static func shader(file: String) -> Shader:
	return Graphics.shader(DIR + file)


static func apply_graphics() -> void:
	for m: ShaderMaterial in _materials.values():
		m.shader = shader(m.get_meta("gfx_shader"))


static func fix_mesh(mesh: Mesh) -> void:
	if mesh == null or _fixed.has(mesh.get_instance_id()):
		return
	_fixed[mesh.get_instance_id()] = true
	for i in mesh.get_surface_count():
		var src := mesh.surface_get_material(i)
		if src is StandardMaterial3D:
			mesh.surface_set_material(i, material_for(src as StandardMaterial3D))


static func material_for(src: StandardMaterial3D) -> Material:
	var key := src.resource_name
	if _by_name.has(key):
		return _by_name[key]
	var m := ShaderMaterial.new()
	var file := "furniture.gdshader"
	match key:
		"env_fence":
			file = "furniture_fence.gdshader"
		"env_grass":
			file = "furniture_cutout.gdshader"
		"env_flag":
			file = "furniture_flag.gdshader"
	m.shader = shader(file)
	m.set_meta("gfx_shader", file)
	_materials[m.get_instance_id()] = m
	_copy_textures(src, m)
	match key:
		"env_barriers":
			m.set_shader_parameter("grime_strength", 0.32)
		"env_buildings":
			m.set_shader_parameter("grime_strength", 0.22)
		"env_signage":
			m.set_shader_parameter("grime_strength", 0.12)
		"env_emissive":
			m.set_shader_parameter("emission_color", Color(1, 1, 1))
			m.set_shader_parameter("emission_energy", 1.6)
		"env_fence":
			m.set_shader_parameter("use_normal", 0.0)
			m.set_shader_parameter("vertex_ao", 0.6)
		"env_grass":
			m.set_shader_parameter("use_normal", 0.0)
			m.set_shader_parameter("alpha_cut", src.alpha_scissor_threshold)
			m.set_shader_parameter("tint", Color(0.78, 0.8, 0.7))
		"env_flag":
			m.set_shader_parameter("use_orm", 0.0)
		"lamp_lens", "start_light":
			m.set_shader_parameter("emission_tex", src.albedo_texture)
			m.set_shader_parameter("emission_color", Color(1.0, 0.93, 0.8))
			m.set_shader_parameter("emission_energy", LAMP_DAY)
	if ResourceLoader.exists(GRIME):
		m.set_shader_parameter("grime_tex", load(GRIME))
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


static func set_lamps(on: bool) -> void:
	var m: ShaderMaterial = _by_name.get("lamp_lens")
	if m != null:
		m.set_shader_parameter("emission_energy", LAMP_NIGHT if on else LAMP_DAY)
