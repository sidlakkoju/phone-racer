extends MultiMeshInstance3D
## Water remains on the line the tire took, even as the car turns away.
## The first pair of points follows the hubs. The rest are a ring of
## world-space contacts sampled every 20 ms, independent of render rate.

const SAMPLES := 48
const STEP := 0.02
const RANGE := 140.0

const WetGrip := preload("grip.gd")
var grip: WetGrip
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
	history.resize(2 * (SAMPLES + 1))
	mist.shader = preload("spray.gdshader")
	mist.set_shader_parameter("noise_map", preload("res://env/surfaces/noise.webp"))
	var quad := QuadMesh.new()
	quad.material = mist
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = quad
	# A low jet and a suspended cloud per contact, batched across both tires.
	multimesh.instance_count = 4 * SAMPLES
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
		if DriveScene.current.time.rewinding:
			_clear()
		return
	var camera := get_viewport().get_camera_3d()
	if not car.visible or camera == null or camera.global_position.distance_squared_to(car.global_position) > RANGE * RANGE:
		_clear()
		return
	var speed := car.linear_velocity.length()
	var strength := smoothstep(4.0, 34.0, speed)
	var left := _point(car.wheels[2], strength * (0.57 + 0.78 * grip.wheel_water[2] if grip else 1.0))
	var right := _point(car.wheels[3], strength * (0.57 + 0.78 * grip.wheel_water[3] if grip else 1.0))
	dry_time = dry_time + delta if left.w + right.w < 0.001 else 0.0
	if dry_time > STEP * SAMPLES or delta > 0.2:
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
	while phase >= STEP:
		phase -= STEP
		head = (head + 1) % SAMPLES
		filled = mini(filled + 1, SAMPLES)
		var t := 1.0 - phase / delta
		history[2 + head * 2] = history[0].lerp(left, t)
		history[3 + head * 2] = history[1].lerp(right, t)
	history[0] = left
	history[1] = right
	mist.set_shader_parameter("contacts", history)
	mist.set_shader_parameter("head", head)
	mist.set_shader_parameter("phase", phase / STEP)
	multimesh.visible_instance_count = 4 * filled
