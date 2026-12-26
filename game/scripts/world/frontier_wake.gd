class_name FrontierWake
extends Node
## Rings, foam and the bow wave that cars leave on the water, drawn by the water's own
## shader (frontier_water.gdshader). Each place a car has pushed the water sends out one
## ring. Those of a moving car add up to the V of its wake. Costs the shader one box test
## while nothing is in the water.

const DROPS := 28
const LITE_DROPS := 12
const HULLS := 4
## Seconds a ring is worth drawing.
const LIFE := 6.0
const RING_SPEED := 1.7

var _drops := PackedVector4Array()
var _born := PackedFloat32Array()
var _hulls := {}
var _next := 0
var _clock := 0.0
var _last := {}
var _live := false
var _materials: Array[ShaderMaterial] = []


func _init(water: ShaderMaterial) -> void:
	name = "Wake"
	_materials.append(water)


func _ready() -> void:
	var most := DROPS if Graphics.realistic() else LITE_DROPS
	_drops.resize(DROPS)
	_born.resize(most)
	_born.fill(-100.0)
	_send(0)


## `strength` runs from 0 to 1.
func drop(car: Car, strength: float) -> void:
	var p := car.global_position - car.global_basis.z * car.tuning.body_length * 0.3 * signf(car.speed)
	_drops[_next] = Vector4(p.x, p.z, _clock, strength)
	_born[_next] = _clock
	_next = (_next + 1) % _born.size()
	_last[car.get_instance_id()] = _clock


func quiet_for(car: Car) -> float:
	return _clock - float(_last.get(car.get_instance_id(), -100.0))


## A car standing or moving in the water this frame.
func hull(car: Car) -> void:
	_hulls[car] = true


func clear() -> void:
	_born.fill(-100.0)
	_hulls.clear()


func _process(delta: float) -> void:
	_clock += delta
	var box := Rect2()
	var count := 0
	for i in _born.size():
		var age := _clock - _born[i]
		if age > LIFE:
			_drops[i] = Vector4(0, 0, 0, 0)
			continue
		var at := Rect2(_drops[i].x, _drops[i].y, 0, 0).grow(3.0 + RING_SPEED * age * 1.3)
		box = at if count == 0 else box.merge(at)
		count += 1
	var at := PackedVector4Array()
	var size := PackedVector4Array()
	var lean := PackedVector4Array()
	for car: Variant in _hulls:
		if not is_instance_valid(car) or at.size() >= HULLS:
			continue
		var p: Vector3 = car.global_transform.origin
		var fwd := Vector2(-car.global_basis.z.x, -car.global_basis.z.z).normalized()
		at.append(Vector4(p.x, p.z, fwd.x, fwd.y))
		size.append(Vector4(car.tuning.body_width * 0.5, car.tuning.body_length * 0.5, car.speed, clampf(car.afloat * 6.0, 0.0, 1.0) * (1.0 - smoothstep(0.55, 0.8, car.flooded))))
		# The floor's height over the water, and how it rises forward and to the right.
		var basis_: Basis = car.global_basis
		lean.append(Vector4(p.y - 0.28 * basis_.y.y - NativeFrontier.water_level(), -basis_.z.y, basis_.x.y, basis_.y.y))
		var round_ := Rect2(p.x, p.z, 0, 0).grow(6.0)
		box = round_ if count == 0 else box.merge(round_)
		count += 1
	_hulls.clear()
	if count == 0 and not _live:
		return
	_live = count > 0
	for m in _materials:
		m.set_shader_parameter("wake_now", _clock)
		m.set_shader_parameter("wake_box", Vector4(box.position.x, box.position.y, box.end.x, box.end.y))
		m.set_shader_parameter("wake_drops", _drops)
		if not at.is_empty():
			at.resize(HULLS)
			size.resize(HULLS)
			lean.resize(HULLS)
			m.set_shader_parameter("hull_lean", lean)
			m.set_shader_parameter("hull_at", at)
			m.set_shader_parameter("hull_size", size)
		m.set_shader_parameter("hulls", _count(size))
	if count == 0:
		_send(0)


func _count(size: PackedVector4Array) -> int:
	var n := 0
	for s in size:
		n += int(s.x > 0.0)
	return n


func _send(hulls: int) -> void:
	for m in _materials:
		m.set_shader_parameter("wake_box", Vector4(1e9, 1e9, 1e9, 1e9))
		m.set_shader_parameter("hulls", hulls)
