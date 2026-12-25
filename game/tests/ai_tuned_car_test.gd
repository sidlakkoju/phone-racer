extends SceneTree
## A tune that finishes after the player switched car counts for the car it was made for.
##   PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path . --script res://tests/ai_tuned_car_test.gd

const LIMIT := 60000

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TRACKS_DIR", "user://ai_tuned_car_test_%d" % OS.get_process_id())
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 1
	get_root().add_child(d)
	_go.call_deferred()


func _until(done: Callable) -> bool:
	var end := Time.get_ticks_msec() + LIMIT
	while not done.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _go() -> void:
	await process_frame
	var stroke := PackedVector2Array()
	for i in 200:
		var a := TAU * i / 200.0
		stroke.append(Vector2(380, 165) + Vector2(300 * cos(a), 120 * sin(a)))
	var rec := UserTracks.create(stroke, 1600.0, "Oval")
	var id := UserTracks.catalog_id(rec)
	DriveScene.current.menu.set_value("car", "roadster")
	DriveScene.current.menu.set_value("track", id)
	_check(await _until(func() -> bool: return DriveScene.current != null and not DriveScene.current.track_building() and DriveScene.current.built_track_id() == id), "the drawn track opens")
	var d := DriveScene.current
	var tuner := d.ai_tuner
	tuner.budget = 0.1
	_check(await _until(tuner.running), "the AI starts tuning for the Roadster")
	_check(d.menu.ai_status(id)["state"] == "tuning", "and the menu says so")
	d.car.set_definition(CarCatalog.find("gt3rs"))
	# As if this car had been tuned here before, so its own tune doesn't replace the first.
	tuner._done_keys[AiTuner.tuning_key(d.car.tuning)] = true
	d.menu.settings().select_car(CarCatalog.index_of("gt3rs"))
	_check(d.menu.ai_status(id)["state"] != "tuning", "the GT3 RS isn't shown as tuning")
	_check(await _until(func() -> bool: return not tuner.running()), "the tune finishes")
	for i in 5:
		await process_frame
	var tuned: Array = UserTracks.find(rec["id"]).get("ai_tuned", [])
	_check(tuned == ["roadster"], "it counts for the Roadster (%s)" % [tuned])
	UserTracks.remove(rec["id"])
	print("ai_tuned_car_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
