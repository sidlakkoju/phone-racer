extends MultiMeshInstance3D
## One batch of world-space drops, recentered every frame on the active lens.
var rain := ShaderMaterial.new()
var time := 0.0
var last := Vector3.INF


func _ready() -> void:
	process_priority = 96
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	layers = Graphics.WEATHER_LAYER
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	custom_aabb = AABB(Vector3.ONE * -24.0, Vector3.ONE * 48.0)
	rain.shader = preload("drizzle.gdshader")
	var quad := QuadMesh.new()
	quad.material = rain
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = quad
	multimesh.instance_count = 51000 if Graphics.tier == "max" else 27000
	var rng := RandomNumberGenerator.new()
	rng.seed = 8271
	for i in multimesh.instance_count:
		var p := Vector3(rng.randf(), rng.randf(), rng.randf())
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, p * 36.0))


func _process(delta: float) -> void:
	var lens := get_viewport().get_camera_3d()
	if lens == null:
		return
	time += delta
	global_position = lens.global_position
	var velocity := (global_position - last) / maxf(0.001, delta)
	last = global_position
	if velocity.length() > 110.0:
		velocity = Vector3.ZERO
	rain.set_shader_parameter("age", time)
	rain.set_shader_parameter("eye_speed", velocity)
