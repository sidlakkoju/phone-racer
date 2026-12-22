extends SceneTree

# Run with PHONE_RACER_TOUCH=1 as well as with the desktop defaults.
var d: DriveScene
var editor: HudLayout
var failures := 0


func _initialize() -> void:
	preload("touch_display.gd").prepare(root)
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	d = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	root.add_child(d)
	_go.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + message)


func _wait(n := 3) -> void:
	for i in n:
		await process_frame


func _press(p: Vector2, down: bool) -> void:
	if d.touch != null:
		var e := InputEventScreenTouch.new()
		e.position = p
		e.pressed = down
		root.push_input(e, true)
	else:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = p
		e.pressed = down
		root.push_input(e, true)


func _tap(p: Vector2) -> void:
	_press(p, true)
	await _wait()
	_press(p, false)
	await _wait()


func _button(key: String) -> void:
	await _tap((editor.buttons[key] as Rect2).get_center())


func _move(p: Vector2, to: Vector2) -> void:
	_press(p, true)
	await _wait()
	if d.touch != null:
		var e := InputEventScreenDrag.new()
		e.position = to
		root.push_input(e, true)
	else:
		var e := InputEventMouseMotion.new()
		e.position = to
		e.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(e, true)
	await _wait()
	_press(to, false)
	await _wait()


func _open() -> void:
	if d.touch != null:
		await _tap(d.touch._r("layout").get_center())
	else:
		await _wait(40)
		for target: Array in d.pause_menu._hits:
			if target[2] == "pause:layout":
				await _tap((target[0] as Rect2).get_center())
				break
	await _wait(6)


func _go() -> void:
	await _wait(25)
	if d.touch != null:
		d.race.settings.car = float(CarCatalog.index_of("roadster"))
		d._apply_car_choice()
	editor = d.hud_layout
	d.time.pause()
	await _wait(30)
	await _open()
	_check(editor.visible and d.time.paused and editor.buttons.has("save"), "Edit layout opens while paused")
	if not editor.buttons.has("save"):
		quit(1)
		return
	var bounds := editor.size
	var boost := editor.widget("boost")
	var fly := editor.widget("fly")
	var speed := editor.widget("speedo")
	var dst := bounds * Vector2(0.72, 0.75)
	await _move(speed.get_center(), dst)
	_check(editor.selected == "speedo" and editor.widget("speedo").get_center().distance_to(dst) < 1, "drag the speedometer")
	await _button("plus")
	_check(editor.widget("speedo").size.x > speed.size.x and editor.widget("speedo").has_point(editor.widget("rpm").get_center()), "resizing carries the rev strip")
	var resized := editor.widget("speedo")
	await _move(resized.position, resized.position + resized.size * 0.2)
	_check(editor.widget("speedo").size.x < resized.size.x and editor.widget("speedo").end.distance_to(resized.end) < 1, "corner resize keeps the opposite corner in place")
	var map := editor.widget("map")
	await _move(map.get_center(), bounds * Vector2(0.18, 0.54))
	_check(editor.selected == "map" and editor.widget("map") != map, "move the minimap")
	await _button("default")
	_check(editor.widget("map") == map and editor.widget("speedo") != speed, "reset only the selected widget")
	await _button("cancel")
	_check(not editor.visible and d.time.paused, "cancel returns to pause")
	await _open()
	_check(editor.widget("map") == map and editor.widget("speedo") == speed, "cancel discards all changes")
	if d.touch != null:
		for key: String in HudLayout.PEDALS:
			var base: Rect2 = editor.bases[key]
			var track := editor.widget(key)
			_check(track.size.is_equal_approx(base.size * 0.8) and track.get_center().is_equal_approx(base.get_center()), key + " defaults to 80% around its original center")
		await _button("plus")
		_check(is_equal_approx(editor._factor("brake_track"), 0.9), "the editor uses the original scale")
		await _button("default")
		_check(is_equal_approx(editor._factor("brake_track"), 0.8), "reset restores 80%")
		await _button("middle")
		var brake := editor.widget("brake_track")
		_check(absf(brake.get_center().y - bounds.y / 2) < 1 and absf(editor.widget("throttle_track").get_center().y - bounds.y / 2) < 1, "mid grip centers both pedals")
		var end := Vector2(brake.get_center().x, brake.end.y)
		await _move(end, end - Vector2(0, brake.size.y * 0.2))
		var edited := editor.widget("brake_track")
		_check(absf(edited.position.y - brake.position.y) < 1 and edited.size.y < brake.size.y, "dragging one stop preserves the other")
		_check(boost.has_area() and fly.has_area(), "Roadster buttons appear in the touch editor")
		var right := bounds * Vector2(0.76, 0.60)
		await _move(boost.get_center(), right)
		await _button("plus")
		var moved := editor.widget("boost")
		_check(moved.get_center().is_equal_approx(right) and moved.size.is_equal_approx(boost.size * 1.1) and editor.widget("fly") == fly, "move and enlarge only Boost")
		var left := bounds * Vector2(0.34, 0.78)
		await _move(fly.get_center(), left)
		var corner := editor.widget("fly").end
		await _move(corner, corner - fly.size * 0.2)
		_check(editor.widget("fly").size.is_equal_approx(fly.size * 0.8) and editor.widget("boost") == moved, "resize Fly independently by its corner")
		_check(d.receiver.brake == 0 and d.receiver.throttle == 0 and not (d.receiver.buttons & (PhoneReceiver.BOOST | PhoneReceiver.FLY)), "editing cannot drive the car")
	else:
		await _button("next")
		_check(editor.selected == "rpm", "cycle to the rev strip inside the speedometer")
		await _move(editor.widget("rpm").get_center(), bounds * Vector2(0.52, 0.84))
		_check(editor.widget("speedo") == speed and not speed.intersects(editor.widget("rpm")), "move the tachometer independently")
	await _button("save")
	_check(not editor.visible and d.time.paused, "save returns to pause")
	var path := "user://hud_test_%d.cfg" % OS.get_process_id()
	_check(HudLayout.write_layout(path, editor._saved) == OK and HudLayout.read_layout(path) == editor._saved, "layout survives a config round trip")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	d.time.resume()
	await _wait(8)
	if d.touch != null:
		var p := d.touch._r("brake_track").get_center()
		_press(p, true)
		await _wait(5)
		_check(absf(d.receiver.brake - 0.5) < 0.01, "saved bar midpoint delivers half brake in the game")
		_press(p, false)
		for key: String in ["boost", "fly"]:
			var r := d.touch._r(key)
			var point := r.get_center() + Vector2(r.size.x * 0.48, 0)
			_press(point, true)
			await _wait()
			var bit := PhoneReceiver.BOOST if key == "boost" else PhoneReceiver.FLY
			_check((d.receiver.buttons & bit) != 0 and d.receiver.throttle == 0 and d.receiver.brake == 0, key + " responds at its resized edge without pedal input")
			_press(point, false)
			await _wait()
			_check((d.receiver.buttons & bit) == 0, key + " releases")
		for old: Rect2 in [boost, fly]:
			_press(old.get_center(), true)
			_check(d.touch._owned("brake"), "old button position returns to the brake")
			_press(old.get_center(), false)
	d.time.pause()
	await _wait()
	await _open()
	await _button("reset")
	await _button("save")
	_check(editor._saved.is_empty(), "reset all restores the defaults")
	if d.touch != null:
		await _wait()
		_check(d.touch._r("boost") == boost and d.touch._r("fly") == fly, "reset all restores both Roadster buttons")
		for key: String in HudLayout.PEDALS:
			var base := TouchControls.pedal_track(d.touch.size.y, d.touch._l["u"], 0.0)
			_check(d.touch._r(key).size.is_equal_approx(base.size * 0.8), "reset all restores " + key + " to 80% in play")
	print("hud_layout_test: %d failures" % failures)
	quit(0 if failures == 0 else 1)
