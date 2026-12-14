extends SceneTree

# Exercise the imported nozzles and actual Jolt body at 120 Hz.
var car: Car
var tick := 0
var failures := 0
var start: Transform3D
var snapshot: Array
var saved_gas := 0.0
var previous_vy := 0.0
var landings := 0
var flying := false


func _initialize() -> void:
	var world := Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	car = Car.new()
	car.definition = CarCatalog.find("roadster")
	car.tuning = car.definition.factory_tuning.duplicate()
	world.add_child(car)
	get_root().add_child(world)


func _check(ok: bool, message: String) -> void:
	print("ok  " if ok else "FAIL  ", message)
	if not ok:
		failures += 1


func _at_rest() -> bool:
	return not car.hover_active() and car.wheels.all(func(w): return w.grounded)


func _physics_process(_dt: float) -> bool:
	tick += 1
	if flying and not car.hover_active():
		landings += 1
		_check(absf(previous_vy) < 0.85, "touchdown vertical speed %.3f m/s" % previous_vy)
	previous_vy = car.linear_velocity.y
	flying = car.hover_active()
	match tick:
		1:
			car.reset_to(Transform3D(Basis(Vector3.UP, 0.85), Vector3(0, 0.7, 1900)))
		4:
			car.toggle_hover()
			_check(not car.hover_active(), "no midair launch")
		180:
			start = car.global_transform
			_check(_at_rest(), "all four wheels on the ground")
			car.toggle_hover()
			_check(car.hover_active(), "lift enabled")
		360:
			_check(absf(car.position.y - start.origin.y - 1.0) < 0.03, "holds one metre above start")
			_check(car.wheels.all(func(w): return not w.grounded), "all tyres clear")
			_check(car.model().actuators.fan_level() < 0.01, "fans spun down")
			snapshot = car.capture_state()
			car.save_state(tick, 2)
			saved_gas = car._core.nitrogen_kg()
			_check(saved_gas > 190.0 and saved_gas < 215.0, "shared gas consumed (%.2f kg left)" % saved_gas)
			car.apply_torque_impulse(Vector3(220, 370, 110))
			car.apply_central_impulse(Vector3(500, 0, -200))
		390:
			_check(car.global_basis.y.angle_to(Vector3.UP) > 0.02, "disturbance actually tilts the car")
		580:
			var drift := car.global_position.distance_to(start.origin + Vector3.UP)
			_check(drift < 0.06, "recovers position after shove (%.3f m error)" % drift)
			_check(car.global_basis.y.angle_to(Vector3.UP) < 0.01, "roll and pitch settle")
			_check(car.global_basis.z.angle_to(start.basis.z) < 0.02, "holds original heading")
			car.toggle_hover()
			_check(car.hover_active(), "landing command keeps thrust for braking")
		790:
			_check(_at_rest() and landings == 1, "manual landing")
			_check(car.model().actuators.fan_level() > 0.99, "fans restored")
			car.restore_state(360, snapshot)
			_check(car.hover_active() and car._core.nitrogen_kg() == saved_gas, "rewind restores hover and gas")
		860:
			_check(car.hover_active() and absf(car.position.y - start.origin.y - 1.0) < 0.03, "resumed hover")
		1300:
			_check(_at_rest() and landings == 2, "automatic landing before pressure runs out")
			car.toggle_hover()
			_check(not car.hover_active(), "insufficient reserve to launch again")
			car.tuning.mass = 2350.0
			car.apply_tuning()
			car.reset_to(start)
			_check(car._core.nitrogen_kg() == 250.0, "reset replenishes prototype supply")
		1480:
			start = car.global_transform
			car.toggle_hover()
		1640:
			_check(car.hover_active() and absf(car.position.y - start.origin.y - 1.0) < 0.05, "also trims at 2350 kg")
		1900:
			_check(_at_rest() and landings == 3, "lands the heavier tune")
			car.reset_to(start)
			car.set_definition(CarCatalog.find("gt3rs"))
		2040:
			car.toggle_hover()
			_check(not car.hover_active(), "other cars stay grounded")
			print("RESULT ", failures, " failures")
			quit(1 if failures else 0)
	return false
