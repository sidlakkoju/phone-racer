extends SceneTree
## In a split screen every player has their own guard: only the one who leaves the world
## fades out, in their own pane, and comes back to the road.
## PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path game --script res://tests/bounds_split_test.gd

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _ticks(n: int) -> void:
	for i in n:
		await physics_frame


## Far out over the mountains, high up.
func _throw(car: Car) -> void:
	car.reset_to(Transform3D(Basis(), Vector3(2200, 500, 300)))


func _black(p: LocalPlayer) -> ColorRect:
	return p.hud.get_node("BoundsFade")


func _run() -> void:
	SplitDebug.players = 3
	await _ticks(60)
	for mode: String in ["track", "race"]:
		drive.goto(mode)
		await _ticks(720 if mode == "race" else 30)
		for i in 3:
			var p := drive.players.list[i]
			var still := drive.players.list[(i + 1) % 3]
			var returns := [0]
			var count := func() -> void: returns[0] += 1
			p.guard.returned.connect(count)
			_throw(p.car)
			var seen := false
			var others := false
			# In a race, the car before may be parked on the nearest place: that takes 4 s.
			for t in 720:
				await physics_frame
				seen = seen or (_black(p).visible and _black(p).color.a > 0.9)
				others = others or _black(still).visible
			p.guard.returned.disconnect(count)
			var at := p.car.global_position
			# Free driving may bring it to the runway.
			var off := absf(drive.track.lateral_offset(at, drive.track.nearest(at, -1))) if mode == "race" else absf(at.z - Playground.CENTER.z - Playground.RUNWAY_Z)
			_check(seen and not others, "%s: only %s's view goes black" % [mode, p.title()])
			_check(returns[0] == 1 and not _black(p).visible and off < RaceTrack.HALF_WIDTH + 1.0, "%s: %s is back on the road (%.1f m from its middle)" % [mode, p.title(), off])
	drive.goto("track")
	await _ticks(30)
	var two := drive.players.list[1]
	two.receiver.process_mode = Node.PROCESS_MODE_DISABLED
	two.receiver.connected = true
	two.receiver.last_packet_age_usec = 0
	two.receiver.buttons = PhoneReceiver.FLY | PhoneReceiver.BOOST
	_throw(two.car)
	await _ticks(480)
	_check(not two.guard.outside() and two.car.linear_velocity.length() < 1.0, "held Fly and Boost don't relaunch player 2")
	print("FAILED %d" % failures if failures else "all ok")
	quit(1 if failures else 0)
