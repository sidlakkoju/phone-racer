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
const OUT_HEADER := 20
const OUT_WHEEL := 24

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

var visuals := true
var _since_shift := 0.0
var _reverse_timer := 0.0

var _core := NativeCar.new()
var _bound_track: RaceTrack
var _inputs := PackedFloat64Array()
var _hits := PackedFloat64Array()
var _last_out := PackedFloat64Array()
var _ray := PhysicsRayQueryParameters3D.new()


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
	_inputs.resize(10)
	_hits.resize(28)
	_ray.collision_mask = GROUND_LAYER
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
	_core.set_tuning(tuning)


func downforce_kg() -> Vector2:
	return _core.aero_load() / 9.81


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
	_core.reset()
	reset_physics_interpolation()


func _physics_process(delta: float) -> void:
	if track != _bound_track:
		_bound_track = track
		_core.set_track(track.native if track else null)
	_cast_wheels()
	_inputs[0] = input_steer
	_inputs[1] = input_throttle
	_inputs[2] = input_brake
	_inputs[3] = 1.0 if hold else 0.0
	_inputs[4] = draft
	_inputs[5] = gear
	for i in 4:
		_inputs[6 + i] = wheels[i].spin
	var o := _core.step(delta, global_transform, linear_velocity, angular_velocity, center_of_mass, _inputs, _hits)
	apply_central_force(Vector3(o[0], o[1], o[2]))
	apply_torque(Vector3(o[3], o[4], o[5]))
	_last_out = o
	_mirror(o)
	if visuals:
		_update_wheel_visuals(delta)


func _mirror(o: PackedFloat64Array) -> void:
	gear = int(o[6])
	engine_rpm = o[7]
	speed = o[8]
	steer_angle = o[9]
	body_slip = o[10]
	tc_active = o[11] > 0.5
	abs_active = o[12] > 0.5
	limiter = o[13] > 0.5
	shifting = o[14]
	engine_load = o[15]
	shift_count = int(o[16])
	last_shift_up = o[17] > 0.5
	_since_shift = o[18]
	_reverse_timer = o[19]
	for i in 4:
		var w := wheels[i]
		var b := OUT_HEADER + i * OUT_WHEEL
		w.grounded = o[b] > 0.5
		w.compression = o[b + 1]
		w.prev_compression = o[b + 2]
		w.compression_rate = o[b + 3]
		w.load = o[b + 4]
		w.spin = o[b + 5]
		w.slip_ratio = o[b + 6]
		w.slip_angle = o[b + 7]
		w.grip_usage = o[b + 8]
		w.fx = o[b + 9]
		w.fy = o[b + 10]
		w.drive_torque = o[b + 11]
		w.brake_torque = o[b + 12]
		w.tc_cut = o[b + 13]
		w.abs_cut = o[b + 14]
		w.surface = o[b + 15]
		w.surface_kind = int(o[b + 16])
		w.track_hint = int(o[b + 17])
		w.contact = Vector3(o[b + 18], o[b + 19], o[b + 20])
		w.normal = Vector3(o[b + 21], o[b + 22], o[b + 23])


func capture_state() -> Array:
	return [global_transform, linear_velocity, angular_velocity, input_steer, input_throttle, input_brake, hold, draft, _last_out.duplicate()]


func save_state(frame: int, capacity: int) -> void:
	_core.save_state(frame, capacity)


func restore_state(frame: int, s: Array) -> void:
	_core.load_state(frame)
	global_transform = s[0]
	linear_velocity = s[1]
	angular_velocity = s[2]
	input_steer = s[3]
	input_throttle = s[4]
	input_brake = s[5]
	hold = s[6]
	draft = s[7]
	_last_out = s[8]
	if _last_out.size() > 0:
		_mirror(_last_out)
	reset_physics_interpolation()
	if visuals:
		_update_wheel_visuals(0.0)


func show_state(xform: Transform3D, s: Array) -> void:
	global_transform = xform
	var o: PackedFloat64Array = s[8]
	if o.size() > 0:
		_mirror(o)
	reset_physics_interpolation()
	if visuals:
		_update_wheel_visuals(0.0)


func _cast_wheels() -> void:
	var space := get_world_3d().direct_space_state
	var xform := global_transform
	var up := xform.basis.y
	var reach := tuning.rest_length + WHEEL_RADIUS
	for i in 4:
		var origin := xform * wheels[i].mount
		_ray.from = origin
		_ray.to = origin - up * reach
		var hit := space.intersect_ray(_ray)
		var b := i * 7
		if hit.is_empty():
			_hits[b] = 0.0
			continue
		var p: Vector3 = hit.position
		var n: Vector3 = hit.normal
		_hits[b] = 1.0
		_hits[b + 1] = p.x
		_hits[b + 2] = p.y
		_hits[b + 3] = p.z
		_hits[b + 4] = n.x
		_hits[b + 5] = n.y
		_hits[b + 6] = n.z


static func torque_at(t: CarTuning, rpm: float) -> float:
	var f: float
	if rpm <= t.peak_torque_rpm:
		f = lerpf(0.55, 1.0, smoothstep(t.idle_rpm, t.peak_torque_rpm, rpm))
	else:
		f = lerpf(1.0, 0.78, clampf((rpm - t.peak_torque_rpm) / (t.redline_rpm - t.peak_torque_rpm), 0.0, 1.0))
	return t.peak_torque * f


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
