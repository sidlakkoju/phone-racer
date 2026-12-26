extends SceneTree

## The COPV refill pad in the pit lane: drive onto it, stop, and the tanks fill in five
## seconds; leave early and the refill stops. With the keyboard, then as a phone.
##
##   PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path game --script res://tests/refill_test.gd

const TICK := 1.0 / 120.0

var drive: DriveScene
var pad: RefillPad
var failed := false
var phone := false
## Whose car the helpers drive.
var car: Car
var receiver: PhoneReceiver
var feedback: CarFeedback


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)
	_go()


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	failed = failed or not ok


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _pedals(throttle: bool, brake: bool, boost := false) -> void:
	if phone:
		receiver.throttle = float(throttle)
		receiver.brake = float(brake)
		receiver.buttons = PhoneReceiver.BOOST if boost else 0
	else:
		_key(KEY_W, throttle)
		_key(KEY_S, brake)
		_key(KEY_SPACE, boost)


func _wait(seconds: float) -> void:
	for i in roundi(seconds / TICK):
		await physics_frame


func _supply() -> float:
	return car._core.copv_levels(-1).y


func _time() -> float:
	return car._core.refill_time(-1)


## Metres still to go to the middle of the pad.
func _ahead() -> float:
	return (pad.place.affine_inverse() * car.global_position).z


## Drives forward and stops with the car's middle on the pad's.
func _pull_in() -> void:
	for i in 2400:
		var to_go := _ahead()
		var speed := car.linear_velocity.length()
		if to_go < 1.0 and speed < 0.4:
			break
		var target := minf(sqrt(maxf(to_go, 0.0) * 8.0), 12.0)
		_pedals(speed < target - 0.5 and to_go > 0.5, speed > target)
		await physics_frame
	_pedals(false, false)


## From back in the pit lane, burn some gas and stop on the pad.
func _arrive() -> void:
	var xf := pad.place * Transform3D(Basis(), Vector3(0, 0, 45.0))
	xf.origin.y = drive.track.surface_height(xf.origin.x, xf.origin.z) + 0.7
	car.reset_to(xf)
	await _wait(1.0)
	_pedals(true, false, true)
	await _wait(0.6)
	_pedals(false, false)
	await _wait(0.05)
	await _pull_in()


func _go() -> void:
	await _wait(0.5)
	pad = drive.refill_pad
	_seat(drive.players.list[0])
	drive.ai_tuner.process_mode = Node.PROCESS_MODE_DISABLED
	_check(drive.car.definition.id == "roadster" and pad.visible, "the pad shows for the Roadster")
	var t := drive.track
	var i := t.nearest(pad.place.origin, -1)
	var lateral := absf(t.lateral_offset(pad.place.origin, i))
	_check(lateral - pad.half.x > t.surfaces.pad[6] and lateral + pad.half.x < t.surfaces.pad[7], "the pad is inside the pit lane (%.1f m from the centre line)" % lateral)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var q := pad.place * Vector3(x * pad.half.x, 0, z * pad.half.y)
			_check(t.surface_kind(q, i) == RaceTrack.Surface.ROAD, "its corner %d %d is paved" % [x, z])
	for by_phone: bool in [false, true]:
		phone = by_phone
		if phone:
			_connect_phone()
		await _runs("phone" if phone else "keyboard")
	await _rewind()
	await _two_players()
	await _other_car()
	quit(1 if failed else 0)


func _seat(p: LocalPlayer) -> void:
	car = p.car
	receiver = p.receiver
	feedback = p.feedback


func _connect_phone() -> void:
	receiver.process_mode = Node.PROCESS_MODE_DISABLED
	receiver.connected = true
	receiver.last_packet_age_usec = 1000


func _runs(who: String) -> void:
	await _arrive()
	_check(pad.holds(car), "%s: stopped on the pad (%.1f m off its middle)" % [who, _ahead()])
	var before := _supply()
	var taps := feedback.bump_count
	_check(before < 0.95, "%s: arrived with %d%% of the gas" % [who, roundi(before * 100)])
	var left := RefillPad.SECONDS - _time()
	await _wait(left - 0.1)
	_check(_supply() < 1.0 and _supply() > before, "%s: still filling just before five seconds (%.1f%%)" % [who, _supply() * 100])
	await _wait(0.2)
	_check(_supply() == 1.0 and _time() == RefillPad.SECONDS, "%s: full after five seconds" % who)
	_check(feedback.bump_count > taps, "%s: a tap on the phone when full" % who)
	_check(car.fuel_percent() == 100, "%s: the phone is told 100%%" % who)

	await _arrive()
	before = _supply()
	await _wait(2.0)
	var at_exit := _supply()
	_check(at_exit > before and at_exit < 1.0, "%s: two seconds gives part of a tank (%d%% to %d%%)" % [who, roundi(before * 100), roundi(at_exit * 100)])
	_pedals(true, false)
	await _wait(0.5)
	at_exit = _supply()
	_check(_time() == 0.0 and pad.holds(car), "%s: pulling away cancels the refill" % who)
	await _wait(1.5)
	_pedals(false, true)
	await _wait(0.4)
	_pedals(false, false)
	_check(not pad.holds(car) and _supply() == at_exit and at_exit < 1.0, "%s: the gas taken on stays, and no more comes" % who)


func _rewind() -> void:
	phone = false
	drive.receiver.connected = false
	await _arrive()
	await _wait(5.2)
	_check(_supply() == 1.0, "full before rewinding")
	drive.time.hold_rewind = true
	await _wait(1.5)
	drive.time.hold_rewind = false
	await _wait(0.1)
	drive.time.resume()
	await _wait(0.1)
	var time := _time()
	_check(time > 1.0 and time < RefillPad.SECONDS and _supply() < 1.0, "rewind goes back into the refill (%.1f s, %d%%)" % [time, roundi(_supply() * 100)])
	await _wait(RefillPad.SECONDS - time + 0.1)
	_check(_supply() == 1.0, "and it finishes from there")


## Player 2 on a split screen refills too, and only their own car.
func _two_players() -> void:
	SplitDebug.players = 2
	await _wait(0.5)
	drive.car.reset_to(drive.track.start_transform())
	_seat(drive.players.list[1])
	phone = true
	_connect_phone()
	await _runs("player 2")
	_check(drive.car._core.refill_time(-1) == 0.0 and not pad.holds(drive.car), "player 1, away from the pad, gets nothing")
	receiver.connected = false
	SplitDebug.players = 0
	await _wait(0.5)
	_seat(drive.players.list[0])


func _other_car() -> void:
	drive.race.settings.car = 0.0 if CarCatalog.get_car(0).id != "roadster" else 1.0
	await _wait(0.5)
	_check(drive.car.definition.id != "roadster" and not pad.visible, "no pad for the %s" % drive.car.definition.id)
