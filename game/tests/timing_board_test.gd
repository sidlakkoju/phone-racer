extends SceneTree

var director: RaceDirector
var board: TimingBoard
var sim_time := 0.0
var max_time := 600.0
var checks := 0
var failures := 0
var order_changes := 0
var last_codes := PackedStringArray()
var seen_states := {}
var check_t := 0.0
var done_t := -1.0


func _initialize() -> void:
	_setup.call_deferred()


func _env(key: String, fallback: String) -> String:
	var v := OS.get_environment(key)
	return v if v != "" else fallback


func _setup() -> void:
	var world := Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	var track := RaceTrack.new()
	world.add_child(track)
	director = RaceDirector.new()
	director.track = track
	director.settings = RaceSettings.new()
	world.add_child(director)
	get_root().add_child(world)
	await process_frame
	if track.furniture == null:
		_fail("no furniture (FURNITURE=0?)")
		quit(1)
		return
	board = track.furniture.get_node_or_null("TimingBoard") as TimingBoard
	if board == null:
		_fail("no TimingBoard under the furniture")
		quit(1)
		return
	track.furniture.race = director
	director.settings.ai_level = float(_env("LEVEL", "3"))
	director.settings.laps = float(_env("LAPS", "3"))
	director.settings.opponents = float(_env("CARS", "7"))
	director.seed_value = int(_env("SEED", "5"))
	director.bot_level = 3
	max_time = float(_env("MAX_TIME", "600"))
	var idle := board.compose()
	if idle.get("kind", "") != "timing":
		_fail("before the race the board should show timing, got %s" % idle.get("kind", ""))
	director.start_race(null)
	print("timing board test: %d cars, %d laps" % [director.competitors.size(), director.laps])


func _fail(msg: String) -> void:
	failures += 1
	print("FAIL ", msg)


func _physics_process(delta: float) -> bool:
	if director == null or director.competitors.is_empty() or board == null:
		return false
	sim_time += delta
	check_t -= delta
	if check_t <= 0.0:
		check_t = 0.5
		_check()
	if director.state == RaceDirector.State.DONE or _all_finished():
		if done_t < 0.0:
			done_t = sim_time
		elif sim_time - done_t > 1.0:
			_check()
			_finish()
	elif sim_time > max_time:
		_fail("race did not finish in %.0f s" % max_time)
		_finish()
	return false


func _all_finished() -> bool:
	for c in director.competitors:
		if not c.finished:
			return false
	return true


func _check() -> void:
	var m := board.compose()
	checks += 1
	if m.get("kind", "") != "race":
		_fail("board kind %s during the race" % m.get("kind", ""))
		return
	var order := director.standings()
	var rows: Array = m["rows"]
	if rows.size() != order.size():
		_fail("board has %d rows, race has %d cars" % [rows.size(), order.size()])
		return
	seen_states[m["state"]] = true
	var codes := PackedStringArray()
	for i in order.size():
		var c: Competitor = order[i]
		var r: Array = rows[i]
		codes.append(r[1])
		if r[0] != c.position or r[1] != TimingBoard.code(c) or r[3] != c.is_player or r[5] != c.finished:
			_fail("row %d shows %s, race has P%d %s player=%s finished=%s" % [i, str(r.slice(0, 4)), c.position, c.name, c.is_player, c.finished])
		if m["state"] == "race" and i == 0 and r[2] != "LEADER":
			_fail("leader gap %s" % r[2])
		if m["state"] == "race" and i > 0 and not String(r[2]).begins_with("+"):
			_fail("gap for P%d is %s" % [c.position, r[2]])
		if m["state"] == "race" and i > 1 and not String(r[2]).contains("LAP") and not String(rows[i - 1][2]).contains("LAP"):
			if String(r[2]).to_float() < String(rows[i - 1][2]).to_float():
				_fail("gap for P%d %s is smaller than P%d %s" % [c.position, r[2], c.position - 1, rows[i - 1][2]])
	var leader: Competitor = order[0]
	if m["lap"] != clampi(leader.crossings, 1, director.laps) or m["laps"] != director.laps:
		_fail("lap %d / %d, leader on %d / %d" % [m["lap"], m["laps"], leader.crossings, director.laps])
	if m["clock"] != TimingBoard.clock_text(director.race_clock):
		_fail("clock %s vs %.1f" % [m["clock"], director.race_clock])
	if not last_codes.is_empty() and codes != last_codes:
		order_changes += 1
		print("t=%5.1f  %s" % [director.race_clock, " ".join(board.lines(m))])
	last_codes = codes
	var live := board.model
	if live.get("kind", "") == "race" and (live["rows"] as Array).size() != rows.size():
		_fail("live board model has %d rows" % (live["rows"] as Array).size())


func _finish() -> void:
	var m := board.compose()
	if m.get("state", "") != "finish":
		_fail("final state %s, want finish" % m.get("state", ""))
	else:
		var rows: Array = m["rows"]
		for i in mini(rows.size(), director.finish_order.size()):
			var c: Competitor = director.finish_order[i]
			if rows[i][1] != TimingBoard.code(c):
				_fail("finish row %d is %s, finish order has %s" % [i, rows[i][1], c.name])
		if rows.size() > 0 and rows[0][2] != TimingBoard.lap_text(director.finish_order[0].finish_time):
			_fail("winner shows %s" % rows[0][2])
	for s in ["grid", "race", "finish"]:
		if not seen_states.has(s):
			_fail("never saw state %s" % s)
	print("\n".join(board.lines(m)))
	print("checks %d, order changes on the board %d, failures %d" % [checks, order_changes, failures])
	print("PASS" if failures == 0 else "FAILED")
	quit(0 if failures == 0 else 1)
