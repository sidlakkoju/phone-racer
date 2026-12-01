class_name ChaseCamera
extends Camera3D

const MODES := ["Chase", "Far chase", "Hood", "Cockpit", "Bumper", "Overhead"]
const CHASE := 0
const FAR_CHASE := 1
const HOOD := 2
const COCKPIT := 3
const BUMPER := 4
const OVERHEAD := 5
const OVERHEAD_BACK := 18.0
const OVERHEAD_UP := 20.0
const OVERHEAD_LOOK := 10.0

const BUTTON_REAR_VIEW := 8
const BUTTON_CAMERA_RESET := 16
const BUTTON_ORBIT := 32
const BUTTON_GLANCE := 64
const BUTTON_NEXT_VIEW := 128

const ORBIT_PIVOT := 0.7
const ORBIT_PITCH_MIN := -0.1
const ORBIT_PITCH_MAX := 1.3
const ORBIT_RATE := 12.0
const ORBIT_GROUND_CLEARANCE := 0.3
const MOUSE_RADIANS := 0.006
const BLEND_TIME := 0.35

const DEFAULT_NEAR := 0.05
const COCKPIT_NEAR := 0.03
const COCKPIT_FOV := 56.0
const COCKPIT_PITCH := -0.05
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

@export var target: Car
@export var distance := 6.0
@export var height := 2.0
@export var follow_rate := 5.0
@export var base_fov := 68.0
@export var max_fov := 84.0

var mode := 0
var overhead_allowed := false
var receiver: PhoneReceiver
var orbiting := false
var orbit_yaw := 0.0
var orbit_pitch := 0.0

var _dir := Vector3.FORWARD
var _chase_pos := Vector3.ZERO
var _yaw_s := 0.0
var _pitch_s := 0.0
var _orbit_from := CHASE
var _rear_return := {}
var _glance_return := {}
var _phone_held := false
var _phone_glance := false
var _phone_yaw := 0.0
var _phone_pitch := 0.0
var _last_buttons := 0
var _mouse_button := 0
var _blend := 1.0
var _blend_from := Transform3D()
var _vel_lag := Vector3.ZERO
var _head := Vector3.ZERO
var _tilt := Quaternion.IDENTITY
var _look_yaw := 0.0
var _cabin := false
var _sun: DirectionalLight3D
var _sun_angle := 0.0


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	orbit_pitch = _default_pitch()
	snap()


func is_inside() -> bool:
	return mode == COCKPIT


func mode_name() -> String:
	return "Orbit" if orbiting else MODES[mode]


func has_cockpit() -> bool:
	return target != null and target.definition != null and target.definition.driver_eye != Vector3.ZERO


func set_target(next: Car) -> void:
	if next == target:
		return
	if target != null and is_instance_valid(target):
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
		_change(_orbit_from, false)
	elif mode != CHASE:
		_change(CHASE, false)


func orbit_by(yaw: float, pitch: float) -> void:
	if not orbiting:
		_orbit_from = mode
		orbit_yaw = 0.0
		orbit_pitch = _default_pitch()
		_yaw_s = orbit_yaw
		_pitch_s = orbit_pitch
		_rear_return = {}
		_change(FAR_CHASE if mode == FAR_CHASE else CHASE, true)
	orbit_yaw += yaw
	orbit_pitch = clampf(orbit_pitch + pitch, ORBIT_PITCH_MIN, ORBIT_PITCH_MAX)
	if absf(orbit_yaw) > TAU:
		var wrap := TAU * signf(orbit_yaw)
		orbit_yaw -= wrap
		_yaw_s -= wrap


func snap() -> void:
	_blend = 1.0
	_yaw_s = orbit_yaw
	_pitch_s = orbit_pitch
	if target == null:
		return
	var xf := target.get_global_transform_interpolated()
	_dir = _flat(-xf.basis.z, Vector3.FORWARD)
	_vel_lag = target.linear_velocity
	_head = Vector3.ZERO
	_tilt = _body_tilt(xf)
	_look_yaw = 0.0
	_chase_pos = _chase_target(xf.origin)
	global_transform = _desired(xf, 1.0)
	_update_lens(target.linear_velocity.length(), 1.0)


func _process(delta: float) -> void:
	_read_phone()
	if target == null or not is_instance_valid(target):
		return
	if mode == COCKPIT and not has_cockpit():
		set_mode(HOOD)
	var xf := target.get_global_transform_interpolated()
	var vel := target.linear_velocity
	var heading := _flat(-xf.basis.z, _dir)
	var travel := _flat(vel, heading)
	var spd := vel.length()
	var aim := heading
	if spd > 4.0 and vel.dot(heading) > 0.0:
		aim = heading.slerp(travel, 0.35)
	_dir = _dir.slerp(aim, 1.0 - exp(-delta * follow_rate)).normalized()
	_update_head(xf, vel, delta)
	var k := 1.0 - exp(-delta * ORBIT_RATE)
	_yaw_s = lerpf(_yaw_s, orbit_yaw, k)
	_pitch_s = lerpf(_pitch_s, orbit_pitch, k)
	var desired := _desired(xf, 1.0 - exp(-delta * 18.0))
	if _blend < 1.0:
		_blend = minf(_blend + delta / BLEND_TIME, 1.0)
		var from := _car_frame(xf) * _blend_from
		desired = from.interpolate_with(desired, smoothstep(0.0, 1.0, _blend))
	global_transform = desired
	_update_lens(spd, 1.0 - exp(-delta * 3.0))
	_set_cabin(mode == COCKPIT)


func _set_cabin(on: bool) -> void:
	target.set_interior_view(on)
	if on == _cabin:
		return
	_cabin = on
	if on:
		_sun = _find_sun()
		if _sun != null:
			_sun_angle = _sun.light_angular_distance
			_sun.light_angular_distance = 0.0
	elif _sun != null and is_instance_valid(_sun):
		_sun.light_angular_distance = _sun_angle
		_sun = null


func _find_sun() -> DirectionalLight3D:
	for n in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
		var light := n as DirectionalLight3D
		if light.visible and light.shadow_enabled:
			return light
	return null


func _unhandled_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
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
		_phone_glance = (buttons & BUTTON_GLANCE) != 0
		var dyaw := receiver.orbit_yaw - _phone_yaw
		var dpitch := receiver.orbit_pitch - _phone_pitch
		_phone_yaw = receiver.orbit_yaw
		_phone_pitch = receiver.orbit_pitch
		if dyaw != 0.0 or dpitch != 0.0:
			orbit_by(dyaw, dpitch)
	elif _phone_held:
		_phone_held = false
		if _phone_glance:
			_restore(_glance_return)


func _state() -> Dictionary:
	return {"mode": mode, "orbiting": orbiting, "from": _orbit_from, "yaw": orbit_yaw, "pitch": orbit_pitch}


func _restore(s: Dictionary) -> void:
	if s.is_empty():
		return
	if s["mode"] == mode and s["orbiting"] == orbiting and (not orbiting or (s["yaw"] == orbit_yaw and s["pitch"] == orbit_pitch)):
		return
	_orbit_from = s["from"]
	orbit_yaw = s["yaw"]
	orbit_pitch = s["pitch"]
	_change(s["mode"], s["orbiting"])


func _change(next_mode: int, next_orbit: bool) -> void:
	var blend := target != null and _external(mode) and _external(next_mode)
	if blend:
		var xf := target.get_global_transform_interpolated()
		_blend_from = _car_frame(xf).affine_inverse() * global_transform
	mode = next_mode
	orbiting = next_orbit
	if blend:
		_blend = 0.0
		_chase_pos = global_position
	else:
		snap()


func _external(m: int) -> bool:
	return m == CHASE or m == FAR_CHASE or m == OVERHEAD


func _car_frame(xf: Transform3D) -> Transform3D:
	return Transform3D(Basis.looking_at(_dir, Vector3.UP), xf.origin)


func _default_pitch() -> float:
	return atan2(height - ORBIT_PIVOT, distance)


func _desired(xf: Transform3D, follow: float) -> Transform3D:
	match mode:
		HOOD:
			return xf * Transform3D(Basis(), Vector3(0, 0.78, -0.2))
		COCKPIT:
			var eye := target.definition.driver_eye + Vector3(0, target.tuning.ground_offset(), 0) + _head
			var look := Basis(Vector3.UP, _look_yaw) * Basis(Vector3.RIGHT, COCKPIT_PITCH)
			return Transform3D(_mounted_basis(xf) * look, xf * eye)
		BUMPER:
			var nose := Vector3(0, target.tuning.ground_offset() + BUMPER_HEIGHT, -target.tuning.body_length * 0.5 - 0.03)
			return Transform3D(_mounted_basis(xf), xf * nose)
	if orbiting:
		return _orbit_transform(xf.origin)
	_chase_pos = _chase_pos.lerp(_chase_target(xf.origin), follow)
	var ahead := OVERHEAD_LOOK if mode == OVERHEAD else 3.0
	return Transform3D(Basis.looking_at(xf.origin + Vector3.UP * 0.8 + _dir * ahead - _chase_pos, Vector3.UP), _chase_pos)


func _chase_target(car_pos: Vector3) -> Vector3:
	if mode == OVERHEAD:
		return car_pos - _dir * OVERHEAD_BACK + Vector3.UP * OVERHEAD_UP
	var far := mode == FAR_CHASE
	return car_pos - _dir * distance * (1.6 if far else 1.0) + Vector3.UP * height * (1.4 if far else 1.0)


func _orbit_transform(car_pos: Vector3) -> Transform3D:
	var pivot := car_pos + Vector3.UP * ORBIT_PIVOT
	var dist := distance * (1.6 if mode == FAR_CHASE else 1.0)
	var back := (-_dir).rotated(Vector3.UP, -_yaw_s)
	var pos := pivot + (back * cos(_pitch_s) + Vector3.UP * sin(_pitch_s)) * dist
	if target.track != null:
		pos.y = maxf(pos.y, target.track.surface_height(pos.x, pos.z) + ORBIT_GROUND_CLEARANCE)
	return Transform3D(Basis.looking_at(pivot - pos, Vector3.UP), pos)


func _mounted_basis(xf: Transform3D) -> Basis:
	var level := Basis.looking_at(_flat(-xf.basis.z, _dir), Vector3.UP)
	return level * Basis(Quaternion.IDENTITY.slerp(_tilt, TILT_FOLLOW))


func _body_tilt(xf: Transform3D) -> Quaternion:
	var level := Basis.looking_at(_flat(-xf.basis.z, _dir), Vector3.UP)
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
	if mode == COCKPIT:
		want = COCKPIT_FOV
	elif mode == BUMPER:
		want = lerpf(BUMPER_FOV, BUMPER_FOV + 10.0, clampf(spd / 70.0, 0.0, 1.0))
	fov = lerpf(fov, want, k)


static func _flat(v: Vector3, fallback: Vector3) -> Vector3:
	var f := Vector3(v.x, 0, v.z)
	return f.normalized() if f.length_squared() > 1e-4 else fallback
