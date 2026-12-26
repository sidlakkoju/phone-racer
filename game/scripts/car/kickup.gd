class_name Kickup
extends MultiMeshInstance3D
## Water and sand thrown up by one car beyond the circuit: the splash as it hits the water,
## sheets off the tyres and the bow, roost behind spinning wheels, dust, and the drips
## afterwards. A particle costs one write when it is thrown. The shader flies it.

enum { SHEET, DROP, MIST, GRAINS, DUST }

const RANGE := 160.0
const POOL := 420
const LITE_POOL := 130
## Particles a second at full tilt.
const RATE := 300.0
const LITE_RATE := 95.0
const WATER := Color(0.62, 0.68, 0.69)
const DRY_SAND := Color(0.54, 0.455, 0.335)
const DAMP_SAND := Color(0.21, 0.17, 0.125)
## A splash needs this much speed (m/s), and this long out of the water before the next.
const SPLASH_SPEED := 2.5
const SPLASH_GAP := 0.5
const DRIPS_FOR := 5.0

var car: Car
var light := false
## Counts splashes, with the size of the last (0 to 1), for CarFeedback.
var splashes := 0
var splash_size := 0.0
## Particles thrown so far.
var thrown := 0
## Seconds since the car was last in the water.
var dry_for := 100.0

var _next := 0
var _clock := 0.0
var _until := 0.0
var _owed := PackedFloat32Array([0, 0, 0, 0, 0, 0])
var _last_drop := Vector3.INF
var _material := ShaderMaterial.new()
var _rng := RandomNumberGenerator.new()
var _was_deep := 0.0


func _init(target: Car) -> void:
	car = target


func _ready() -> void:
	light = not Graphics.realistic()
	top_level = true
	transform = Transform3D.IDENTITY
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	layers = Graphics.WEATHER_LAYER
	custom_aabb = AABB(Vector3(-1e5, -1e3, -1e5), Vector3(2e5, 2e3, 2e5))
	_material.shader = Graphics.shader("res://scripts/car/kickup.gdshader", false, "" if light else "KICKUP_SOFT")
	_material.set_shader_parameter("noise_map", preload("res://env/surfaces/noise.webp"))
	var quad := QuadMesh.new()
	quad.material = _material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = quad
	multimesh.instance_count = LITE_POOL if light else POOL
	clear()


## After a rewind or a reset nothing may hang in the air.
func clear() -> void:
	for i in multimesh.instance_count:
		multimesh.set_instance_transform(i, Transform3D(Vector3.ZERO, Vector3(-1000, 0.001, 0), Vector3.ZERO, Vector3.ZERO))
	_until = 0.0
	_was_deep = 0.0
	_last_drop = Vector3.INF
	visible = false


func _throw(kind: int, from: Vector3, speed: Vector3, life: float, size: float, tint: Color, alpha: float, floor_y: float) -> void:
	tint.a = alpha
	multimesh.set_instance_transform(_next, Transform3D(speed, Vector3(_clock, life, size), Vector3(kind, _rng.randf(), floor_y), from))
	multimesh.set_instance_color(_next, tint)
	_next = (_next + 1) % multimesh.instance_count
	thrown += 1
	_until = maxf(_until, _clock + life)
	visible = true


## How many to throw now of something that comes `per_second`.
func _due(slot: int, per_second: float, delta: float) -> int:
	_owed[slot] = minf(_owed[slot] + per_second * delta, 8.0)
	var n := int(_owed[slot])
	_owed[slot] -= n
	return n


func _process(delta: float) -> void:
	if get_tree().paused:
		var time := DriveScene.current.time if DriveScene.current != null else null
		if time != null and time.rewinding and visible:
			clear()
		return
	_clock += delta
	if visible:
		_material.set_shader_parameter("now", _clock)
		if _clock > _until:
			visible = false
	if not car.is_visible_in_tree() or delta > 0.2 or not _near():
		return
	var deep := 0.0
	var rate := LITE_RATE if light else RATE
	for i in 4:
		var w := car.wheels[i]
		deep = maxf(deep, w.depth)
		if w.depth > 0.012:
			_wade(i, w, rate, delta)
		elif w.grounded and w.sand > 0.05:
			_dig(i, w, rate, delta)
	if deep > 0.012:
		_enter(deep)
		dry_for = 0.0
	else:
		dry_for += delta
		if dry_for < DRIPS_FOR and _was_deep > 0.15:
			_drip(rate, delta)
		elif dry_for >= DRIPS_FOR:
			_was_deep = 0.0
	_was_deep = maxf(_was_deep, deep)
	if car.afloat > 0.02:
		_bow(rate, delta)
	if deep > 0.03 and car.track != null and car.track.frontier != null:
		_disturb(deep)


func _near() -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera != null and camera.global_position.distance_squared_to(car.global_position) < RANGE * RANGE:
		return true
	return not View3D.eyes.is_empty() and View3D.near2(car.global_position) < RANGE * RANGE


func _spread(most: float) -> float:
	return _rng.randf_range(-most, most)


## The first moment in the water: a crown of sheets and drops ahead of the car.
func _enter(deep: float) -> void:
	var v := car.linear_velocity
	var hit := Vector2(v.x, v.z).length() * 0.8 + maxf(-v.y, 0.0) * 2.2
	if dry_for < SPLASH_GAP or hit < SPLASH_SPEED:
		return
	splashes += 1
	splash_size = clampf(hit / 24.0, 0.12, 1.0) * clampf(0.35 + deep * 3.0, 0.35, 1.0)
	var level := NativeFrontier.water_level()
	var fwd := -car.global_basis.z
	var right := car.global_basis.x
	var half := car.tuning.body_width * 0.5
	var nose := car.tuning.body_length * 0.42
	for k in int((16 if light else 64) * (0.35 + splash_size)):
		var side := _spread(1.0)
		var from := car.global_position + fwd * nose * _rng.randf_range(0.3, 1.0) + right * side * half
		from.y = level + 0.05
		var speed := v * _rng.randf_range(0.25, 0.8) + right * side * _rng.randf_range(1.0, 5.5) * splash_size * 1.6
		speed.y = _rng.randf_range(1.2, 6.8) * splash_size + 0.8
		if k % 3 == 0:
			_throw(DROP, from, speed * 1.15, _rng.randf_range(0.6, 1.2), _rng.randf_range(0.010, 0.028), WATER * 1.15, 0.8, level)
		elif k % 7 == 1:
			_throw(MIST, from, speed * 0.7, _rng.randf_range(0.8, 1.6), 0.5, WATER, 0.30 * splash_size, level)
		else:
			_throw(SHEET, from, speed, _rng.randf_range(0.45, 0.95), _rng.randf_range(0.14, 0.42), WATER, 0.75, level)


## Sheets off the shoulders of a tyre, and a tail behind one that spins.
func _wade(i: int, w: Car.Wheel, rate: float, delta: float) -> void:
	var hub := w.pivot.global_position
	var fwd := -car.global_basis.z
	var right := car.global_basis.x
	var speed := absf(car.speed)
	var slip := w.spin * w.radius - car.speed
	var level := NativeFrontier.water_level()
	var under := clampf(w.depth / 0.22, 0.0, 1.0)
	var pace := clampf(speed / 18.0, 0.0, 1.0)
	var foot := hub - Vector3.UP * w.radius
	foot.y = maxf(level, foot.y) + 0.03
	var out := -1.0 if w.left else 1.0
	# Once the hull is in, it throws the water (see _bow).
	var strength := pace * (0.35 + 0.65 * under) * (1.0 - smoothstep(0.35, 0.6, w.depth))
	if speed > 1.2:
		for k in _due(i, rate * 0.20 * strength * (1.0 if w.front else 0.7), delta):
			var side := out if _rng.randf() < 0.8 else -out
			var from := foot + right * side * w.width * 0.5 - fwd * _rng.randf_range(0.0, 0.35)
			var throw := car.linear_velocity * _rng.randf_range(0.35, 0.75) + right * side * _rng.randf_range(0.5, 1.6) * (0.8 + speed * 0.16)
			throw.y = _rng.randf_range(0.3, 1.0) * (0.7 + speed * 0.19) * (0.55 + 0.45 * under)
			if k % 4 == 3:
				_throw(DROP, from, throw * 1.1, _rng.randf_range(0.4, 0.8), _rng.randf_range(0.008, 0.02), WATER * 1.15, 0.75, level)
			else:
				_throw(SHEET, from, throw, _rng.randf_range(0.28, 0.6), _rng.randf_range(0.09, 0.24) * (0.7 + 0.6 * pace), WATER, 0.62 * (0.4 + 0.6 * under), level)
	if w.driven and slip > 2.0 and w.depth < 0.7:
		for k in _due(i, rate * 0.16 * clampf(slip / 12.0, 0.0, 1.0), delta):
			var throw := car.linear_velocity * 0.3 - fwd * slip * _rng.randf_range(0.2, 0.5) + right * _spread(0.9)
			throw.y = _rng.randf_range(0.12, 0.34) * minf(slip, 16.0) + 0.6
			_throw(SHEET if k % 3 else DROP, foot - fwd * w.radius * 0.7, throw, _rng.randf_range(0.35, 0.75), _rng.randf_range(0.08, 0.2) if k % 3 else 0.014, WATER, 0.6, level)


## The hull pushing through: a wave folding off each front corner.
func _bow(rate: float, delta: float) -> void:
	var speed := absf(car.speed)
	if speed < 1.5:
		return
	var level := NativeFrontier.water_level()
	var ahead := signf(car.speed)
	var fwd := -car.global_basis.z * ahead
	var right := car.global_basis.x
	var push := clampf(speed / 14.0, 0.0, 1.0) * clampf(car.afloat * 5.0, 0.2, 1.0)
	for k in _due(4, rate * 0.75 * push, delta):
		var side := _spread(1.0)
		side = signf(side) * sqrt(absf(side))
		var from := car.global_position + fwd * car.tuning.body_length * 0.46 + right * side * car.tuning.body_width * 0.5
		from.y = level + 0.04
		var throw := car.linear_velocity * _rng.randf_range(0.55, 0.95) + right * side * _rng.randf_range(1.0, 3.0) * (0.6 + speed * 0.14)
		throw.y = _rng.randf_range(0.4, 1.0) * (0.9 + speed * 0.24)
		if k % 5 == 4:
			_throw(DROP, from, throw * 1.1, _rng.randf_range(0.5, 0.9), _rng.randf_range(0.010, 0.024), WATER * 1.15, 0.8, level)
		elif k % 9 == 5:
			_throw(MIST, from, throw * 0.6, 1.1, 0.4, WATER, 0.22 * push, level)
		else:
			_throw(SHEET, from, throw, _rng.randf_range(0.35, 0.75), _rng.randf_range(0.14, 0.34) * (0.6 + 0.6 * push), WATER, 0.7, level)


## Water running out of the sills and arches after it has come ashore.
func _drip(rate: float, delta: float) -> void:
	var left := 1.0 - dry_for / DRIPS_FOR
	for k in _due(5, rate * 0.22 * left * left, delta):
		var size := Vector3(_spread(0.5) * car.tuning.body_width, -0.12, _spread(0.42) * car.tuning.body_length)
		var from := car.global_transform * size
		_throw(DROP, from, car.linear_velocity * 0.85 + Vector3(_spread(0.3), 0, _spread(0.3)), 0.4, _rng.randf_range(0.006, 0.013), WATER, 0.7, from.y - 0.5)


## Sand off one tyre: roost thrown back by the tread, sand pushed aside in a slide, and
## dust that hangs behind on a dry beach.
func _dig(i: int, w: Car.Wheel, rate: float, delta: float) -> void:
	var fwd := -car.global_basis.z
	var right := car.global_basis.x
	var foot := w.contact
	var speed := car.linear_velocity.length()
	var slip := w.spin * w.radius - car.speed
	var spin := clampf((absf(slip) - 0.8) / 11.0, 0.0, 1.0)
	var slide := (car.linear_velocity + car.angular_velocity.cross(foot - car.global_position)).dot(right)
	var tint := DRY_SAND.lerp(DAMP_SAND, w.damp)
	var loose := w.sand * (1.0 - 0.72 * w.damp)
	var weight := clampf(w.load / 3000.0, 0.0, 1.3)
	var back := signf(slip) if spin > 0.0 else 0.0
	# Even a tyre that only rolls flicks up a little.
	var roost := maxf(spin, 0.16 * smoothstep(5.0, 24.0, speed))
	for k in _due(i, rate * 0.34 * roost * loose * weight, delta):
		var fling := minf(absf(slip), 17.0) * back
		var throw := car.linear_velocity * 0.22 - fwd * fling * _rng.randf_range(0.3, 0.85) + right * (_spread(0.10) * absf(fling) + _spread(0.5))
		throw.y = _rng.randf_range(0.10, 0.42) * absf(fling) + 0.5 + 0.045 * speed * _rng.randf()
		_throw(GRAINS, foot - fwd * back * w.radius * 0.5 + right * _spread(0.4) * w.width + Vector3.UP * 0.05, throw,
			_rng.randf_range(0.45, 0.95), _rng.randf_range(0.08, 0.22) * (0.6 + 0.7 * roost), tint * _rng.randf_range(0.85, 1.12), 0.92, foot.y - 0.05)
	var plough := clampf((absf(slide) - 1.0) / 9.0, 0.0, 1.0)
	if plough > 0.0:
		for k in _due(i, rate * 0.26 * plough * loose * weight, delta):
			var throw := car.linear_velocity * 0.35 + right * slide * _rng.randf_range(0.35, 0.95)
			throw.y = _rng.randf_range(0.10, 0.34) * absf(slide) + 0.4
			_throw(GRAINS, foot + right * signf(slide) * w.width * 0.5, throw, _rng.randf_range(0.35, 0.8), _rng.randf_range(0.10, 0.26), tint, 0.85, foot.y - 0.05)
	var dusty := w.sand * (1.0 - w.damp) * (1.0 - w.damp)
	if dusty > 0.1 and not w.front:
		var amount := clampf(speed / 22.0, 0.0, 1.0) * 0.7 + spin * 0.6
		for k in _due(4, rate * 0.09 * amount * dusty, delta):
			var throw := car.linear_velocity * 0.16 - fwd * slip * 0.12 + Vector3(_spread(0.6), _rng.randf_range(0.4, 1.2), _spread(0.6))
			_throw(DUST, foot + Vector3.UP * 0.15, throw, _rng.randf_range(1.1, 2.3), 0.30, DRY_SAND * 1.1, 0.20 * amount, foot.y - 0.1)


## Rings and foam on the water itself (see FrontierWake).
func _disturb(deep: float) -> void:
	var p := car.global_position
	var speed := car.linear_velocity.length()
	var wake := car.track.frontier.wake
	if _last_drop.distance_to(p) > (1.5 if light else 1.0) * (1.0 + speed * 0.04) or (dry_for == 0.0 and speed < 1.0 and wake.quiet_for(car) > 0.9):
		_last_drop = p
		wake.drop(car, clampf(0.16 + speed / 11.0, 0.0, 1.0) * clampf(0.35 + deep * 1.6, 0.0, 1.0))
	wake.hull(car)
