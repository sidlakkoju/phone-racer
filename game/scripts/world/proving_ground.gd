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
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.32, 0.5, 0.78)
	sky_material.sky_horizon_color = Color(0.72, 0.78, 0.86)
	sky_material.ground_horizon_color = Color(0.72, 0.78, 0.86)
	sky_material.ground_bottom_color = Color(0.25, 0.26, 0.28)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.76, 0.84)
	env.fog_density = 0.0012
	env.fog_aerial_perspective = 0.6
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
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
