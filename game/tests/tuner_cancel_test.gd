extends SceneTree
## Cancelling a background AI tune must not hold up a frame, whatever the worker is doing.
##   PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path . --script res://tests/tuner_cancel_test.gd

const LIMIT_MS := 50.0

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	get_root().add_child(d)
	_go.call_deferred()


func _go() -> void:
	for i in 10:
		await physics_frame
	var race := DriveScene.current.race
	var tuning := DriveScene.current.car.tuning
	var out := OS.get_user_data_dir().path_join("tuner_cancel_test.tres")
	var tuner := NativeTuner.new()
	# Without a cached line the worker starts by solving one, as on a drawn track.
	_check(tuner.start(race.track.native, tuning, race.tune, "", out, 2, 1.0), "a tune starts")
	OS.delay_msec(100)
	_check(tuner.is_running(), "it is still running after 0.1 s")
	var ms := _time(tuner.cancel)
	_check(ms < LIMIT_MS, "cancelling it takes %.1f ms" % ms)
	_check(not tuner.is_running(), "it no longer counts as running")

	tuner.start(race.track.native, tuning, race.tune, "", out, 2, 1.0)
	OS.delay_msec(100)
	ms = _time(func() -> void: tuner.start(race.track.native, tuning, race.tune, "", out, 2, 1.0))
	_check(ms < LIMIT_MS, "starting another tune over it takes %.1f ms" % ms)
	_check(tuner.is_running() and not tuner.is_finished(), "the new tune runs")
	OS.delay_msec(100)
	ms = _time(func() -> void: tuner = null)
	_check(ms < LIMIT_MS, "dropping the tuner takes %.1f ms" % ms)
	_check(not FileAccess.file_exists(out), "no cancelled tune was saved")
	print("tuner_cancel_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)


static func _time(f: Callable) -> float:
	var t0 := Time.get_ticks_usec()
	f.call()
	return (Time.get_ticks_usec() - t0) / 1000.0
