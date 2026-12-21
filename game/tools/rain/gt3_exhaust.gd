extends MultiMeshInstance3D
## A short, car-local condensation plume. Both outlets share one draw, without
## particle history that can stay behind when the car resets or rewinds.

const PUFFS := 14
var car: Car
var vapor := ShaderMaterial.new()
var phase := 0.0
var thrust := 0.0


func _init(target: Car) -> void:
	car = target
	name = "GT3Exhaust"
	visible = false
	# Rewinding and changing the sky while paused must still update
	# visibility. Freeze the plume clock itself while paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	layers = Graphics.WEATHER_LAYER
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	# Midpoint of the two 94 mm tips on the HD shell, in model coordinates.
	position = Vector3(0.0, 0.283, 2.273)
	custom_aabb = AABB(Vector3(-0.8, -0.4, -0.2), Vector3(1.6, 1.7, 3.0))
	vapor.shader = preload("gt3_exhaust.gdshader")
	vapor.set_shader_parameter("noise_map", preload("res://env/surfaces/noise.webp"))
	var quad := QuadMesh.new()
	quad.material = vapor
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	multimesh.instance_count = PUFFS * 2
	for i in multimesh.instance_count:
		var tip := -0.0546 if i % 2 == 0 else 0.0546
		var jitter := fposmod(i * 0.618034, 1.0)
		var delay := (floorf(i * 0.5) + jitter * 0.45) / PUFFS
		multimesh.set_instance_custom_data(i, Color(jitter, delay, tip))
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(tip, 0.0, 0.0)))


func _process(delta: float) -> void:
	var drive := DriveScene.current
	if not is_instance_valid(drive) or drive.menu == null or drive.menu.active or not car.is_visible_in_tree():
		visible = false
		return
	if drive.time != null and (drive.time.rewinding or drive.time.frozen):
		visible = false
		thrust = 0.0
		return
	var sky := drive.lighting().preset
	_advance(delta, sky.key if sky != null else "")


func _advance(delta: float, sky: String) -> void:
	var wind := absf(car.speed) / 16.0
	visible = (sky == "night" or sky == "rain") and wind < 1.0 and car.engine_rpm > 0.0
	if not visible:
		thrust = 0.0
		return
	# Light throttle changes exhaust flow before RPM catches up. Let the
	# plume settle on lift-off rather than snapping back to idle length.
	if get_tree().paused:
		delta = 0.0
	var revs := smoothstep(car.tuning.idle_rpm, car.tuning.redline_rpm, car.engine_rpm)
	var load := 0.55 * clampf(car.input_throttle, 0.0, 1.0) + 0.45 * revs
	thrust = lerpf(thrust, load, 1.0 - exp(-delta * 8.0))
	phase = fposmod(phase + delta * (0.82 + 0.67 * thrust), 8.0)
	vapor.set_shader_parameter("flow", Vector4(phase, thrust, wind, float(sky == "rain")))
