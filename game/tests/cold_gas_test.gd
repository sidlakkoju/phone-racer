extends SceneTree

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1


func _wait(ticks: int) -> void:
	for i in ticks:
		await physics_frame


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)


func _check_outputs(car: Car) -> void:
	var telemetry := car._core.flight_telemetry(-1, -1)
	var force := Vector3.ZERO
	var aligned := true
	for i in car._gas.plumes.size():
		var plume := car._gas.plumes[i]
		var nozzle := plume.get_parent() as Node3D
		aligned = aligned and nozzle.get_meta("extras").exhaust_axis_godot == "+Z"
		aligned = aligned and plume.global_transform.is_equal_approx(nozzle.global_transform)
		aligned = aligned and plume.visible == (telemetry.jets[i] > 50.0)
		var axis := car.model().global_basis.inverse() * plume.global_basis.z
		force -= axis.normalized() * telemetry.jets[i]
	_check(aligned and force.distance_to(telemetry.force) < 0.1, "visible jets follow their bells and oppose applied force")


func _run() -> void:
	await _wait(45)
	drive.race.settings.car = float(CarCatalog.index_of("roadster"))
	drive.start_mode("free", "playground")
	drive.goto("runway")
	await _wait(140)
	var car := drive.car
	var prepared := car._gas
	_check(prepared != null and prepared.plumes.size() == 10 and not prepared.plumes.any(func(p): return p.visible), "all ten exhaust draws are ready and hidden before first boost")
	_check(not car._core.jet_active() and car._jet_forces.is_empty(), "preparing exhaust leaves the controller idle")
	_key(KEY_SPACE, true)
	await _wait(30)
	var gas := car._gas
	_check(gas == prepared, "first boost reuses the prepared exhaust")
	_check_outputs(car)
	_check(gas.multimesh.visible_instance_count > 0 and drive.audio._had_jets, "live boost feeds wake and audio")
	_key(KEY_SPACE, false)
	await _wait(5)
	_check(not gas.plumes[4].visible and not drive.audio._had_jets and gas.multimesh.visible_instance_count > 0, "only detached mist outlasts cutoff")
	await _wait(90)
	_check(gas.multimesh.visible_instance_count == 0, "wake disperses")
	drive.goto("runway")
	await _wait(140)
	_key(KEY_J, true)
	await _wait(70)
	_key(KEY_E, true)
	await _wait(12)
	_check(car._jet_forces[8] > 0 and car._jet_forces[9] == 0, "one canted yaw valve fires")
	_check_outputs(car)
	drive.time.pause()
	var elapsed := gas._elapsed
	await _wait(15)
	_check(elapsed == gas._elapsed, "pause freezes turbulence")
	drive.time.resume()
	_key(KEY_E, false)
	_key(KEY_J, false)
	drive.time.hold_rewind = true
	await _wait(15)
	_check(drive.time.rewinding and gas.multimesh.visible_instance_count == 0, "rewind drops future wake")
	drive.time.hold_rewind = false
	await _wait(4)
	drive.time.resume()
	drive.goto("runway")
	await _wait(5)
	_check(not drive.audio._had_jets and gas.multimesh.visible_instance_count == 0 and not gas.plumes.any(func(p): return p.visible), "reset clears valve and wake state")
	car.set_definition(CarCatalog.find("gt3rs"))
	_check(not is_instance_valid(gas) and car._gas == null, "changing cars frees the effect")
	quit(1 if failures else 0)
