class_name ChaseCamera
extends Camera3D

const MODES := ["Chase", "Far chase", "Hood", "Cockpit", "Bumper", "Overhead", "Dynamic Chase"]
const CHASE := 0
const FAR_CHASE := 1
const HOOD := 2
const COCKPIT := 3
const BUMPER := 4
const OVERHEAD := 5
const DYNAMIC_CHASE := 6
const OVERHEAD_BACK := 18.0
const OVERHEAD_UP := 20.0
const OVERHEAD_LOOK := 10.0

const BUTTON_REAR_VIEW := 8
const BUTTON_CAMERA_RESET := 16
const BUTTON_ORBIT := 32
const BUTTON_GLANCE := 64
const BUTTON_NEXT_VIEW := 128
const BUTTON_LOOK_BACK := 256
const BACKUP_HEIGHT := 0.85
const BACKUP_PITCH := -0.1
const BACKUP_FOV := 78.0

const ORBIT_PIVOT := 0.7
const ORBIT_PITCH_MIN := -0.1
const ORBIT_PITCH_MAX := 1.3
const ORBIT_RATE := 12.0
const ORBIT_GROUND_CLEARANCE := 0.3
const ORBIT_MIN_DISTANCE := 3.2
const ORBIT_MAX_DISTANCE := 30.0
const ORBIT_ZOOM_OUT := 0.4
const LOOK_ZOOM_MAX := 4.0
const WHEEL_ZOOM := 1.12
const PAN_ZOOM := 0.03
const MOUSE_RADIANS := 0.006
const COCKPIT_YAW_LIMIT := 2.88
const COCKPIT_LOOK_UP := 0.5
const COCKPIT_LOOK_DOWN := 0.79
const MOUNT_LOOK_UP := 0.9
const MOUNT_LOOK_DOWN := 0.9
const NECK_EYE := Vector3(0.0, 0.1, -0.06)
const LOOK_BACK_LEAN := Vector3(0.16, -0.02, -0.16)
const BLEND_TIME := 0.35
const LENS_DEADBAND := 0.01

const DEFAULT_NEAR := 0.05
const COCKPIT_NEAR := 0.03
const BUMPER_FOV := 62.0
const BUMPER_HEIGHT := 0.4

const HEAD_ACCEL_RATE := 6.0
const HEAD_SETTLE_RATE := 10.0
const HEAD_GAIN := Vector3(0.0026, 0.0012, 0.0022)
const HEAD_LIMIT := Vector3(0.045, 0.025, 0.04)
const TILT_RATE := 14.0
const TILT_FOLLOW := 0.75
const LOOK_INTO_TURN := 0.12
const LOOK_LIMIT := 0.12
const LOOK_RATE := 3.0
# On a deck steep enough to be a wall or a ceiling (the playground's ramp and
# loop), the external cameras take their "up" from the car's roof instead of
# the sky, so they stay behind the car all the way round. Below FLIP_START the
# camera is level as everywhere else; the car's up is followed fully from
# FLIP_FULL (about 63 degrees of tilt) onwards.
const FLIP_START := 0.75
const FLIP_FULL := 0.45
const FLIP_RATE := 7.0
const FLIP_SETTLE := 2.5
const FLIP_CLEARANCE := 0.4

@export var target: Car
@export var distance := 6.0
@export var height := 2.0
@export var follow_rate := 5.0
@export var base_fov := 68.0
@export var max_fov := 84.0

var default_mode := CHASE if OS.get_environment("RAIN_STEADY") == "1" else DYNAMIC_CHASE
var mode := default_mode
var ride_bank := Vector2.ZERO
var ride_kerb := Vector2.ZERO
var _previous_velocity := Vector3.ZERO
var overhead_allowed := false
var receiver: PhoneReceiver
var time: TimeControl
var device_roll := 0.0
var orbiting := false
var orbit_yaw := 0.0
var orbit_pitch := 0.0
var looking := false
var head_yaw := 0.0
var head_pitch := 0.0
var zoom := 1.0
var looking_back := false
## Counts the camera's cuts (snap): the web's motion blur starts over on each.
var cuts := 0
var _key_back := false
var _phone_back := false

var _dir := Vector3.FORWARD
var _up := Vector3.UP
var _space_ray := PhysicsRayQueryParameters3D.new()
var _chase_pos := Vector3.ZERO
var _yaw_s := 0.0
var _pitch_s := 0.0
var _head_yaw_s := 0.0
var _head_pitch_s := 0.0
var _zoom_s := 1.0
var _lens_fov := 0.0
var _rear_return := {}
var _glance_return := {}
var _phone_held := false
var _phone_glance := false
var _phone_yaw := 0.0
var _phone_pitch := 0.0
var _phone_zoom := 1.0
var _last_buttons := 0
var _mouse_button := 0
var _blend := 1.0
var _blend_from := Transform3D()
var _unrolled_view := Transform3D()
var _vel_lag := Vector3.ZERO
var _head := Vector3.ZERO
var _tilt := Quaternion.IDENTITY
var _look_yaw := 0.0
var _cabin := false
var _sun: DirectionalLight3D
## How many cameras are in a cabin, and the sun's softness outside it.
static var _cabins := 0
static var _sun_angle := 0.0


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	orbit_pitch = _default_pitch()
	_lens_fov = fov
	snap()


## True while the camera eases from one view to another.
func blending() -> bool:
	return _blend < 1.0


func is_inside() -> bool:
	return mode == COCKPIT


func mode_name() -> String:
	return "Orbit" if orbiting else MODES[mode]


func has_cockpit() -> bool:
	return target != null and target.definition != null and target.cockpit().driver_eye != Vector3.ZERO


func set_target(next: Car) -> void:
	if next == target:
		return
	if is_instance_valid(target):
		target.set_interior_view(false)
	target = next
	_rear_return = {}
	snap()


func cycle_mode() -> void:
	var next := (mode + 1) % MODES.size()
	while (next == COCKPIT and not has_cockpit()) or (next == OVERHEAD and not overhead_allowed):
		next = (next + 1) % MODES.size()
	set_mode(next)


func set_mode(next: int) -> void:
	_rear_return = {}
	orbiting = false
	_clear_look()
	mode = next
	snap()


func rear_view() -> void:
	if mode == CHASE and not orbiting:
		if not _rear_return.is_empty():
			var back := _rear_return
			_rear_return = {}
			_restore(back)
		return
	var saved := _state()
	_change(CHASE, false)
	_rear_return = saved


func reset_view() -> void:
	_rear_return = {}
	if orbiting:
		_change(mode, false)
	elif looking or zoom != 1.0:
		_clear_look()
	elif mode != default_mode:
		_change(default_mode, false)


func orbit_by(yaw: float, pitch: float) -> void:
	if _in_place(mode):
		_look_by(yaw, pitch)
		return
	if not orbiting:
		orbit_yaw = 0.0
		orbit_pitch = _default_pitch()
		_yaw_s = orbit_yaw
		_pitch_s = orbit_pitch
		zoom = 1.0
		_zoom_s = 1.0
		_rear_return = {}
		_change(mode, true)
	orbit_yaw += yaw
	orbit_pitch = clampf(orbit_pitch + pitch, ORBIT_PITCH_MIN, ORBIT_PITCH_MAX)
	if absf(orbit_yaw) > TAU:
		var wrap := TAU * signf(orbit_yaw)
		orbit_yaw -= wrap
		_yaw_s -= wrap


func zoom_by(factor: float) -> void:
	if not (is_finite(factor) and factor > 0.0) or target == null:
		return
	if not orbiting and not looking:
		orbit_by(0.0, 0.0)
	var limits := _zoom_limits()
	zoom = clampf(zoom * factor, limits.x, limits.y)


func _look_by(yaw: float, pitch: float) -> void:
	if not looking:
		looking = true
		_rear_return = {}
	head_yaw += yaw
	if mode == COCKPIT:
		head_yaw = clampf(head_yaw, -COCKPIT_YAW_LIMIT, COCKPIT_YAW_LIMIT)
		head_pitch = clampf(head_pitch + pitch, -COCKPIT_LOOK_UP, COCKPIT_LOOK_DOWN)
	else:
		head_pitch = clampf(head_pitch + pitch, -MOUNT_LOOK_UP, MOUNT_LOOK_DOWN)
		if absf(head_yaw) > PI:
			var wrap := TAU * signf(head_yaw)
			head_yaw -= wrap
			_head_yaw_s -= wrap


func _clear_look() -> void:
	looking = false
	head_yaw = 0.0
	head_pitch = 0.0
	zoom = 1.0


func _zoom_limits() -> Vector2:
	if _in_place(mode):
		return Vector2(1.0, LOOK_ZOOM_MAX)
	var base := _orbit_distance()
	return Vector2(maxf(base / ORBIT_MAX_DISTANCE, ORBIT_ZOOM_OUT), maxf(base / ORBIT_MIN_DISTANCE, 1.0))


func snap() -> void:
	cuts += 1
	_blend = 1.0
	_yaw_s = orbit_yaw
	_pitch_s = orbit_pitch
	_head_yaw_s = head_yaw
	_head_pitch_s = head_pitch
	_zoom_s = zoom
	if target == null:
		return
	var xf := target.get_global_transform_interpolated()
	_up = _flip_target(xf)
	_dir = _across(-xf.basis.z, _up, Vector3.FORWARD)
	_vel_lag = target.linear_velocity
	_previous_velocity = target.linear_velocity
	ride_bank = Vector2.ZERO
	ride_kerb = Vector2.ZERO
	_head = Vector3.ZERO
	_tilt = _body_tilt(xf)
	_look_yaw = 0.0
	_chase_pos = _chase_target(xf.origin)
	_set_view(_desired(xf, 1.0))
	_update_lens(target.linear_velocity.length(), 1.0)


func _physics_process(delta: float) -> void:
	if get_tree().paused or not is_instance_valid(target) or mode not in [DYNAMIC_CHASE, COCKPIT]:
		return
	var velocity := target.linear_velocity
	var dv := velocity - _previous_velocity
	_previous_velocity = velocity
	if dv.length() > 5.0:
		ride_bank = Vector2.ZERO
		ride_kerb = Vector2.ZERO
		return
	var g := target.global_basis.inverse() * dv / (9.81 * delta)
	var tilt := Vector2(-g.z * 0.014, g.x * 0.016).limit_length(0.031)
	ride_bank = ride_bank.lerp(tilt, 1.0 - exp(-delta * 8.0))
	var hit := Vector2.ZERO
	for wheel in target.wheels:
		if wheel.grounded:
			var rate := clampf(wheel.compression_rate, -1.8, 1.8)
			hit += Vector2(rate, rate if wheel.left else -rate)
	ride_kerb = ride_kerb.lerp(hit * Vector2(0.0028, 0.0038), 1.0 - exp(-delta * 30.0))


func _process(delta: float) -> void:
	_read_phone()
	if not is_instance_valid(target):
		return
	if mode == COCKPIT and not has_cockpit():
		set_mode(HOOD)
	var xf := target.get_global_transform_interpolated()
	# Hold the suspension, chase lag and speed-sensitive lens in place.
	# Rewind still tracks the car, and the player can always orbit or zoom.
	var follow := not get_tree().paused or (time != null and time.rewinding)
	var vel := target.linear_velocity
	var spd := vel.length()
	if follow:
		_update_up(xf, delta)
		var heading := _across(-xf.basis.z, _up, _dir)
		var travel := _across(vel, _up, heading)
		var aim := heading
		if spd > 4.0 and vel.dot(heading) > 0.0:
			aim = _turn(heading, travel, 0.35)
		_dir = _across(_turn(_dir, aim, 1.0 - exp(-delta * (6.8 if mode == DYNAMIC_CHASE else follow_rate))), _up, aim)
		_update_head(xf, vel, delta)
	var k := 1.0 - exp(-delta * ORBIT_RATE)
	_yaw_s = lerpf(_yaw_s, orbit_yaw, k)
	_pitch_s = lerpf(_pitch_s, orbit_pitch, k)
	_head_yaw_s = lerpf(_head_yaw_s, head_yaw, k)
	_head_pitch_s = lerpf(_head_pitch_s, head_pitch, k)
	_zoom_s *= pow(zoom / _zoom_s, k)
	var desired := _desired(xf, 1.0 - exp(-delta * 18.0) if follow or blending() else 0.0)
	looking_back = (_key_back and target.pilot_mode() == 0) or _phone_back
	if looking_back:
		desired = _look_back_transform(xf)
	elif _blend < 1.0:
		_blend = minf(_blend + delta / BLEND_TIME, 1.0)
		var from := _car_frame(xf) * _blend_from
		desired = from.interpolate_with(desired, smoothstep(0.0, 1.0, _blend))
	_set_view(desired)
	_update_lens(spd, 1.0 - exp(-delta * 3.0) if follow else 0.0)
	if looking_back and _in_place(mode):
		fov = BACKUP_FOV
		near = DEFAULT_NEAR
	_set_cabin(mode == COCKPIT and not looking_back)


# Roll about the lens after aiming and blending. A clockwise phone turn
# rotates the scene counterclockwise, leaving the HUD fixed to the glass.
func _set_view(view: Transform3D) -> void:
	_unrolled_view = view
	global_transform = view.rotated_local(Vector3.FORWARD, device_roll) if device_roll != 0.0 else view


func _set_cabin(on: bool) -> void:
	target.set_interior_view(on)
	if on == _cabin:
		return
	_cabin = on
	if on:
		_sun = _find_sun()
		if _sun != null:
			if _cabins == 0:
				_sun_angle = _sun.light_angular_distance
			_cabins += 1
			_sun.light_angular_distance = 0.0
	elif _sun != null:
		_cabins -= 1
		if _cabins == 0 and is_instance_valid(_sun):
			_sun.light_angular_distance = _sun_angle
		_sun = null


# A player who leaves the split screen stops their camera here.
func _notification(what: int) -> void:
	if what == NOTIFICATION_DISABLED and _cabin and is_instance_valid(target):
		_set_cabin(false)
	elif what == NOTIFICATION_PREDELETE and _cabin and _sun != null:
		_cabins -= 1


func _find_sun() -> DirectionalLight3D:
	for n in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		var light := n as DirectionalLight3D
		if light.visible and light.shadow_enabled:
			return light
	return null


func _unhandled_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		var steps := mb.factor if mb.factor > 0.0 else 1.0
		zoom_by(pow(WHEEL_ZOOM, steps if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -steps))
		get_viewport().set_input_as_handled()
		return
	var magnify := event as InputEventMagnifyGesture
	if magnify != null:
		zoom_by(magnify.factor)
		get_viewport().set_input_as_handled()
		return
	var pan := event as InputEventPanGesture
	if pan != null:
		zoom_by(exp(-pan.delta.y * PAN_ZOOM))
		get_viewport().set_input_as_handled()
		return
	if mb != null and (mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT):
		if mb.pressed and _mouse_button == 0:
			_mouse_button = mb.button_index
			_glance_return = _state()
		elif not mb.pressed and mb.button_index == _mouse_button:
			if _mouse_button == MOUSE_BUTTON_RIGHT:
				_restore(_glance_return)
			_mouse_button = 0
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		if _mouse_button != 0:
			orbit_by(motion.relative.x * MOUSE_RADIANS, motion.relative.y * MOUSE_RADIANS)
		return
	var key := event as InputEventKey
	if key != null and key.physical_keycode == KEY_Q and not key.echo:
		_key_back = key.pressed
		get_viewport().set_input_as_handled()
		return
	if key == null or not key.pressed or key.echo:
		return
	match key.physical_keycode:
		KEY_B:
			rear_view()
		KEY_X:
			reset_view()
		_:
			return
	get_viewport().set_input_as_handled()


func _read_phone() -> void:
	if receiver == null:
		return
	var buttons := receiver.buttons if receiver.connected else 0
	var pressed := buttons & ~_last_buttons
	_last_buttons = buttons
	_phone_back = (buttons & BUTTON_LOOK_BACK) != 0
	if pressed & BUTTON_REAR_VIEW:
		rear_view()
	if pressed & BUTTON_CAMERA_RESET:
		reset_view()
	if pressed & BUTTON_NEXT_VIEW:
		cycle_mode()
	if buttons & BUTTON_ORBIT:
		if not _phone_held:
			_phone_held = true
			_glance_return = _state()
			_phone_yaw = 0.0
			_phone_pitch = 0.0
			_phone_zoom = 1.0
		_phone_glance = (buttons & BUTTON_GLANCE) != 0
		var dyaw := receiver.orbit_yaw - _phone_yaw
		var dpitch := receiver.orbit_pitch - _phone_pitch
		_phone_yaw = receiver.orbit_yaw
		_phone_pitch = receiver.orbit_pitch
		if dyaw != 0.0 or dpitch != 0.0:
			orbit_by(dyaw, dpitch)
		var dzoom := receiver.orbit_zoom / _phone_zoom
		_phone_zoom = receiver.orbit_zoom
		if dzoom != 1.0:
			zoom_by(dzoom)
	elif _phone_held:
		_phone_held = false
		if _phone_glance:
			_restore(_glance_return)


func _state() -> Dictionary:
	return {"mode": mode, "orbiting": orbiting, "looking": looking, "yaw": orbit_yaw, "pitch": orbit_pitch, "head_yaw": head_yaw, "head_pitch": head_pitch, "zoom": zoom}


func _restore(s: Dictionary) -> void:
	if s.is_empty():
		return
	orbit_yaw = s["yaw"]
	orbit_pitch = s["pitch"]
	looking = s["looking"]
	head_yaw = s["head_yaw"]
	head_pitch = s["head_pitch"]
	zoom = s["zoom"]
	if s["mode"] != mode or s["orbiting"] != orbiting:
		_change(s["mode"], s["orbiting"])


func _change(next_mode: int, next_orbit: bool) -> void:
	var blend := target != null and not _in_place(mode) and not _in_place(next_mode)
	if blend:
		var xf := target.get_global_transform_interpolated()
		_blend_from = _car_frame(xf).affine_inverse() * _unrolled_view
	mode = next_mode
	orbiting = next_orbit
	if not _in_place(mode):
		looking = false
		head_yaw = 0.0
		head_pitch = 0.0
		if not orbiting:
			zoom = 1.0
	if blend:
		_blend = 0.0
		_chase_pos = global_position
	else:
		snap()


func _in_place(m: int) -> bool:
	return m == HOOD or m == COCKPIT or m == BUMPER


func _car_frame(xf: Transform3D) -> Transform3D:
	return Transform3D(Basis.looking_at(_dir, _up), xf.origin)


func _default_pitch() -> float:
	if mode == OVERHEAD:
		return atan2(OVERHEAD_UP - ORBIT_PIVOT, OVERHEAD_BACK)
	var offset := _chase_offset()
	return atan2(offset.y - ORBIT_PIVOT, offset.x)


func _orbit_distance() -> float:
	if mode == OVERHEAD:
		return Vector2(OVERHEAD_BACK, OVERHEAD_UP - ORBIT_PIVOT).length()
	return _chase_offset().x


func _chase_offset() -> Vector2:
	if mode == DYNAMIC_CHASE:
		return Vector2(5.13, 1.49)
	if mode == FAR_CHASE:
		return Vector2(distance * 1.6, height * 1.4)
	return Vector2(distance, height)


func _head_turn() -> Basis:
	return Basis(Vector3.UP, -_head_yaw_s) * Basis(Vector3.RIGHT, -_head_pitch_s)


func _neck_offset(turn: Basis) -> Vector3:
	var back := smoothstep(1.6, 2.6, absf(_head_yaw_s))
	var lean := LOOK_BACK_LEAN * Vector3(-signf(target.cockpit().driver_eye.x), 1.0, 1.0) * back
	return turn * NECK_EYE - NECK_EYE + lean


# Mounted views ride with the body even when the visual bump stops engage.
func _body_frame(xf: Transform3D) -> Transform3D:
	if target.model() != null:
		return target.model().get_global_transform_interpolated()
	return xf.translated_local(Vector3.UP * target.tuning.ground_offset())


func _desired(xf: Transform3D, follow: float) -> Transform3D:
	if _in_place(mode):
		xf = _body_frame(xf)
	match mode:
		HOOD:
			return Transform3D(xf.basis * _head_turn(), xf * Vector3(0, 0.78 - target.visual_ground_offset(), -0.2))
		COCKPIT:
			var eye := target.cockpit().driver_eye + _head + _neck_offset(_head_turn())
			var look := Basis(Vector3.UP, _look_yaw - _head_yaw_s) * Basis(Vector3.RIGHT, target.cockpit().cockpit_pitch - _head_pitch_s)
			return Transform3D(_mounted_basis(xf) * look, xf * eye)
		BUMPER:
			var nose := Vector3(0, BUMPER_HEIGHT, -target.tuning.body_length * 0.5 - 0.03)
			return Transform3D(_mounted_basis(xf) * _head_turn(), xf * nose)
	if orbiting:
		return _orbit_transform(xf.origin)
	_chase_pos = _chase_pos.lerp(_chase_target(xf.origin), follow)
	var ahead := OVERHEAD_LOOK if mode == OVERHEAD else 3.0
	var pos := _clear_of_decks(xf.origin + _up * 0.8, _chase_pos)
	var aim := Basis.looking_at(xf.origin + _up * 0.8 + _dir * ahead - pos, _up)
	if mode == DYNAMIC_CHASE:
		aim *= Basis(Vector3.RIGHT, -0.046 + ride_bank.x * 0.34 - ride_kerb.x)
		aim *= Basis(Vector3.BACK, ride_bank.y * 0.44 + ride_kerb.y)
	return Transform3D(aim, pos)


func _look_back_transform(xf: Transform3D) -> Transform3D:
	if _in_place(mode):
		xf = _body_frame(xf)
		var tail := Vector3(0, BACKUP_HEIGHT, target.tuning.body_length * 0.5 + 0.08)
		var behind := _mounted_basis(xf) * Basis(Vector3.UP, PI) * Basis(Vector3.RIGHT, BACKUP_PITCH)
		return Transform3D(behind, xf * tail)
	var car_pos := xf.origin
	var pos: Vector3
	var look_at := car_pos + _up * 0.8
	if mode == OVERHEAD:
		pos = car_pos + _dir * OVERHEAD_BACK + _up * OVERHEAD_UP
		look_at -= _dir * OVERHEAD_LOOK
	else:
		var offset := _chase_offset()
		pos = car_pos + _dir * offset.x + _up * offset.y
		look_at -= _dir * 3.0
	if target.track != null and _up == Vector3.UP:
		pos.y = maxf(pos.y, target.track.surface_height(pos.x, pos.z) + ORBIT_GROUND_CLEARANCE)
	pos = _clear_of_decks(car_pos + _up * 0.8, pos)
	return Transform3D(Basis.looking_at(look_at - pos, _up), pos)


func _chase_target(car_pos: Vector3) -> Vector3:
	if mode == OVERHEAD:
		return car_pos - _dir * OVERHEAD_BACK + _up * OVERHEAD_UP
	var offset := _chase_offset()
	return car_pos - _dir * offset.x + _up * offset.y


# The up the external cameras want for this car pose: the sky, unless the car
# is on its wheels on a deck tilted past FLIP_START, when it leans towards the
# car's own up. In the air the camera rights itself.
func _flip_target(xf: Transform3D) -> Vector3:
	var car_up := xf.basis.y.normalized()
	var grounded := 0
	for w in target.wheels:
		if w.grounded:
			grounded += 1
	if grounded < 2:
		return Vector3.UP
	var w := smoothstep(FLIP_START, FLIP_FULL, car_up.y)
	if w <= 0.0:
		return Vector3.UP
	if car_up.dot(Vector3.UP) < -0.999:
		return car_up
	return Vector3.UP.slerp(car_up, w).normalized()


func _update_up(xf: Transform3D, delta: float) -> void:
	var want := _flip_target(xf)
	var rate := FLIP_RATE if want != Vector3.UP else FLIP_SETTLE
	if _up.dot(want) < -0.999:
		_up = (_up + _dir * 0.05).normalized()
	_up = _up.slerp(want, 1.0 - exp(-delta * rate)).normalized()
	# Back to exactly level once close, so normal driving is untouched.
	if want == Vector3.UP and _up.dot(Vector3.UP) > 0.99999:
		_up = Vector3.UP


# While the camera is tipped, a deck between the car and the camera (the far
# wall of a loop) would hide the car: bring the camera in front of it.
func _clear_of_decks(from: Vector3, pos: Vector3) -> Vector3:
	if _up == Vector3.UP or not is_inside_tree():
		return pos
	_space_ray.from = from
	_space_ray.to = pos
	_space_ray.collision_mask = Car.GROUND_LAYER | Car.WALL_LAYER
	_space_ray.exclude = [target.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(_space_ray)
	if hit.is_empty():
		return pos
	var at: Vector3 = hit.position
	return at + (from - at).normalized() * FLIP_CLEARANCE


func _orbit_transform(car_pos: Vector3) -> Transform3D:
	var pivot := car_pos + Vector3.UP * ORBIT_PIVOT
	var dist := _orbit_distance() / _zoom_s
	var back := (-_dir).rotated(Vector3.UP, -_yaw_s)
	var pos := pivot + (back * cos(_pitch_s) + Vector3.UP * sin(_pitch_s)) * dist
	if target.track != null:
		pos.y = maxf(pos.y, target.track.surface_height(pos.x, pos.z) + ORBIT_GROUND_CLEARANCE)
	return Transform3D(Basis.looking_at(pivot - pos, Vector3.UP), pos)


func _mounted_basis(xf: Transform3D) -> Basis:
	var level := Basis.looking_at(_across(-xf.basis.z, Vector3.UP, _dir), Vector3.UP)
	return level * Basis(Quaternion.IDENTITY.slerp(_tilt, TILT_FOLLOW))


func _body_tilt(xf: Transform3D) -> Quaternion:
	var level := Basis.looking_at(_across(-xf.basis.z, Vector3.UP, _dir), Vector3.UP)
	return (level.inverse() * xf.basis.orthonormalized()).get_rotation_quaternion()


func _update_head(xf: Transform3D, vel: Vector3, delta: float) -> void:
	_vel_lag = _vel_lag.lerp(vel, 1.0 - exp(-delta * HEAD_ACCEL_RATE))
	var accel := xf.basis.orthonormalized().inverse() * ((vel - _vel_lag) * HEAD_ACCEL_RATE)
	var want := (-accel * HEAD_GAIN).clamp(-HEAD_LIMIT, HEAD_LIMIT)
	_head = _head.lerp(want, 1.0 - exp(-delta * HEAD_SETTLE_RATE))
	_tilt = _tilt.slerp(_body_tilt(xf), 1.0 - exp(-delta * TILT_RATE))
	var look := clampf(target.angular_velocity.y * LOOK_INTO_TURN, -LOOK_LIMIT, LOOK_LIMIT)
	_look_yaw = lerpf(_look_yaw, look, 1.0 - exp(-delta * LOOK_RATE))


func _update_lens(spd: float, k: float) -> void:
	near = COCKPIT_NEAR if mode == COCKPIT else DEFAULT_NEAR
	var want := lerpf(base_fov, max_fov, clampf(spd / 70.0, 0.0, 1.0))
	if mode == DYNAMIC_CHASE:
		want = lerpf(50.0, 62.0, clampf(spd / 70.0, 0.0, 1.0))
	elif mode == COCKPIT:
		want = target.cockpit().cockpit_fov
	elif mode == BUMPER:
		want = lerpf(BUMPER_FOV, BUMPER_FOV + 10.0, clampf(spd / 70.0, 0.0, 1.0))
	_lens_fov = lerpf(_lens_fov, want, k)
	var next := _lens_fov
	if _in_place(mode):
		next = rad_to_deg(2.0 * atan(tan(deg_to_rad(_lens_fov) * 0.5) / _zoom_s))
	if absf(next - fov) >= LENS_DEADBAND:
		fov = next


## slerp that leaves out turns too small to see. Between two nearly equal directions the
## engine's rotation axis is too short to normalise, and it logs an error every frame.
static func _turn(from: Vector3, to: Vector3, weight: float) -> Vector3:
	return to if from.is_equal_approx(to) else from.slerp(to, weight)


# v with its component along up removed, normalised (the heading in the
# camera's ground plane); fallback where v is nearly parallel to up.
static func _across(v: Vector3, up: Vector3, fallback: Vector3) -> Vector3:
	var f := v - up * v.dot(up)
	return f.normalized() if f.length_squared() > 1e-4 else fallback
