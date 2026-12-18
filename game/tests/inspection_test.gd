extends SceneTree

## Run at 120 Hz. With a window this also exercises real hit regions and
## pointer capture, including an orbit beginning on an interactive wheel.
var d: DriveScene
var panel: TuningPanel
var failures := 0
var rendered := DisplayServer.get_name() != "headless"


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	d = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 1
	root.add_child(d)
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + label)
	if not ok:
		failures += 1


func _wait(count: int) -> void:
	for i in count:
		await process_frame


func _point(key: String) -> Vector2:
	for hit: Array in panel._hits:
		if hit[2] == key:
			var rect: Rect2 = hit[0]
			_check(Rect2(Vector2.ZERO, panel.size).encloses(rect), key + " within safe area")
			return rect.get_center()
	_check(false, "missing " + key)
	return Vector2.ZERO


func _press(p: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	e.position = p + panel.position
	e.pressed = down
	root.push_input(e, true)


func _drag(p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p + panel.position
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(e, true)


func _orbit(at: Vector2, motion: Vector2) -> void:
	if rendered:
		_press(at, true)
		_drag(at + motion)
		_press(at + motion, false)
	else:
		d.showroom.inspection.drag(motion)


func _set_slider(fraction: float) -> void:
	var row := panel.selected_row()
	var value := lerpf(d.schema.min_value(row), d.schema.max_value(row), fraction)
	if rendered:
		var at := panel._track.get_center()
		_press(at, true)
		at.x = panel._track.position.x + panel._track.size.x * fraction
		_drag(at)
		_press(at, false)
	else:
		d.schema.set_value(row, value)
	_check(is_equal_approx(d.schema.value(row), value), "slider edits " + d.schema.field(row))


func _tap(key: String) -> void:
	var p := _point(key)
	_press(p, true)
	_press(p, false)
	await _wait(3)


func _drawer_test() -> void:
	_check(not panel.drawer, "tuning opens with the model unobstructed")
	await _tap("settings")
	_check(panel.drawer, "All settings opens the drawer")
	await _tap("section:Suspension & body")
	await _tap("field:spring_front")
	_check(d.schema.field(panel.selected_row()) == "spring_front", "the drawer selects a live spring control")
	await _tap("sections")
	await _tap("section:Feedback")
	for group: String in GarageSetup.FEEDBACK:
		var present := panel._rows().any(func(i: int) -> bool: return d.schema.group(i) == group)
		if present:
			await _tap("sub:" + group)
			_check(d.schema.group(panel.selected_row()) == group, "switch feedback group to " + group)
	await _tap("settings")
	_check(not panel.drawer, "hide settings returns the width to the car")


func _spring_sweep() -> void:
	panel.select_field("spring_front")
	await _wait(8)
	var row := panel.selected_row()
	var original := d.schema.value(row)
	var parked := d.showroom.display
	var shared := parked._shape.shape as ConvexPolygonShape3D
	var initial := shared.points
	var profiles := CarHull._cache.size()
	for fraction in [0.0, 0.25, 0.5, 0.75, 1.0]:
		_set_slider(fraction)
		await _wait(85 if fraction == 0.0 else 1)
		if fraction == 0.0:
			var model := parked.model()
			var wheel := parked.wheels[0]
			var hub := model.to_local(wheel.pivot.global_position)
			_check(model.rotation.x < 0.0, "soft front springs lower the nose in the preview")
			_check(hub.y - wheel.radius <= model.bump.x + 0.0001, "the preview respects the front bump stop")
			_check(absf(wheel.pivot.position.y - wheel.radius - parked.visual_ground_offset()) < 0.001, "the front tyre stays on the grid")
	_check(CarHull._cache.size() == profiles, "spring changes reuse the model geometry")
	_check(d.car._shape.shape != shared and shared.points == initial, "adjusting the player leaves the parked hull intact")
	_check(is_equal_approx(d.car._shape.position.y, d.car.tuning.ground_offset()), "the collision shape follows the last spring input")
	d.schema.set_value(row, original)
	_check((d.car._shape.shape as ConvexPolygonShape3D).points == initial, "returning to the starting rate restores the hull")


func _run() -> void:
	await _wait(15)
	panel = d.tuning_panel
	var room := d.showroom
	d.menu.set_value("car", "gt3rs")
	await _wait(85)
	d.open_menu_tuning()
	await _wait(118)
	var gt := room.display
	var upper := gt.find_child("aero_upper", true, false) as Node3D
	var rear := gt.find_child("aero_rear", true, false) as Node3D
	var fixed := gt.find_child("wing_main", true, false) as Node3D
	var vane := gt.find_child("aero_vane", true, false) as MeshInstance3D
	var original := fixed.transform
	var old_control := gt.model().actuators.control.duplicate()
	var start := room.camera.global_position
	var at := _point("part:rear_steer_low") if rendered else Vector2.ZERO
	_orbit(at, Vector2(-265, 22))
	await _wait(110)
	_check(gt.to_local(room.camera.global_position).z < 0 and room.camera.global_position.y > start.y, "dragging left and down reveals the nose and raises the view")
	_check(room.camera.global_position.distance_to(start) > 4.0 and d.schema.field(panel.selected_row()) == "downforce_rear", "drag orbits without selecting the starting pin")
	if rendered:
		var p := _point("part:downforce_front")
		_press(p, true)
		_press(p, false)
	else:
		panel.select_field("downforce_front")
	await _wait(120)
	_check(gt.to_local(room.camera.global_position).z < -2 and room.inspection.cutaway() and vane.material_overlay != null, "front tap frames the linked flaps inside the duct")
	_set_slider(0.0)
	await _wait(85)
	var low := upper.rotation.x
	var low_rear := rear.rotation.x
	_set_slider(1.0)
	await _wait(27)
	var mid := upper.rotation.x
	await _wait(58)
	_check(low > mid and mid > upper.rotation.x and low_rear > rear.rotation.x, "front and rear pass through intermediate positions")
	_check(fixed.transform == original and old_control == gt.model().actuators.control, "fixed wing and override settings are untouched")
	panel.select_field("drag_area")
	await _wait(3)
	_check(vane.material_overlay == null and is_equal_approx(upper.rotation.x, low), "body drag clears the cutaway and the temporary pose")
	panel.select_field("max_steer_deg")
	await _wait(116)
	_check(absf(gt.wheels[0].steered.rotation.y) > 0.1, "steering lock turns the actual wheel")
	if rendered:
		await _drawer_test()
	await _spring_sweep()
	panel.visible = false
	_check(is_zero_approx(gt.wheels[0].steered.rotation.y), "closing restores the parked wheels")
	d.menu.set_value("car", "roadster")
	d.menu.set_value("mode", "free")
	await _wait(96)
	d.menu.start()
	await _wait(36)
	var state := d.car.global_transform
	var frame := d.time.frame
	d.tuning_panel.visible = true
	panel.select_field("downforce_front")
	await _wait(115)
	_check(d.time.paused and d.time.frame == frame and d.car.global_transform == state and room.camera.current, "advanced tuning holds the player and switches cameras")
	var flap := room.display.find_child("flap_front_hinge", true, false) as Node3D
	var live := d.car.find_child("flap_front_hinge", true, false) as Node3D
	var rest := live.transform
	_set_slider(1.0)
	await _wait(80)
	_check(flap.rotation.x < -0.4 and live.transform == rest and room.inspection.group == "flap", "the Roadster hood moves only on the display model")
	var before := room.inspection.orbit
	_orbit(panel.size * Vector2(0.68, 0.45), Vector2(30, -22))
	await _wait(45)
	_check(room.inspection.orbit.x > before.x and room.inspection.orbit.z < before.z, "dragging right and up in advanced tuning turns toward the rear and lowers the view")
	await _spring_sweep()
	panel.visible = false
	_check(not d.time.paused and d.camera.current and d.car.visible and d.hud.visible, "Done returns to the running drive")
	d.time.pause()
	d.settings_panel.open()
	d.settings_panel._act("tuning", 0)
	panel.select_field("fan_downforce")
	await _wait(6)
	_check(room.inspection.group == "fans" and room.camera.current, "Settings opens the same fan preview")
	panel.visible = false
	_check(d.time.paused and d.camera.current and not room.active, "Done preserves an existing pause")
	d.menu.open("car")
	d.menu.set_value("car", "classic")
	await _wait(95)
	d.open_menu_tuning()
	panel.select_field("downforce_front")
	await _wait(12)
	_check(room.display.definition.id == "classic" and room.inspection.group == "", "the Classic has no fictitious moving aero")
	panel.visible = false
	print("inspection_test: %d failures" % failures)
	quit(1 if failures else 0)
