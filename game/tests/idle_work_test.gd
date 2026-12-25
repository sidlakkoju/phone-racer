extends SceneTree
## The per-frame work the game skips when it can't change anything: the
## playground's parked cars frozen while no car is near, and the AI tuner's
## key rebuilt only when the tuning changes. Neither may change behaviour. A tuner that
## can't start is tried once.
##   PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path . --script res://tests/idle_work_test.gd

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	var d: DriveScene = load("res://scenes/drive.tscn").instantiate()
	d.open_menu = 0
	get_root().add_child(d)
	_go.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _go() -> void:
	await _frames(10)
	var d := DriveScene.current
	var pg := d.playground
	var row := Playground.CENTER + Playground.LINEUP_AT
	# Away on the circuit: the parked cars settle, then freeze.
	d.car.reset_to(Transform3D(Basis(), row + Vector3(0, 0.7, 700)))
	d.car.hold = true
	pg.reset_lineup()
	_check(not pg.lineup[0].freeze, "a reset lineup starts awake, to settle on its springs")
	await _frames(120 * 4)
	var parked := pg.lineup.all(func(c: Car) -> bool: return c.freeze and c.process_mode == Node.PROCESS_MODE_DISABLED)
	_check(parked, "with no car within %d m, still parked cars are frozen" % Playground.LINEUP_AWAKE)
	var poses: Array[Transform3D] = []
	for c in pg.lineup:
		poses.append(c.global_transform)
	# Coming back wakes them before the car gets there, where they stood.
	d.car.reset_to(Transform3D(Basis(), row + Vector3(0, 0.7, 250)))
	d.car.hold = true
	await _frames(2)
	var awake := pg.lineup.all(func(c: Car) -> bool: return not c.freeze and c.process_mode == Node.PROCESS_MODE_INHERIT)
	_check(awake, "a car within %d m wakes them" % Playground.LINEUP_AWAKE)
	await _frames(120)
	var moved := 0.0
	for k in pg.lineup.size():
		moved = maxf(moved, pg.lineup[k].global_position.distance_to(poses[k].origin))
	_check(moved < 0.002, "woken cars stay where they were frozen (moved %.4f m)" % moved)
	_check(pg.lineup.all(func(c: Car) -> bool: return not c.freeze), "they stay awake while a car is near")

	# The tuner's cached key always equals the key built from scratch.
	var tuner := d.ai_tuner
	var t := d.car.tuning
	var same := tuner._current_key() == AiTuner.tuning_key(t)
	var grip := t.tire_grip
	t.tire_grip = grip + 0.01
	same = same and tuner._current_key() == AiTuner.tuning_key(t)
	var curve := t.torque_curve.duplicate()
	t.torque_curve[1] += 5.0
	same = same and tuner._current_key() == AiTuner.tuning_key(t)
	t.tire_grip = grip
	t.torque_curve = curve
	same = same and tuner._current_key() == AiTuner.tuning_key(t)
	_check(same, "the tuner's cached key follows every change to the tuning")
	var t0 := Time.get_ticks_usec()
	for i in 200:
		AiTuner.tuning_key(t)
	var full := (Time.get_ticks_usec() - t0) / 200.0
	t0 = Time.get_ticks_usec()
	for i in 200:
		tuner._current_key()
	var cached := (Time.get_ticks_usec() - t0) / 200.0
	print("tuning key: %.0f us built, %.0f us checked" % [full, cached])
	_check(cached < full, "checking the cached key is cheaper than building it")
	# A tuner that can't start, as on the web, isn't asked again. An empty track is refused too.
	var native := d.track.native
	d.track.native = NativeTrack.new()
	tuner._start("can't start")
	d.track.native = native
	_check(not tuner.running() and tuner._done_keys.has("can't start"), "a tuner that can't start isn't tried again")
	print("idle_work_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
