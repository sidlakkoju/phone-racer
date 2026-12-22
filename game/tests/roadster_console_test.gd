extends SceneTree

# Also run with PHONE_RACER_TOUCH=1. A window exercises the rendered card
# and console buttons. Both modes send actual input to the cockpit glass.
var d: DriveScene
var failed := false
var touch: bool
var drawn := DisplayServer.get_name() != "headless"


func _initialize() -> void:
	preload("touch_display.gd").prepare(root)
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	d = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 1
	root.add_child(d)
	_run.call_deferred()


func _wait(n := 4) -> void:
	for i in n:
		await process_frame


func _check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	failed = failed or not ok


func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	root.push_input(e, true)


func _pointer(p: Vector2, down: bool, canceled := false) -> void:
	if touch:
		var e := InputEventScreenTouch.new()
		e.index = 4
		e.position = p
		e.pressed = down
		e.canceled = canceled
		root.push_input(e, true)
	else:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = p
		e.pressed = down
		e.canceled = canceled
		root.push_input(e, true)


func _tap(p: Vector2) -> void:
	for down in [true, false]:
		_pointer(p, down)
		await _wait(2)


func _choose(id: String) -> void:
	var c := d.roadster_console
	if drawn:
		if not c.hits.has(id):
			_check(false, "missing hit " + id)
			return
		await _tap(c.to_global((c.hits[id] as Rect2).get_center()))
	else:
		c.activate(id)
	await _wait(3)


func _run() -> void:
	await _wait(10)
	touch = d.touch != null
	d.menu.set_value("car", "roadster")
	d.menu.set_value("mode", "free")
	d.menu.start()
	await _wait(30)
	_check(d.car.model().has_node("ShadowHull"), "solid shadow hull is present before entering the cockpit")
	var canopy := d.car.model().scene.find_child("glass", true, false) as MeshInstance3D
	var hatch := d.car.model().scene.find_child("glass_trunk", true, false) as MeshInstance3D
	_check(canopy.is_visible_in_tree() and hatch.is_visible_in_tree(), "the exterior glass is visible in chase view")
	var arrows := d.line_view._chevrons.material_override
	for window: MeshInstance3D in [canopy, hatch]:
		for i in window.mesh.get_surface_count():
			var pane := window.get_active_material(i)
			var opaque: bool = pane is BaseMaterial3D and pane.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED
			var writes_depth: bool = pane is BaseMaterial3D and pane.depth_draw_mode == BaseMaterial3D.DEPTH_DRAW_ALWAYS
			if pane is ShaderMaterial:
				# The desktop cockpit uses a laminated windscreen shader.
				writes_depth = pane.shader.code.contains("depth_draw_always")
			_check(opaque or (writes_depth and pane.render_priority < arrows.render_priority), "%s surface %d occludes racing arrows behind it" % [window.name, i])
	d.camera.set_mode(ChaseCamera.COCKPIT)
	d.camera.snap()
	await _wait(30)
	_check(not canopy.is_visible_in_tree() and not hatch.is_visible_in_tree(), "the exterior glass stays out of the driver's view")
	var model := d.car.model()
	var display := model._instruments.get_child(0)
	var cards := d.car_controls
	var glass := d.camera.unproject_position(model._screen.to_global(Vector3(0, 0.676, -0.394)))
	_check(not cards.display_hit(glass).is_empty() and cards.display_hit(Vector2(100, 100)).is_empty(), "only the centre glass takes a display tap")
	_pointer(glass, true)
	await _wait()
	if touch:
		_check(d.touch.throttle == 0 and d.touch.brake == 0 and cards.picker == null, "glass tap owns the finger without pedals or a full car picker")
	_pointer(glass, false, true)
	await _wait()
	_check(cards.open_id == "" and d.roadster_console == null, "canceled tap does nothing")
	await _tap(glass)
	await _wait(15)
	_check(cards.visible and cards.open_id == "display" and d.roadster_console == null and not d.time.paused, "first tap shows only a part card")
	await _tap(glass)
	_check(cards.open_id == "" and not d.time.paused, "second glass tap dismisses the card")
	await _tap(glass)
	await _wait(20)
	if drawn:
		if not cards.buttons.has("open"):
			_check(false, "no Open button on the glass card")
			quit(1)
			return
		await _tap((cards.buttons.open as Rect2).get_center())
	else:
		cards._open_display()
	await _wait()
	var c := d.roadster_console
	_check(c != null and c.page == "Home" and d.time.paused, "display opens on the player's Roadster")
	if c == null:
		quit(1)
		return
	_check(not d.pause_menu.visible and (not touch or not d.touch.visible), "no pause sheet behind the console")
	var angle := c.studio.yaw
	c._press(8, Vector2(430, 160), true, false)
	c._move(8, Vector2(398, 180))
	c._press(8, Vector2(398, 180), false, false)
	_check(c.studio.yaw != angle and c.selected == "", "drag rotates without selecting a part")
	await _wait()
	await _choose("pin/wing")
	_check(c.selected == "wing", "wing diamond opens options")
	await _wait(48)
	await _choose("set/wing/high")
	await _wait(16)
	var act := model.actuators
	_check(act.get_control("wing") == "high" and act.state("wing") > 0, "real wing moves while paused")
	_check(CarControls.saved.get("wing") == "high", "exterior part cards share the selection")
	await _choose("page/Setup")
	await _choose("preset/Low Drag")
	_check(c._preset() == "Low Drag", "preset updates all four actuators")
	await _choose("preset/Custom")
	_check(act.get_control("wing") == "high", "Custom restores the previous overrides")
	var t := d.car.tuning
	var total := t.downforce_front + t.downforce_rear
	var front := t.downforce_front
	var bias := t.brake_bias_front
	var abs_on := t.abs_enabled
	await _choose("aero/1")
	await _choose("tune/brake_bias_front/-1")
	await _choose("tune/abs_enabled/1")
	_check(t.downforce_front > front and is_equal_approx(t.downforce_rear + t.downforce_front, total), "aero transfer preserves total load")
	_check(t.brake_bias_front < bias and t.abs_enabled != abs_on and d.schema.unsaved, "tuning changes are live and unsaved")
	await _choose("page/Track")
	await _choose("page/Home")
	await _choose("page/Dynamics")
	await _choose("page/Lights/tab")
	await _choose("set/headlights/on")
	_check(act.get_control("headlights") == "on", "Vehicle light controls reach the car")
	await _choose("page/Display/tab")
	var line := d.line_view.visible
	await _choose("line")
	_check(d.line_view.visible != line, "display controls the real racing line")
	await _choose("page/Listen")
	await _choose("radio/select/1")
	_check(d.roadster_radio.song == 1 and d.roadster_radio.playing, "selected music plays")
	await _choose("radio/play")
	_check(not d.roadster_radio.playing, "pause stops playback")
	await _choose("page/Navigate")
	await _choose("close")
	_check(d.roadster_console == null and not d.time.paused, "Close resumes driving")
	await _wait(6)
	_check(is_instance_valid(display.docked), "parked cockpit retains the selected page")
	await _tap(glass)
	await _wait(20)
	if drawn:
		await _tap(cards.card_rect.position + Vector2(32, 30))
	else:
		cards._open_display()
	await _wait()
	_check(d.roadster_console != null and d.roadster_console.page == "Navigate", "the whole card reopens the parked page")
	_key(KEY_ESCAPE)
	await _wait()
	_check(not d.time.paused and d.roadster_console == null, "Esc closes only the display")
	await _tap(glass)
	d.camera.set_mode(ChaseCamera.CHASE)
	await _wait()
	_check(canopy.is_visible_in_tree() and hatch.is_visible_in_tree(), "returning to chase view restores the glass")
	_check(cards.open_id == "" and d.roadster_console == null, "changing view dismisses the card")
	d.camera.set_mode(ChaseCamera.COCKPIT)
	d.camera.snap()
	await _wait(25)
	display = model._instruments.get_child(0)
	_key(KEY_I)
	await _wait()
	_check(d.roadster_console != null and d.time.paused, "keyboard shortcut still opens the display")
	_key(KEY_ESCAPE)
	await _wait()
	if touch:
		_pointer(glass, true)
		var slide := InputEventScreenDrag.new()
		slide.index = 4
		slide.position = glass - Vector2(0, 120)
		root.push_input(slide, true)
		await _wait()
		_check(d.touch.throttle > 0 and cards.open_id == "", "sliding on the glass drives without waiting for a hold")
		_pointer(slide.position, false)
		await _wait()
		_pointer(glass, true)
		await _wait(33)
		_check(d.touch.throttle > 0 and cards.open_id == "", "holding the glass still operates the pedal")
		_pointer(glass, false)
		await _wait()
		_check(d.touch.throttle == 0 and cards.open_id == "", "releasing a hold leaves no pedal or card")
	d.car.linear_velocity = -d.car.global_basis.z * 8
	await _wait(8)
	_check(not is_instance_valid(display.docked), "pulling away restores live telemetry")
	d.camera.set_mode(ChaseCamera.CHASE)
	await _wait()
	_check(not is_instance_valid(display), "leaving cockpit releases the live viewport")
	d.menu.open("car")
	d.menu.set_value("car", "gt3rs")
	d.menu.start()
	await _wait(15)
	_key(KEY_I)
	_check(d.roadster_console == null and not d.time.paused, "other cars keep their controls")
	quit(1 if failed else 0)
