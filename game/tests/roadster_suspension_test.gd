extends SceneTree
## PHONE_RACER_PORT=0 godot --headless --path game --script res://tests/roadster_suspension_test.gd

# The headless dummy renderer returns identity for MultiMesh transforms.
# Record endpoints before submission so the same test works without a GPU.
class Probe extends CarModel.Suspension:
	var starts := {}
	var ends := {}
	var radii := {}
	var writes := 0

	func _link(index: int, a: Vector3, b: Vector3, radius: float, aspect := 1.0) -> void:
		super(index, a, b, radius, aspect)
		starts[index] = a
		ends[index] = b
		radii[index] = radius
		writes += 1


var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func _joined(car: Car, rig: Probe, fixed: Dictionary) -> bool:
	for i in 4:
		var w := car.wheels[i]
		var b := i * rig.PARTS
		var hub := car.model().to_local(w.pivot.global_position)
		var outward := w.steered.basis.x * (-1.0 if w.left else 1.0)
		var end: Vector3 = rig.ends[b]
		if end.distance_to(hub - 0.036 * outward) > 0.00025:
			return false
		# Half-shaft and the four wishbone ends must stay on the upright.
		if rig.ends[b + 2] != rig.starts[b]:
			return false
		for arm in [8, 9, 13, 14]:
			var joint: Vector3 = rig.starts[b + 1] if arm < 10 else rig.ends[b + 1]
			if rig.ends[b + arm] != joint or rig.starts[b + arm] != fixed[b + arm]:
				return false
		# At extreme lock the tyre swings in toward the fixed inner sleeve
		# and arms. Use the smallest barrel across the four available rims.
		var barrel := 0.277 if w.front else 0.295
		for part in [2, 7, 8, 9, 13, 14]:
			var radius: float = rig.radii[b + part]
			var start: Vector3 = rig.starts[b + part]
			for j in 21:
				var p := start.lerp(rig.ends[b + part], j / 20.0) - hub
				if -p.dot(outward) > w.width * 0.5 + radius:
					continue
				if p.slide(outward).length() + radius >= barrel:
					return false
	return true


func _run() -> void:
	var car := Car.new()
	car.definition = CarCatalog.find("roadster")
	car.tuning = car.definition.factory_tuning.duplicate()
	car.freeze = true
	root.add_child(car)
	var model := car.model()
	_check(model.suspension.multimesh.mesh.get_surface_count() == 1, "Expected one suspension batch")
	model.suspension.free()
	var rig := Probe.new()
	model.suspension = rig
	model.add_child(rig)
	car.set_parked_suspension(car.tuning)
	var fixed := rig.starts.duplicate()
	_check(_joined(car, rig, fixed), "Disconnected parked wheel")
	var writes := rig.writes
	car.set_parked_suspension(car.tuning)
	_check(writes == rig.writes, "Stationary geometry was uploaded twice")
	for style in Car.Rims.IDS:
		car.set_roadster_rims(style)
		car.set_rain(style == "disc")
		for angle in [-60, -32, 0, 32, 60]:
			car.steer_angle = deg_to_rad(angle)
			for compression in [0.0, 0.08, 0.3]:
				for w in car.wheels:
					w.compression = compression if w.left else 0.03
					w.spin = 60.0
				car._update_wheel_visuals(1.0 / 120.0)
				_check(_joined(car, rig, fixed), "%s at %d degrees, %.2f m compression" % [style, angle, compression])
	car.set_rain(false)
	car.set_definition(CarCatalog.find("gt3rs"))
	_check(car.model().suspension == null and not is_instance_valid(rig), "Roadster rig survived a model swap")
	car.free()
	print("Roadster suspension ", "failed" if failed else "passed")
	quit(int(failed))
