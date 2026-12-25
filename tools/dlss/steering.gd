extends SceneTree
## Linux player, real time (no --fixed-fps), PHONE_RACER_PORT=0.
## Inject on an independent clock, through the real controller packet path.
## Join each [steer] id to the first REAL native present bearing that marker.
## All timestamps use the engine's monotonic microsecond clock. This excludes
## sensor, Wi-Fi, compositor, panel and scanout delay.

const COUNT := 48
const PERIOD_US := 313370
const PULSE_US := 75000
const DELAY_US := 320000

var drive: DriveScene
var sender := Thread.new()
var skip := OS.get_environment("STEER_SKIP") == "1"
var headless := DisplayServer.get_name() == "headless"
var epoch := 0
var previous := 0.0
var resting_yaw := 0.0
var pending := 0.0
var times := PackedInt64Array()
var frames := PackedInt64Array()
var position := Vector3.ZERO
var total_frames := 0
var max_offset := 0.0


func _initialize() -> void:
	if OS.get_environment("PHONE_RACER_PORT") != "0":
		push_error("Use PHONE_RACER_PORT=0 for the steering benchmark")
		quit(1)
		return
	seed(241)
	OS.set_environment("GODOT_DLSS_FG_EVENT", "0")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	drive.carried_settings.graphics = Graphics.tier_index()
	drive.carried_settings.lighting = 3
	drive.carried_settings.opponents = 11
	root.add_child(drive)
	_start.call_deferred()


func _start() -> void:
	drive.goto("race")
	drive.camera.set_mode(ChaseCamera.CHASE)
	if not headless:
		RenderingServer.frame_pre_draw.connect(_sample)


func _process(_delta: float) -> bool:
	if epoch == 0:
		if drive.car.hold or not drive.race.racing:
			return false
		var port := drive.receiver._udp.get_local_port()
		if port < 1 or drive.receiver.local or not drive.track.wet:
			push_error("Requires a wet desktop race with a UDP receiver")
			quit(1)
			return false
		# Leave space behind the grid so following cars cannot nudge the test.
		var i := drive.track.points.size() - 60
		drive.car.reset_to(Transform3D(Basis.looking_at(drive.track.tangents[i]), drive.track.points[i] + Vector3.UP * 0.7))
		drive.camera.snap()
		position = drive.car.global_position
		epoch = Time.get_ticks_usec()
		print("[steer-start] epoch=", epoch, " cars=", drive.race.competitors.size(), " screen=", root.size, " skip=", skip)
		if sender.start(_send.bind(port, epoch, skip)) != OK:
			push_error("Could not start input thread")
			quit(1)
		return false
	if headless:
		_sample()
	if not sender.is_alive():
		_finish()
	return false


# Keep the sender independent of frame pacing and the 120 Hz simulation.
# The paired, alternating pulses approximately cancel both yaw and offset.
static func _send(port: int, start: int, no_pulses: bool) -> PackedInt64Array:
	var udp := PacketPeerUDP.new()
	var sent := PackedInt64Array()
	if udp.set_dest_address("127.0.0.1", port) != OK:
		return sent
	var p := PackedByteArray()
	p.resize(PhoneReceiver.INPUT_SIZE)
	p.encode_u16(0, PhoneReceiver.MAGIC)
	p[2] = PhoneReceiver.VERSION
	p[3] = PhoneReceiver.TYPE_INPUT
	for i in COUNT * 2 + 1:
		var pair := (i - 1) >> 1
		var at := 0 if i == 0 else DELAY_US + pair * PERIOD_US + (0 if i % 2 else PULSE_US)
		var direction := 1 if pair % 4 in [0, 3] else -1
		p.encode_float(16, deg_to_rad(6.0) * direction if i % 2 and not no_pulses else 0.0)
		p.encode_float(20, 0.2 if at < 4000000 else 0.02)
		p.encode_u32(4, i + 1)
		OS.delay_usec(maxi(0, start + at - Time.get_ticks_usec()))
		var now := Time.get_ticks_usec()
		p.encode_u64(8, now)
		if udp.put_packet(p) != OK:
			break
		if i % 2:
			sent.append(now)
		while udp.get_available_packet_count() > 0:
			udp.get_packet()
	OS.delay_usec(PERIOD_US - PULSE_US)
	return sent


func _sample() -> void:
	if epoch == 0:
		return
	total_frames += 1
	var car := drive.car
	var idx := drive.track.nearest(car.global_position, drive._track_index)
	max_offset = maxf(max_offset, absf(drive.track.lateral_offset(car.global_position, idx)))
	if car.input_steer != 0.0 and previous == 0.0:
		pending = signf(car.input_steer)
	previous = car.input_steer
	# Compare against the last neutral frame. Residual steering from the prior
	# pulse and countersteer assist can persist after input returns to zero.
	var w := car.wheels[0]
	var pivot := w.pivot.get_global_transform_interpolated().basis
	var steered := w.steered.get_global_transform_interpolated().basis
	var yaw := -pivot.x.dot(steered.z)
	if car.input_steer == 0.0:
		resting_yaw = yaw
		pending = 0.0
	elif (yaw - resting_yaw) * pending > 0.00001:
		times.append(Time.get_ticks_usec())
		frames.append(Engine.get_frames_drawn())
		OS.set_environment("GODOT_DLSS_FG_EVENT", str(times.size()))
		pending = 0.0


func _finish() -> void:
	var sent: PackedInt64Array = sender.wait_to_finish()
	var end := Time.get_ticks_usec()
	var distance := position.distance_to(drive.car.global_position)
	var ok := sent.size() == COUNT and times.size() == (0 if skip else COUNT)
	ok = ok and drive.receiver.received == COUNT * 2 + 1 and drive.receiver.lost == 0
	ok = ok and distance > 100.0 and max_offset < RaceTrack.HALF_WIDTH and drive.track.wet
	for i in mini(sent.size(), times.size()):
		print("[steer] id=%d input=%d response=%d frame=%d" % [i + 1, sent[i], times[i], frames[i]])
		if times[i] < sent[i] or times[i] >= sent[i] + PERIOD_US:
			ok = false
	print("[steer-end] end=%d frames=%d sent=%d seen=%d distance=%.1f speed=%.1f offset=%.2f ok=%s" % [
			end, total_frames, sent.size(), times.size(), distance,
			drive.car.speed, max_offset, ok])
	for c in drive.race.competitors:
		c.driver = null
	quit(0 if ok else 1)
