class_name Car
extends RigidBody3D

const WHEEL_RADIUS := 0.33
const WHEEL_WIDTH := 0.24
const WHEEL_INERTIA := 1.2
const HALF_TRACK := 0.80
const AXLE_FRONT := -1.35
const AXLE_REAR := 1.35
const MOUNT_Y := 0.12
const BODY_SIZE := Vector3(1.8, 0.4, 4.2)
const AIR_DENSITY := 1.225
const NOMINAL_LOAD := 3500.0
const TUNING_PATH := "res://tuning/car_tuning.tres"
const GROUND_LAYER := 1
const CAR_LAYER := 2
const TOW_ACCEL := 2.2
const TOW_FULL_SPEED := 50.0

class Wheel:
	var mount: Vector3
	var front: bool
	var left: bool
	var driven: bool
	var grounded := false
	var compression := 0.0
	var prev_compression := 0.0
	var contact := Vector3.ZERO
	var normal := Vector3.UP
	var load := 0.0
	var spin := 0.0
	var spin_angle := 0.0
	var slip_ratio := 0.0
	var slip_angle := 0.0
	var grip_usage := 0.0
	var fx := 0.0
	var fy := 0.0
	var drive_torque := 0.0
	var brake_torque := 0.0
	var tc_cut := 0.0
	var abs_cut := 0.0
	var track_hint := -1
	var surface := 1.0
	var surface_kind := 0
	var compression_rate := 0.0
	var pivot: Node3D
	var spinner: Node3D

@export var tuning: CarTuning
@export var body_color := Color(0.85, 0.2, 0.15)

var track: RaceTrack

var input_steer := 0.0
var input_throttle := 0.0
var input_brake := 0.0
var hold := false
var draft := 0.0

var contact_count := 0
var contact_speed := 0.0
var contact_log: Array = []

var wheels: Array[Wheel] = []
var gear := 1
var engine_rpm := 900.0
var speed := 0.0
var steer_angle := 0.0
var body_slip := 0.0
var tc_active := false
var abs_active := false
var limiter := false
var shifting := 0.0
var engine_load := 0.0
var shift_count := 0
var last_shift_up := true

var _reverse_timer := 0.0
var _since_shift := 0.0


func _ready() -> void:
	if tuning == null:
		tuning = load(TUNING_PATH) if ResourceLoader.exists(TUNING_PATH) else CarTuning.new()
	can_sleep = false
	continuous_cd = true
	collision_layer = CAR_LAYER
	collision_mask = GROUND_LAYER | CAR_LAYER
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.0
	var material := PhysicsMaterial.new()
	material.friction = 0.4
	physics_material_override = material
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = BODY_SIZE
	shape.shape = box
	add_child(shape)
	_build_body_visuals()
	for i in 4:
		var w := Wheel.new()
		w.front = i < 2
		w.left = i % 2 == 0
		w.driven = not w.front
		w.mount = Vector3(-HALF_TRACK if w.left else HALF_TRACK, MOUNT_Y, AXLE_FRONT if w.front else AXLE_REAR)
		_build_wheel_visual(w)
		wheels.append(w)
	apply_tuning()


func _on_body_entered(body: Node) -> void:
	if body is Car:
		contact_count += 1
		contact_speed = (linear_velocity - (body as Car).linear_velocity).length()
		if contact_log.size() < 2048:
			contact_log.append(body)


func apply_tuning() -> void:
	mass = tuning.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, tuning.com_height, -tuning.com_forward)


func reset_to(xform: Transform3D) -> void:
	global_transform = xform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	for w in wheels:
		w.spin = 0.0
		w.compression = 0.0
		w.prev_compression = 0.0
		w.tc_cut = 0.0
		w.abs_cut = 0.0
	gear = 1
	steer_angle = 0.0
	shifting = 0.0
	hold = false
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	var t := tuning
	var basis := global_transform.basis
	var up := basis.y
	var fwd := -basis.z
	var vel := linear_velocity
	speed = vel.dot(fwd)
	_update_steering(delta, vel, basis)
	_update_gearbox(delta)
	_update_suspension(delta, up)
	_update_drivetrain()
	_update_tires(delta, up, fwd, vel)
	var drag := -vel * vel.length() * 0.5 * AIR_DENSITY * t.drag_area * (1.0 - draft)
	var downforce := -up * 0.5 * AIR_DENSITY * t.downforce_area * speed * speed
	var tow := TOW_ACCEL * draft * clampf(speed * speed / (TOW_FULL_SPEED * TOW_FULL_SPEED), 0.0, 1.0)
	apply_central_force(drag + downforce + (-basis.z) * mass * tow)
	_update_wheel_visuals(delta)


func _update_steering(delta: float, vel: Vector3, basis: Basis) -> void:
	var t := tuning
	var spd := vel.length()
	var lock := deg_to_rad(lerpf(t.max_steer_deg, t.high_speed_steer_deg, clampf(spd / t.steer_speed_ref, 0.0, 1.0)))
	var vf := vel.dot(-basis.z)
	var vr := vel.dot(basis.x)
	body_slip = atan2(vr, absf(vf)) if spd > 3.0 else 0.0
	var target := input_steer * lock
	if vf > 0.0:
		target += t.countersteer_assist * clampf((spd - 5.0) / 10.0, 0.0, 1.0) * body_slip
	var max_lock := deg_to_rad(t.max_steer_deg)
	target = clampf(target, -max_lock, max_lock)
	steer_angle = lerpf(steer_angle, target, 1.0 - exp(-delta / maxf(t.steer_smoothing, 0.001)))


func _wheel_rpm() -> float:
	var driven_spin := (wheels[2].spin + wheels[3].spin) * 0.5
	return driven_spin * _ratio() * tuning.final_drive * 60.0 / TAU


func _ratio() -> float:
	if gear < 0:
		return -tuning.reverse_ratio
	return tuning.gear_ratios[clampi(gear - 1, 0, tuning.gear_ratios.size() - 1)]


func _pedals() -> Vector2:
	if gear < 0:
		return Vector2(input_brake, input_throttle)
	return Vector2(input_throttle, input_brake)


func _update_gearbox(delta: float) -> void:
	var t := tuning
	shifting = maxf(shifting - delta, 0.0)
	_since_shift += delta
	var stopped := absf(speed) * 3.6 < t.reverse_engage_kmh
	if hold:
		gear = 1
		_reverse_timer = 0.0
		return
	if gear >= 1 and stopped and input_brake > 0.3 and input_throttle < 0.05:
		_reverse_timer += delta
		if _reverse_timer > 0.35:
			gear = -1
			_reverse_timer = 0.0
		return
	if gear == -1 and stopped and input_throttle > 0.3 and input_brake < 0.05:
		_reverse_timer += delta
		if _reverse_timer > 0.2:
			gear = 1
			_reverse_timer = 0.0
		return
	_reverse_timer = 0.0
	if gear < 1 or shifting > 0.0:
		return
	var road_rpm := absf(speed) / WHEEL_RADIUS * _ratio() * t.final_drive * 60.0 / TAU
	var rpm := minf(_wheel_rpm(), road_rpm * 1.08)
	if rpm > t.shift_up_rpm and gear < t.gear_ratios.size():
		gear += 1
		shifting = t.shift_time
		_since_shift = 0.0
		shift_count += 1
		last_shift_up = true
	elif gear > 1 and _since_shift > 1.0:
		var down_rpm := t.shift_down_rpm * (1.25 if input_throttle > 0.8 else 1.0)
		var next_rpm := rpm * t.gear_ratios[gear - 2] / t.gear_ratios[gear - 1]
		if rpm < down_rpm and next_rpm < t.shift_up_rpm * 0.85:
			gear -= 1
			shifting = t.shift_time * 0.7
			_since_shift = 0.0
			shift_count += 1
			last_shift_up = false


func _torque_curve(rpm: float) -> float:
	return torque_at(tuning, rpm)


static func torque_at(t: CarTuning, rpm: float) -> float:
	var f: float
	if rpm <= t.peak_torque_rpm:
		f = lerpf(0.55, 1.0, smoothstep(t.idle_rpm, t.peak_torque_rpm, rpm))
	else:
		f = lerpf(1.0, 0.78, clampf((rpm - t.peak_torque_rpm) / (t.redline_rpm - t.peak_torque_rpm), 0.0, 1.0))
	return t.peak_torque * f


func _update_suspension(delta: float, up: Vector3) -> void:
	var t := tuning
	var space := get_world_3d().direct_space_state
	var reach := t.rest_length + WHEEL_RADIUS
	for w in wheels:
		var origin := global_transform * w.mount
		var query := PhysicsRayQueryParameters3D.create(origin, origin - up * reach)
		query.collision_mask = GROUND_LAYER
		var hit := space.intersect_ray(query)
		w.prev_compression = w.compression
		if hit.is_empty():
			w.grounded = false
			w.compression = 0.0
			continue
		w.grounded = true
		w.contact = hit.position
		w.normal = hit.normal
		w.compression = clampf(reach - (origin - w.contact).dot(up), 0.0, t.max_compression + 0.06)
	for axle in [[0, 1], [2, 3]]:
		var l: Wheel = wheels[axle[0]]
		var r: Wheel = wheels[axle[1]]
		var bar := (t.anti_roll_front if l.front else t.anti_roll_rear) * (l.compression - r.compression)
		for w: Wheel in [l, r]:
			if not w.grounded:
				w.load = 0.0
				continue
			var k := t.spring_front if w.front else t.spring_rear
			var rate := (w.compression - w.prev_compression) / delta
			w.compression_rate = rate
			var force := k * w.compression + (t.damper_bump if rate > 0.0 else t.damper_rebound) * rate
			if w.compression > t.max_compression:
				force += k * 12.0 * (w.compression - t.max_compression)
			force += bar if w.left else -bar
			w.load = maxf(force, 0.0)
			apply_force(up * w.load, w.contact - global_position)


func _update_drivetrain() -> void:
	var t := tuning
	var pedals := _pedals()
	var throttle := pedals.x
	var brake := pedals.y
	if hold:
		brake = 1.0
	var wheel_rpm := absf(_wheel_rpm())
	var clutch_rpm := lerpf(t.idle_rpm, t.launch_rpm, throttle)
	engine_rpm = minf(maxf(wheel_rpm, clutch_rpm), t.redline_rpm * 1.02)
	limiter = wheel_rpm >= t.redline_rpm
	var torque := 0.0
	if hold:
		limiter = false
	elif shifting <= 0.0 and not limiter:
		if throttle > 0.01:
			torque = _torque_curve(engine_rpm) * throttle
		elif wheel_rpm > t.idle_rpm:
			torque = -t.engine_braking * clampf(wheel_rpm / t.redline_rpm, 0.0, 1.0)
	engine_load = torque / t.peak_torque
	var axle_torque := torque * _ratio() * t.final_drive * t.drivetrain_efficiency
	var rl := wheels[2]
	var rr := wheels[3]
	var lock_limit := t.lsd_preload + absf(axle_torque) * 0.5
	var lock := clampf((rl.spin - rr.spin) * t.lsd_stiffness, -lock_limit, lock_limit)
	rl.drive_torque = axle_torque * 0.5 - lock
	rr.drive_torque = axle_torque * 0.5 + lock
	wheels[0].drive_torque = 0.0
	wheels[1].drive_torque = 0.0
	tc_active = false
	abs_active = false
	var direction := signf(_ratio())
	var tc_on := t.tc_enabled > 0.5 and absf(speed) * 3.6 > t.tc_min_speed
	for w in wheels:
		if w.driven:
			var pushing := w.drive_torque * direction > 0.0 and w.slip_ratio * direction > t.peak_slip_ratio * 0.3
			var spinning := pushing and (w.slip_ratio * direction > t.peak_slip_ratio * t.tc_slip_limit or w.grip_usage > t.tc_slip_limit)
			w.tc_cut = move_toward(w.tc_cut, 1.0 if spinning and tc_on else 0.0, 0.12 if spinning else 0.05)
			w.drive_torque *= 1.0 - 0.85 * w.tc_cut
			tc_active = tc_active or w.tc_cut > 0.1
		var share := t.brake_bias_front if w.front else 1.0 - t.brake_bias_front
		var locking := absf(w.slip_ratio) > t.peak_slip_ratio * 1.3 and brake > 0.05
		w.abs_cut = move_toward(w.abs_cut, 1.0 if locking and t.abs_enabled > 0.5 else 0.0, 0.25 if locking else 0.08)
		w.brake_torque = t.brake_torque * share * 0.5 * brake * (1.0 - 0.75 * w.abs_cut)
		abs_active = abs_active or w.abs_cut > 0.1


func _update_tires(delta: float, up: Vector3, fwd_body: Vector3, vel: Vector3) -> void:
	var t := tuning
	var com := global_transform * center_of_mass
	var peak_angle_tan := tan(deg_to_rad(t.peak_slip_angle_deg))
	var a := delta / WHEEL_INERTIA
	for w in wheels:
		var resist := w.brake_torque + t.rolling_resistance * w.load * WHEEL_RADIUS
		w.fx = 0.0
		w.fy = 0.0
		if not w.grounded or w.load <= 0.0:
			w.spin = _resisted_spin(w.spin + a * w.drive_torque, w.spin + a * (w.drive_torque - signf(w.spin + a * w.drive_torque) * resist))
			w.slip_ratio = 0.0
			w.slip_angle = 0.0
			w.grip_usage = 0.0
			continue
		var steer := steer_angle if w.front else 0.0
		var heading := fwd_body.rotated(up, -steer)
		var n := w.normal
		var f := (heading - n * heading.dot(n)).normalized()
		var right := f.cross(n)
		var v := vel + angular_velocity.cross(w.contact - com)
		var vx := v.dot(f)
		var vy := v.dot(right)
		var floor_v := maxf(absf(vx), t.low_speed_slip_floor)
		if track:
			w.track_hint = track.nearest(w.contact, w.track_hint)
			w.surface = track.surface_grip(w.contact, w.track_hint)
			w.surface_kind = track.surface_kind(w.contact, w.track_hint)
		var grip := t.tire_grip * (1.0 if w.front else t.rear_grip_scale) * w.surface
		grip *= pow(maxf(w.load, 100.0) / NOMINAL_LOAD, t.load_sensitivity - 1.0)
		var fmax := grip * w.load
		var sy := (vy / floor_v) / peak_angle_tan
		var sx_prev := ((w.spin * WHEEL_RADIUS - vx) / floor_v) / t.peak_slip_ratio
		var stiffness := fmax * _tire_gain(sqrt(sx_prev * sx_prev + sy * sy)) / t.peak_slip_ratio
		var c := stiffness * WHEEL_RADIUS / floor_v
		var denom := 1.0 + a * c * WHEEL_RADIUS
		var unresisted := (w.spin + a * (w.drive_torque + c * vx)) / denom
		var resisted := (w.spin + a * (w.drive_torque - signf(unresisted) * resist + c * vx)) / denom
		w.spin = _resisted_spin(unresisted, resisted)
		var sx := ((w.spin * WHEEL_RADIUS - vx) / floor_v) / t.peak_slip_ratio
		var s := sqrt(sx * sx + sy * sy)
		var gain := fmax * _tire_gain(s)
		w.fx = gain * sx
		w.fy = -gain * sy
		w.slip_ratio = sx * t.peak_slip_ratio
		w.slip_angle = atan(vy / floor_v)
		w.grip_usage = s
		apply_force(f * w.fx + right * w.fy, w.contact - global_position)


static func _resisted_spin(unresisted: float, resisted: float) -> float:
	if signf(resisted) != signf(unresisted):
		return 0.0
	return resisted


func _tire_gain(s: float) -> float:
	var c := tuning.tire_falloff
	var b := tan(PI / (2.0 * c))
	if s < 1e-4:
		return c * b
	return sin(c * atan(b * s)) / s


func _build_body_visuals() -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = body_color
	paint.metallic = 0.3
	paint.roughness = 0.35
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.08, 0.09, 0.1)
	dark.roughness = 0.2
	_add_box(BODY_SIZE, Vector3.ZERO, paint)
	_add_box(Vector3(1.5, 0.42, 2.0), Vector3(0, 0.41, 0.25), dark)
	_add_box(Vector3(1.6, 0.05, 0.3), Vector3(0, 0.22, -1.95), dark)


func _add_box(box_size: Vector3, pos: Vector3, material: Material) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = box_size
	box.material = material
	mesh.mesh = box
	mesh.position = pos
	add_child(mesh)


func _build_wheel_visual(w: Wheel) -> void:
	var tire := StandardMaterial3D.new()
	tire.albedo_color = Color(0.12, 0.12, 0.13)
	tire.roughness = 0.9
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color(0.75, 0.76, 0.78)
	rim.metallic = 0.8
	rim.roughness = 0.3
	w.pivot = Node3D.new()
	w.pivot.position = w.mount - Vector3(0, tuning.rest_length if tuning else 0.3, 0)
	add_child(w.pivot)
	w.spinner = Node3D.new()
	w.pivot.add_child(w.spinner)
	var tire_mesh := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = WHEEL_RADIUS
	cylinder.bottom_radius = WHEEL_RADIUS
	cylinder.height = WHEEL_WIDTH
	cylinder.material = tire
	tire_mesh.mesh = cylinder
	tire_mesh.rotation.z = PI / 2
	w.spinner.add_child(tire_mesh)
	var spoke := MeshInstance3D.new()
	var spoke_box := BoxMesh.new()
	spoke_box.size = Vector3(WHEEL_WIDTH + 0.02, WHEEL_RADIUS * 1.5, 0.08)
	spoke_box.material = rim
	spoke.mesh = spoke_box
	w.spinner.add_child(spoke)


func _update_wheel_visuals(delta: float) -> void:
	for w in wheels:
		w.spin_angle = wrapf(w.spin_angle + w.spin * delta, -PI, PI)
		w.pivot.position = w.mount - Vector3(0, tuning.rest_length - w.compression, 0)
		w.pivot.rotation.y = -steer_angle if w.front else 0.0
		w.spinner.rotation.x = -w.spin_angle
