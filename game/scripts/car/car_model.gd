class_name CarModel
extends Node3D

const WHEEL_KEYS := ["fl", "fr", "rl", "rr"]
const STEERING_RATIO := 13.0
const BRAKE_ON := 0.05

var scene: Node3D
var paint_material: StandardMaterial3D
var brake_material: StandardMaterial3D
var reverse_material: StandardMaterial3D
var tail_material: StandardMaterial3D
var head_material: StandardMaterial3D
var steering_wheel: Node3D
var _steering_rest: Transform3D
var _steering_axis := Vector3.FORWARD
var _brake_lit := -1
var _reverse_lit := -1


func build(def: CarDefinition, tuning: CarTuning, wheels: Array, paint: Color) -> void:
	scene = def.model_scene().instantiate() as Node3D
	add_child(scene)
	position = Vector3(0, tuning.ground_offset(), 0)
	for i in 4:
		var w = wheels[i]
		var key: String = WHEEL_KEYS[i]
		for prefix in ["wheel_", "disc_", "branding_wheel_"]:
			var n := _find(scene, prefix + key)
			if n != null:
				_attach(n, w.spinner)
		var caliper := _find(scene, "caliper_" + key)
		if caliper != null:
			_attach(caliper, w.steered)
	steering_wheel = _find(scene, "steering_wheel")
	if steering_wheel != null:
		_steering_rest = steering_wheel.transform
		_steering_axis = _thin_axis(steering_wheel)
	if not def.show_branding:
		for n in _find_all(scene, "branding"):
			n.visible = false
	_setup_materials(paint)
	_setup_visibility()


func set_paint(color: Color) -> void:
	if paint_material != null:
		paint_material.albedo_color = color


func update(car: Car, _delta: float) -> void:
	var braking := 1 if car.input_brake > BRAKE_ON or car.hold else 0
	if braking != _brake_lit and brake_material != null:
		_brake_lit = braking
		brake_material.emission_energy_multiplier = 8.0 if braking == 1 else 0.0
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
		var light := _light_kind(mi)
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as StandardMaterial3D
			if m == null:
				continue
			var key := m.resource_name.to_lower()
			if key.begins_with("paint"):
				if paint_material == null:
					paint_material = m.duplicate() as StandardMaterial3D
					paint_material.albedo_color = paint
					paint_material.metallic = 0.6
					paint_material.roughness = 0.32
					paint_material.clearcoat_enabled = true
					paint_material.clearcoat = 1.0
					paint_material.clearcoat_roughness = 0.04
				mi.set_surface_override_material(s, paint_material)
			elif key.begins_with("lights") and light != "":
				mi.set_surface_override_material(s, _light_material(light, m))


func _light_kind(mi: MeshInstance3D) -> String:
	for kind in ["light_brake", "light_reverse", "light_tail", "light_head"]:
		if String(mi.name).begins_with(kind):
			return kind
	return ""


func _light_material(kind: String, base: StandardMaterial3D) -> StandardMaterial3D:
	match kind:
		"light_brake":
			if brake_material == null:
				brake_material = _lamp(base, Color(0.45, 0.02, 0.02), Color(1.0, 0.04, 0.02), 0.0)
			return brake_material
		"light_reverse":
			if reverse_material == null:
				reverse_material = _lamp(base, Color(0.6, 0.6, 0.6), Color(1.0, 1.0, 0.95), 0.0)
			return reverse_material
		"light_tail":
			if tail_material == null:
				tail_material = _lamp(base, Color(0.5, 0.02, 0.02), Color(1.0, 0.05, 0.03), 1.6)
			return tail_material
		_:
			if head_material == null:
				head_material = _lamp(base, Color(0.9, 0.92, 0.95), Color(1.0, 0.98, 0.92), 2.5)
			return head_material


func _lamp(base: StandardMaterial3D, albedo: Color, glow: Color, energy: float) -> StandardMaterial3D:
	var m := base.duplicate() as StandardMaterial3D
	m.albedo_color = albedo
	m.emission_enabled = true
	m.emission = glow
	m.emission_energy_multiplier = energy
	m.roughness = 0.2
	return m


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


func _thin_axis(n: Node3D) -> Vector3:
	var mi := n as MeshInstance3D
	if mi == null or mi.mesh == null:
		return n.transform.basis.z.normalized()
	var size := mi.mesh.get_aabb().size
	var local := Vector3.RIGHT
	if size.y <= size.x and size.y <= size.z:
		local = Vector3.UP
	elif size.z <= size.x and size.z <= size.y:
		local = Vector3.BACK
	return (n.transform.basis * local).normalized()


func _setup_visibility() -> void:
	for mi in _meshes(scene):
		var n := String(mi.name)
		var no_shadow := n.begins_with("interior") or n.begins_with("steering") or n.begins_with("glass") or n.begins_with("branding") or n.begins_with("light_") or n.begins_with("disc_") or n.begins_with("caliper_") or n.begins_with("body_under")
		if no_shadow:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var reach := 0.0
		if n.begins_with("interior") or n.begins_with("steering"):
			reach = 45.0
		elif n.begins_with("branding") or n.begins_with("caliper_") or n.begins_with("disc_"):
			reach = 70.0
		elif n.begins_with("body_under") or n.begins_with("light_reverse"):
			reach = 120.0
		if reach > 0.0:
			mi.visibility_range_end = reach
			mi.visibility_range_end_margin = reach * 0.1
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
