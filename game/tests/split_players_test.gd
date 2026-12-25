extends SceneTree
## Players 2 to 4 get their own cars, controls and race entries, and leave no trace on
## a single-player drive.

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _ticks(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	await _ticks(20)
	var players := drive.players
	_check(players.playing().size() == 1 and not players.splitting() and players.cars().is_empty(), "one player until another joins")
	drive.goto("race")
	await _ticks(5)
	var alone := drive.race.competitors.size()
	_check(alone == int(drive.race.settings.opponents) + 1, "a race alone has the usual grid")
	drive.goto("track")

	SplitDebug.players = 3
	await _ticks(60)
	_check(players.cars().size() == 2 and players.splitting(), "three players share the screen")
	var spots: Array[Vector3] = [drive.car.global_position]
	for c in players.cars():
		for at in spots:
			_check(c.global_position.distance_to(at) > 2.5, "%s starts clear of the others" % c.name)
		spots.append(c.global_position)

	# Hold a throttle on player 2's controller only.
	var two := players.list[1]
	two.receiver.process_mode = Node.PROCESS_MODE_DISABLED
	two.receiver.connected = true
	two.receiver.throttle = 1.0
	drive.goto("track")
	await _ticks(240)
	_check(two.car.speed > 8.0, "player 2's phone drives player 2's car (%.1f m/s)" % two.car.speed)
	_check(absf(drive.car.speed) < 1.0 and absf(players.list[2].car.speed) < 1.0, "and nobody else's")

	drive.goto("race")
	await _ticks(5)
	var humans := drive.race.competitors.filter(func(c: Competitor) -> bool: return c.is_player)
	_check(humans.size() == 3 and drive.race.competitors.size() == alone + 2, "a race adds a place for each player")
	_check(drive.race.player.car == drive.car and two.competitor != null and two.competitor.car == two.car, "each entry has its player's car")
	_check(two.car.hold, "player 2 waits for the lights")
	await _ticks(600)
	_check(two.competitor.car.speed > 8.0 and two.competitor.driver == null, "and drives after them")

	drive.goto("track")
	await _ticks(60)
	two.receiver.throttle = 0.0
	two.receiver.last_packet_age_usec = 0
	two.receiver.buttons = PhoneReceiver.FLY
	var ground := two.car.global_position.y
	await _ticks(240)
	_check(two.car.definition.id != "roadster" or two.car.global_position.y > ground + 1.0, "player 2 can fly the Roadster (%s, %.1f m up)" % [two.car.definition.id, two.car.global_position.y - ground])
	two.receiver.buttons = 0

	SplitDebug.players = 0
	two.receiver.connected = false
	two.receiver.throttle = 0.0
	for p in players.list:
		p.seen = -1
	drive.goto("race")
	await _ticks(5)
	_check(drive.race.competitors.size() == alone and not players.splitting(), "back to one player")
	_check(two.car.process_mode == Node.PROCESS_MODE_DISABLED and not two.car.visible, "and the spare cars are put away")
	drive.menu.open("car")
	await _ticks(5)
	_check(players.playing().size() == 1, "nobody shares the menu")
	print("FAILED %d" % failures if failures else "all ok")
	quit(1 if failures else 0)
