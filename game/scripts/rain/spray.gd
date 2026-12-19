extends MultiMeshInstance3D
## Water remains on the line the tire took, even as the car turns away.
## The first pair of points follows the hubs. The rest are a ring of
## world-space contacts sampled at fixed intervals, independent of render rate.

const RANGE := 140.0
var samples := 48
var step := 0.02
var layers_per_sample := 32 # 2 × per_tire in spray.gdshader

# The experiment supplies its live wheel depths. The normal game keeps
# its tire model and emits mist only from rubber touching road or curb.
var wheel_water := PackedFloat32Array()
var portable := false
var car: Car
var mist := ShaderMaterial.new()
var history := PackedVector4Array()
var head := 0
var filled := 0
var phase := 0.0
var dry_time := 0.0


func _ready() -> void:
	car = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	# The wake can bend around a hairpin or trail a sliding car sideways.
	custom_aabb = AABB(Vector3(-90, -30, -90), Vector3(180, 60, 180))
	if portable:
		# One mist quad per tire and sample, with no scene depth copy.
		samples = 12
		step = 0.035
		layers_per_sample = 2
		mist.shader = Graphics.shader("res://scripts/rain/spray.gdshader", false, "PORTABLE_RAIN")
	else:
		layers = Graphics.WEATHER_LAYER
		mist.shader = preload("spray.gdshader")
	history.resize(2 * (samples + 1))
	mist.set_shader_parameter("noise_map", preload("res://env/surfaces/noise.webp"))
	var quad := QuadMesh.new()
	quad.material = mist
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = quad
	# All sheets, mist and ballistic droplets share a draw call.
	multimesh.instance_count = layers_per_sample * samples
	multimesh.visible_instance_count = 0
	for i in multimesh.instance_count:
		multimesh.set_instance_transform(i, Transform3D.IDENTITY)


func _point(w: Car.Wheel, strength: float) -> Vector4:
	var p := w.pivot.get_global_transform_interpolated().origin - w.normal * w.radius
	if not w.grounded or w.surface_kind not in [RaceTrack.Surface.ROAD, RaceTrack.Surface.CURB]:
		strength = 0.0
	return Vector4(p.x, p.y, p.z, strength)


func _clear() -> void:
	filled = 0
	phase = 0.0
	multimesh.visible_instance_count = 0


func _process(delta: float) -> void:
	# Keep a paused wake, but never carry water back through a rewind.
	if get_tree().paused:
		if DriveScene.current != null and DriveScene.current.time != null and DriveScene.current.time.rewinding:
			_clear()
		return
	var camera := get_viewport().get_camera_3d()
	if not car.is_visible_in_tree() or camera == null or camera.global_position.distance_squared_to(car.global_position) > RANGE * RANGE:
		_clear()
		return
	var speed := car.linear_velocity.length()
	var strength := smoothstep(4.0, 34.0, speed)
	var left := _point(car.wheels[2], strength * (0.57 + 0.78 * wheel_water[2] if not wheel_water.is_empty() else 1.0))
	var right := _point(car.wheels[3], strength * (0.57 + 0.78 * wheel_water[3] if not wheel_water.is_empty() else 1.0))
	dry_time = dry_time + delta if left.w + right.w < 0.001 else 0.0
	if dry_time > step * samples or delta > 0.2:
		_clear()
		return
	# Reject teleports so a reset can't draw a streak across the track.
	if filled == 0 or history[0].distance_to(left) > 3.0 + 1.5 * speed * delta:
		_clear()
		history[0] = left
		history[1] = right
		history[2] = left
		history[3] = right
		head = 0
		filled = 1
		return
	phase += delta
	while phase >= step:
		phase -= step
		head = (head + 1) % samples
		filled = mini(filled + 1, samples)
		var t := 1.0 - phase / delta
		history[2 + head * 2] = history[0].lerp(left, t)
		history[3 + head * 2] = history[1].lerp(right, t)
	history[0] = left
	history[1] = right
	mist.set_shader_parameter("contacts", history)
	mist.set_shader_parameter("head", head)
	mist.set_shader_parameter("phase", phase / step)
	multimesh.visible_instance_count = layers_per_sample * filled
