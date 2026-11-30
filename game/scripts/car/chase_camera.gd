class_name ChaseCamera
extends Camera3D

const MODES := ["Chase", "Far chase", "Hood"]

@export var target: Car
@export var distance := 6.0
@export var height := 2.0
@export var follow_rate := 5.0
@export var base_fov := 68.0
@export var max_fov := 84.0

var mode := 0

var _dir := Vector3.FORWARD


func _ready() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	snap()


func cycle_mode() -> void:
	mode = (mode + 1) % MODES.size()
	snap()


func snap() -> void:
	if target:
		_dir = _flat(-target.global_transform.basis.z, Vector3.FORWARD)
		_place(target.global_transform, 1.0)


func _process(delta: float) -> void:
	if target == null:
		return
	var xf := target.get_global_transform_interpolated()
	var vel := target.linear_velocity
	var heading := _flat(-xf.basis.z, _dir)
	var travel := _flat(vel, heading)
	var spd := vel.length()
	var aim := heading
	if spd > 4.0 and vel.dot(heading) > 0.0:
		aim = heading.slerp(travel, 0.35)
	_dir = _dir.slerp(aim, 1.0 - exp(-delta * follow_rate)).normalized()
	_place(xf, 1.0 - exp(-delta * 18.0))
	fov = lerpf(fov, lerpf(base_fov, max_fov, clampf(spd / 70.0, 0.0, 1.0)), 1.0 - exp(-delta * 3.0))


func _place(xf: Transform3D, blend: float) -> void:
	if mode == 2:
		global_transform = xf * Transform3D(Basis(), Vector3(0, 0.78, -0.2))
		return
	var dist := distance * (1.6 if mode == 1 else 1.0)
	var h := height * (1.4 if mode == 1 else 1.0)
	var car_pos := xf.origin
	var desired := car_pos - _dir * dist + Vector3.UP * h
	global_position = global_position.lerp(desired, blend)
	look_at(car_pos + Vector3.UP * 0.8 + _dir * 3.0, Vector3.UP)


static func _flat(v: Vector3, fallback: Vector3) -> Vector3:
	var f := Vector3(v.x, 0, v.z)
	return f.normalized() if f.length_squared() > 1e-4 else fallback
