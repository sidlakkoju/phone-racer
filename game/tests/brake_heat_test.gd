extends SceneTree
## Exercise the same wheel torque, geometry and rewind snapshots as a race.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
	else:
		print("PASS ", message)


func _run() -> void:
	var road := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	road.add_child(shape)
	root.add_child(road)
	for id in ["roadster", "gt3rs"]:
		await _stop(id)
	await _stop("gt3rs", true)
	road.free()
	_binding_test()
	print("brake_heat_test: %d failures" % failures)
	quit(1 if failures else 0)


func _car(id: String, lite := false) -> Car:
	var car := Car.new()
	car.definition = CarCatalog.find(id)
	if lite:
		car.definition = car.definition.duplicate()
		car.definition.detailed_model_path = ""
	car.tuning = car.definition.factory_tuning.duplicate()
	car.position.y = 0.66
	root.add_child(car)
	return car


func _brake(car: Car, kph: float, end_speed: float) -> float:
	# Begin on the straight with the wheels rolling, then let NativeCar
	# supply the bias, ABS modulation and actual wheel angular speeds.
	var speed := kph / 3.6
	car.linear_velocity = Vector3.FORWARD * speed
	car.gear = car.tuning.gear_ratios.size()
	for wheel in car.wheels:
		wheel.spin = speed / wheel.radius
	car.input_brake = 1.0
	var peak := 0.0
	for i in Engine.physics_ticks_per_second * 8:
		await physics_frame
		peak = maxf(peak, car._brake_heat.surface.x)
		if car.speed < end_speed and i > 5:
			break
	return peak


func _stop(id: String, lite := false) -> void:
	var car := _car(id, lite)
	var gt3 := id == "gt3rs"
	var label := "gt3rs lightweight" if lite else id
	var hz := Engine.physics_ticks_per_second
	for i in hz:
		await physics_frame
	var heat := car._brake_heat
	var ambient := heat.surface
	var peak := await _brake(car, 225.0 if gt3 else 280.0, 86.0 / 3.6)
	_check(peak > 610.0 and heat.surface.x > heat.surface.z, label + " heats the front discs first")
	_check(heat._rings[0].get_shader_parameter("heat") > 0.0, label + " sends heat to the actual rotor")
	if gt3:
		# Check for a visible band in an ordinary fast braking zone.
		# Even a barely red line at 280 km/h used to pass this test.
		_check(heat.surface.x > 730.0 and heat.surface.z > 520.0, label + " glows front and rear from 225 to 86 km/h")
		_check(_ceramics(car), label + " has four drilled spinning discs and fixed caliper marks")
	var hot := heat.surface
	var body := heat.core
	paused = true
	for i in 5:
		await process_frame
	_check(heat.surface == hot and heat.core == body, label + " holds temperature while paused")
	paused = false
	car.save_state(0, 2)
	var snap := car.capture_state()
	car.reset_to(Transform3D.IDENTITY)
	_check(heat.surface == ambient and heat._rings[0].get_shader_parameter("heat") == 0.0, label + " reset is cold")
	car.show_state(snap[0], snap)
	_check(heat.surface == hot and heat.core == body, label + " rewind preview restores heat")
	heat.reset()
	car.restore_state(0, snap)
	_check(heat.surface == hot and heat.core == body, label + " rewind restores heat on release")
	car.input_brake = 0.0
	for i in hz * 6:
		await physics_frame
	_check(heat.surface.x < 480.0 and heat.core.x > ambient.x, label + " face cools before the disc body")
	if gt3:
		heat.reset()
		var slow_peak := await _brake(car, 120.0, 1.0)
		_check(slow_peak > ambient.x and slow_peak < heat.FIRST_RED, label + " stays dark in a normal stop")
	car.free()


func _ceramics(car: Car) -> bool:
	for wheel in car.wheels:
		var rotor := wheel.spinner.find_child("disc_*", false, false) as MeshInstance3D
		var slot := (rotor.mesh as ArrayMesh).surface_find_by_name("disc")
		var ring := rotor.get_active_material(slot) as ShaderMaterial
		if ring == null or not ring.get_shader_parameter("polar") or ring.get_shader_parameter("heat") <= 0.0:
			return false
		if not ring.get_shader_parameter("ceramic") is Texture2D:
			return false
		var caliper := wheel.steered.find_child("caliper_*", false, false) as MeshInstance3D
		slot = (caliper.mesh as ArrayMesh).surface_find_by_name("caliper")
		var enamel := caliper.get_active_material(slot) as ShaderMaterial
		if enamel == null or not enamel.get_shader_parameter("lettering") is Texture2D:
			return false
		if (enamel.get_shader_parameter("side") < 0) != wheel.left:
			return false
	return true


func _binding_test() -> void:
	var car := _car("roadster")
	var other := _car("roadster")
	var heat := car._brake_heat
	var wheel := car.wheels[0]
	var dt := 1.0 / 120.0
	wheel.drive_torque = -5000.0
	wheel.spin = 200.0
	var cold := heat.surface
	for i in 120:
		heat.step(car.wheels, 70.0, dt)
	_check(heat.surface == cold, "coasting and regeneration alone do not heat the discs")
	wheel.brake_torque = 5000.0
	wheel.spin = 0.0
	for i in 120:
		heat.step(car.wheels, 70.0, dt)
	_check(heat.surface == cold, "a locked wheel does no friction work at the pad")
	wheel.spin = 35.0
	for i in 120:
		heat.step(car.wheels, 12.0, dt)
	_check(heat.surface.x < 480.0, "a short low-speed stop stays dark")
	wheel.spin = 180.0
	for i in 120:
		heat.step(car.wheels, 60.0, dt)
	var ring := heat._rings[0]
	for style in Car.Rims.ROADSTER:
		car.set_rims(style)
		var rotor := wheel.spinner.find_child("disc_*", false, false) as MeshInstance3D
		var slot := (rotor.mesh as ArrayMesh).surface_find_by_name("ceramic_track")
		_check(rotor.get_active_material(slot) == ring and ring.get_shader_parameter("heat") > 0.0,
				style + " keeps heat on the same friction ring")
	_check(heat.surface.y == cold.y and other._brake_heat.surface == cold and other._brake_heat._rings[0] != ring,
			"one wheel cannot heat another wheel or car")
	var hot := heat.surface
	var body := heat.core
	wheel.brake_torque = 0.0
	for i in 120:
		heat.step(car.wheels, 0.0, dt)
	var at_rest := heat.surface.x
	heat.restore(hot, body)
	for i in 120:
		heat.step(car.wheels, 70.0, dt)
	_check(heat.surface.x < at_rest and at_rest < hot.x, "airflow speeds cooling after pedal release")
	car.set_definition(CarCatalog.find("classic"))
	_check(car._brake_heat._rings.is_empty(), "Classic has no glowing geometry")
	car.set_definition(CarCatalog.find("gt3rs"))
	_check(car._brake_heat.surface == cold and car._brake_heat._rings.size() == 4, "replacement car starts cold")
	var plain := car.definition.duplicate() as CarDefinition
	plain.show_branding = false
	car.set_definition(plain)
	var caliper := car.wheels[0].steered.find_child("caliper_*", false, false) as MeshInstance3D
	var slot := (caliper.mesh as ArrayMesh).surface_find_by_name("caliper")
	_check(caliper.get_surface_override_material(slot) == null and car._brake_heat._rings.size() == 4,
			"unbranded GT3 keeps the ceramics without a caliper mark")
	plain = CarCatalog.find("roadster").duplicate()
	plain.show_branding = false
	car.set_definition(plain)
	caliper = car.wheels[0].steered.find_child("caliper_*", false, false) as MeshInstance3D
	var mesh := caliper.mesh as ArrayMesh
	_check(caliper.get_active_material(mesh.surface_find_by_name("caliper_ink")) ==
			caliper.get_active_material(mesh.surface_find_by_name("caliper_enamel")),
			"unbranded Roadster uses plain enamel across the caliper")
	car.free()
	other.free()
