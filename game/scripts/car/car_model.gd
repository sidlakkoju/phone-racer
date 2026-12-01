class_name CarModel
extends Node3D

const WHEEL_KEYS := ["fl", "fr", "rl", "rr"]
const STEERING_RATIO := 9.5
const BRAKE_ON := 0.05

var scene: Node3D
var paint_material: StandardMaterial3D
var brake_material: StandardMaterial3D
var reverse_material: StandardMaterial3D
var steering_wheel: Node3D
var _steering_rest: Transform3D
var _steering_axis := Vector3.FORWARD
var _brake_lit := -1
var _reverse_lit := -1


func build(def: CarDefinition, tuning: CarTuning, wheels: Array, paint: Color) -> void:
	scene = def.model.instantiate() as Node3D
	add_child(scene)
	position = Vector3(0, tuning.ground_offset(), 0)
	for i in 4:
		var w = wheels[i]
		var key: String = WHEEL_KEYS[i]
		for prefix in ["wheel_", "disc_"]:
			var n := _find(scene, prefix + key)
			if n != null:
				_attach(n, w.spinner)
		var caliper := _find(scene, "caliper_" + key)
		if caliper != null:
			_attach(caliper, w.steered)
	steering_wheel = _find(scene, "steering_wheel")
	if steering_wheel != null:
		_steering_rest = steering_wheel.transform
		_steering_axis = _steering_rest.basis.y.normalized()
	if not def.show_branding:
		for n in _find_all(scene, "branding"):
			n.visible = false
	_setup_materials(paint)


func set_paint(color: Color) -> void:
	if paint_material != null:
		paint_material.albedo_color = color


func update(car: Car, _delta: float) -> void:
	var braking := 1 if car.input_brake > BRAKE_ON or car.hold else 0
	if braking != _brake_lit and brake_material != null:
		_brake_lit = braking
		brake_material.emission_energy_multiplier = 6.0 if braking == 1 else 0.0
	var reversing := 1 if car.gear < 0 else 0
	if reversing != _reverse_lit and reverse_material != null:
		_reverse_lit = reversing
		reverse_material.emission_energy_multiplier = 4.0 if reversing == 1 else 0.0
	if steering_wheel != null:
		var angle := car.steer_angle * STEERING_RATIO
		steering_wheel.transform = Transform3D(Basis(_steering_axis, angle) * _steering_rest.basis, _steering_rest.origin)


func _attach(n: Node3D, parent: Node3D) -> void:
	var basis := n.global_transform.basis
	n.get_parent().remove_child(n)
	parent.add_child(n)
	n.transform = Transform3D(parent.global_transform.basis.inverse() * basis, Vector3.ZERO)


func _setup_materials(paint: Color) -> void:
	for mi in _meshes(scene):
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as StandardMaterial3D
			if m == null:
				continue
			var key := m.resource_name.to_lower()
			if key.begins_with("paint"):
				if paint_material == null:
					paint_material = m.duplicate() as StandardMaterial3D
					paint_material.albedo_color = paint
					paint_material.clearcoat_enabled = true
					paint_material.clearcoat = 1.0
					paint_material.clearcoat_roughness = 0.03
				mi.set_surface_override_material(s, paint_material)
			elif key.begins_with("light_brake") or (key.begins_with("lights") and mi.name.begins_with("light_brake")):
				if brake_material == null:
					brake_material = m.duplicate() as StandardMaterial3D
					brake_material.emission_enabled = true
					brake_material.emission = Color(1.0, 0.05, 0.03)
					brake_material.emission_energy_multiplier = 0.0
				mi.set_surface_override_material(s, brake_material)
			elif key.begins_with("light_reverse") or (key.begins_with("lights") and mi.name.begins_with("light_reverse")):
				if reverse_material == null:
					reverse_material = m.duplicate() as StandardMaterial3D
					reverse_material.emission_enabled = true
					reverse_material.emission = Color(1.0, 1.0, 0.95)
					reverse_material.emission_energy_multiplier = 0.0
				mi.set_surface_override_material(s, reverse_material)


func _meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			out.append(mi)
	return out


func _find(root: Node, prefix: String) -> Node3D:
	var all := _find_all(root, prefix)
	return all[0] if not all.is_empty() else null


func _find_all(root: Node, prefix: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n in root.find_children(prefix + "*", "Node3D", true, false):
		out.append(n as Node3D)
	return out
