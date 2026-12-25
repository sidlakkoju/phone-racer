extends SceneTree

# Use the real input path, native controller and rewind buffer. The panel must
# follow the displayed car even while the live native state is still ahead.
var drive: DriveScene
var tick := 0
var failures := 0
var after_burn := 0.0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")  # the default flight tune, not a saved one
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)


func _key(code: Key, shift := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.shift_pressed = shift
		e.pressed = down
		root.push_input(e, true)


# Flight reads held keys from Input, which push_input() doesn't update.
func _fly(down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_J
	e.keycode = KEY_J
	e.pressed = down
	Input.parse_input_event(e)


func _click(pos: Vector2) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		root.push_input(e, true)


func _check(ok: bool, description: String) -> void:
	print("ok  " if ok else "FAIL  ", description)
	if not ok:
		failures += 1


func _check_copv() -> void:
	var frame := drive.time.displayed_frame()
	var lab := drive.car._core.flight_telemetry(frame, -1)
	var levels := drive.car._core.copv_levels(frame)
	_check(levels.is_equal_approx(Vector3(lab.pressure, lab.kg / lab.capacity, lab.limit)), "HUD matches displayed pressure, supply and available thrust at tick %d" % tick)


func _physics_process(_dt: float) -> bool:
	tick += 1
	var panel := drive.hud.flight_panel
	if tick in [190, 320, 470, 574, 970, 995]:
		_check_copv()
	match tick:
		40:
			drive.race.settings.car = float(CarCatalog.index_of("roadster"))
		90:
			drive.start_mode("free", "playground")
		180:
			_check(panel == null, "no instrumentation before opening the panel")
			_key(KEY_F2)
		190:
			if panel == null or panel.sample.is_empty():
				print("FAIL F2 did not open flight lab")
				quit(1)
				return true
			var d := panel.sample
			_check(d.phase == "Idle" and d.kg == d.capacity and d.flow == 0 and d.limit == 1, "full shared supply at rest")
			_fly(true)
		320:
			var d := panel.sample
			_check(d.phase == "Flying" and d.allocated and d.lift_request == 34000 and d.height > 1, "climbs on the requested lift")
			_check(d.pressure < 1 and d.pressure > d.knee and d.limit == 1, "regulated pressure in flight")
			_check(d.jets.size() == 10 and d.jets == drive.car._core.jet_forces(), "all ten actuator outputs match the physics tick")
			var moment := Vector3.ZERO
			var thrust := 0.0
			for i in d.jets.size():
				moment += d.moments[i]
				thrust += d.jets[i]
			_check(moment.distance_to(d.torque) < 0.01 and absf(d.force.y - d.lift_request) < 1, "jet moments add up and commanded lift is applied")
			_check(absf(d.flow - thrust / (55.0 * 9.80665)) < 0.001, "mass flow matches the jet sum")
			_click(panel.global_position + Vector2(70, 420))
		428:
			_check(panel._selected == 0, "click selects the front left lift jet")
			_key(KEY_F3)
		438:
			_check(panel.page == FlightPanel.Page.CONTROL and panel.sample.heights.size() > 50, "feedback view includes the recent flight trace")
			_click(panel.global_position + Vector2(270, 242))
		450:
			_check(panel.page == FlightPanel.Page.SUPPLY, "pressure tab accepts pointer input")
			_click(panel.global_position + Vector2(390, 242))
		455:
			_check(panel.page == FlightPanel.Page.TUNE, "Tune tab accepts pointer input")
			_click(panel.global_position + Vector2(337, 331))
			_check(drive.flight_tune.values.lift == 35.0, "plus steps lift by one kN")
			_click(panel.global_position + Vector2(243, 331))
			_check(drive.flight_tune.values.lift == 45.0, "slider sets lift")
			_click(panel.global_position + Vector2(171, 555))
			_check(drive.flight_tune.values.margin == 0, "landing assist can be disabled")
			_click(panel.global_position + Vector2(70, 735))
			_check(drive.flight_tune.values.lift == 34.0 and drive.flight_tune.values.margin == 5, "Defaults restores the flight tune")
			_key(KEY_F3)
		460:
			_check(panel.page == FlightPanel.Page.JETS, "F3 wraps after Tune")
		470:
			var d := panel.sample
			_check(d.kg < d.reserve and d.pressure < d.knee and is_equal_approx(d.limit, d.pressure / d.knee), "pressure limit falls once the tank is under half full")
			after_burn = d.kg
			_fly(false)
			drive.time.hold_rewind = true
		574:
			var d := panel.sample
			_check(d.kg > after_burn and d.jets == drive.car._jet_forces, "rewind reads the displayed sample and its plumes")
			_check(drive.car._core.nitrogen_kg() == after_burn, "inspecting saved frames leaves live fuel unchanged")
			drive.time.hold_rewind = false
		581:
			_check(drive.time.frozen and panel.sample.kg == drive.car._core.nitrogen_kg(), "released rewind keeps the selected telemetry")
			drive.time.resume()
			_key(KEY_F, true)
		940:
			_key(KEY_F)
		970:
			var d := panel.sample
			_check(d.phase == "Launch" and d.force.z == -80000 and d.jets.slice(4, 8) == PackedFloat64Array([20000, 20000, 20000, 20000]), "launch shows each rear jet at 20 kN")
			_key(KEY_F2)
		978:
			_check(not panel.visible, "F2 closes the panel")
			_key(KEY_F2)
		982:
			_key(KEY_F1)
		988:
			_check(not panel.visible and drive.hud.show_details, "standard details replace the lab")
			drive.race.settings.opponents = 2.0
			drive.goto("race")
			_key(KEY_F2)
		995:
			_check(panel.visible and not panel.sample.is_empty(), "flight lab opens on the starting grid")
			_check(drive.car._core.copv_levels(-1) == Vector3.ONE, "race starts with full tanks")
			drive.race.settings.car = float(CarCatalog.index_of("gt3rs"))
			drive._apply_car_choice()
			_check(not drive.rocket_available(), "COPV hidden after switching to GT3 RS")
			print("RESULT ", failures, " failures")
			quit(1 if failures else 0)
	return false
