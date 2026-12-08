extends SceneTree


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	get_root().add_child(d)
	_go.call_deferred()


func _go() -> void:
	for i in 5:
		await process_frame
	var d := DriveScene.current
	var table := TrackTune.grip_table(d.race.line, d.car.tuning.car_id)
	var grips := []
	for t in table:
		grips.append(snappedf(t.tire_grip, 0.01))
	var ok := table.size() > 1
	print("%s  grip table for %s has %d tunes %s" % ["PASS" if ok else "FAIL", d.car.tuning.car_id, table.size(), str(grips)])
	print("grip_table_test: %d failures" % (0 if ok else 1))
	quit(0 if ok else 1)
