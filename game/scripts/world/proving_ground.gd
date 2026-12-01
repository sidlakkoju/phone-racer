class_name ProvingGround
extends Node3D

const GROUND_SIZE := 4000.0

@export var decorate := true


func _ready() -> void:
	_build_environment()
	_build_ground()
	if decorate:
		_build_speed_poles()
		_build_slalom()
		_build_ramps()
		_build_rumble_strips()
		_build_skidpad_markers()


func _build_environment() -> void:
	var sky_material := PhysicalSkyMaterial.new()
	sky_material.rayleigh_coefficient = 2.0
	sky_material.mie_coefficient = 0.004
	sky_material.mie_eccentricity = 0.78
	sky_material.turbidity = 5.0
	sky_material.sun_disk_scale = 1.2
	sky_material.ground_color = Color(0.22, 0.27, 0.2)
	sky_material.energy_multiplier = 2.2
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.35
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	env.ssao_detail = 0.6
	env.ssil_enabled = true
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.8
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.4
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.75, 0.84)
	env.fog_density = 0.0009
	env.fog_aerial_perspective = 0.7
	env.fog_sky_affect = 0.0
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -35, 0)
	sun.light_energy = 2.2
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.light_angular_distance = 0.6
	sun.shadow_enabled = true
	sun.shadow_blur = 1.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 260.0
	add_child(sun)


func _build_ground() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(GROUND_SIZE, 2.0, GROUND_SIZE)
	shape.shape = box
	shape.position = Vector3(0, -1.0, 0)
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(GROUND_SIZE, GROUND_SIZE)
	var material := ShaderMaterial.new()
	material.shader = load("res://scripts/world/ground.gdshader")
	plane.material = material
	mesh.mesh = plane
	body.add_child(mesh)
	add_child(body)


func _material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.6
	return m


func _static_box(box_size: Vector3, xform: Transform3D, material: Material) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.transform = xform
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = box_size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = box_size
	box_mesh.material = material
	mesh.mesh = box_mesh
	body.add_child(mesh)
	add_child(body)
	return body


func _build_speed_poles() -> void:
	var white := _material(Color(0.92, 0.92, 0.92))
	var red := _material(Color(0.85, 0.2, 0.18))
	var z := -25.0
	var i := 0
	while z > -2000.0:
		var m := red if i % 4 == 0 else white
		for x in [-14.0, 14.0]:
			_static_box(Vector3(0.3, 2.2, 0.3), Transform3D(Basis(), Vector3(x, 1.1, z)), m)
		z -= 25.0
		i += 1


func _build_slalom() -> void:
	var orange := _material(Color(1.0, 0.45, 0.08))
	for i in 12:
		var cone := RigidBody3D.new()
		cone.mass = 4.0
		cone.position = Vector3(-40.0, 0.36, -40.0 - i * 22.0)
		var shape := CollisionShape3D.new()
		var cylinder := CylinderShape3D.new()
		cylinder.radius = 0.2
		cylinder.height = 0.7
		shape.shape = cylinder
		cone.add_child(shape)
		var mesh := MeshInstance3D.new()
		var cone_mesh := CylinderMesh.new()
		cone_mesh.top_radius = 0.03
		cone_mesh.bottom_radius = 0.24
		cone_mesh.height = 0.7
		cone_mesh.material = orange
		mesh.mesh = cone_mesh
		cone.add_child(mesh)
		add_child(cone)


func _build_ramps() -> void:
	var concrete := _material(Color(0.55, 0.56, 0.58))
	for spec in [[40.0, -120.0, 9.0, 14.0], [40.0, -320.0, 14.0, 10.0]]:
		var angle := deg_to_rad(spec[2])
		var length: float = spec[3]
		var thickness := 0.6
		var basis := Basis(Vector3.RIGHT, angle)
		var center := Vector3(spec[0], length * 0.5 * sin(angle) - thickness * 0.5 * cos(angle), spec[1])
		_static_box(Vector3(8.0, thickness, length), Transform3D(basis, center), concrete)


func _build_rumble_strips() -> void:
	var red := _material(Color(0.82, 0.16, 0.14))
	var white := _material(Color(0.93, 0.93, 0.93))
	for i in 40:
		var m := red if i % 2 == 0 else white
		_static_box(Vector3(10.0, 0.08, 0.6), Transform3D(Basis(), Vector3(85.0, 0.04, -40.0 - i * 1.2)), m)


func _build_skidpad_markers() -> void:
	var white := _material(Color(0.95, 0.95, 0.95))
	var center := Vector3(-120.0, 0.0, -100.0)
	for i in 12:
		var a := TAU * i / 12.0
		var p := center + Vector3(cos(a), 0, sin(a)) * 44.0
		_static_box(Vector3(0.25, 1.2, 0.25), Transform3D(Basis(), p + Vector3(0, 0.6, 0)), white)
