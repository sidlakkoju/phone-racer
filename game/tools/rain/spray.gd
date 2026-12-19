extends Node3D

var car: Car
var emitters: Array[GPUParticles3D] = []


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	car = get_parent()
	var mat := ShaderMaterial.new()
	mat.shader = preload("spray.gdshader")
	mat.set_shader_parameter("noise_map", preload("res://env/surfaces/noise.webp"))
	var quad := QuadMesh.new()
	quad.material = mat
	for _side in 2:
		var flow := ParticleProcessMaterial.new()
		flow.spread = 9.0
		flow.initial_velocity_min = 5.0
		flow.initial_velocity_max = 10.0
		flow.gravity = Vector3(0, -3.0, 0)
		flow.angle_max = 360.0
		var spray := GPUParticles3D.new()
		spray.process_material = flow
		spray.draw_pass_1 = quad
		spray.amount = 130 if car == DriveScene.current.car else 72
		spray.lifetime = 0.65
		spray.fixed_fps = 0
		spray.local_coords = false
		spray.emitting = false
		spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spray.visibility_aabb = AABB(Vector3(-12, -6, -12), Vector3(24, 14, 80))
		add_child(spray)
		emitters.append(spray)


func _process(_delta: float) -> void:
	var v := car.linear_velocity
	var speed := v.length()
	var camera := get_viewport().get_camera_3d()
	if camera == null or camera.global_position.distance_squared_to(car.global_position) > 140.0 * 140.0:
		speed = 0.0
	var xf := car.get_global_transform_interpolated()
	for i in 2:
		var w := car.wheels[i + 2]
		var spray := emitters[i]
		spray.emitting = w.grounded and car.visible and speed > 4.0
		if not spray.emitting:
			continue
		spray.amount_ratio = smoothstep(3.0, 28.0, speed)
		spray.global_position = xf * (w.mount + Vector3.DOWN * (car.tuning.rest_length - w.compression + w.radius - 0.12))
		var flow := spray.process_material as ParticleProcessMaterial
		flow.direction = (v + w.normal * 10.0 + xf.basis.x * (5.0 if w.mount.x > 0.0 else -5.0)).normalized()
		flow.initial_velocity_min = speed * 0.15
		flow.initial_velocity_max = speed * 0.38
