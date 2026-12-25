extends SceneTree

var failures := 0


class Recorder:
	extends RefCounted
	var continuous := {}
	var transients: Array = []
	var thuds: Array = []

	func set_continuous(which: int, intensity: float, sharpness: float) -> void:
		continuous[which] = [intensity, sharpness]

	func transient(intensity: float, sharpness: float, delay: float) -> void:
		transients.append([snappedf(intensity, 0.001), sharpness, delay])

	func thud(intensity: float, duration: float) -> void:
		thuds.append([intensity, duration])


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	var link := HapticsLink.new()
	link.tuning = HapticsTuning.new()
	link.tuning.master = 1.0
	var f := CarFeedback.new()
	link.feedback = f
	var r := Recorder.new()
	var dt := 1.0 / 120.0
	f.steer_weight = 0.5
	f.throttle = 1.0
	f.speed_kmh = 100.0
	f.rpm_norm = 0.8
	link.tick_with(r, dt)
	var body: Array = r.continuous.get(0, [0.0, 0.0])
	var expect := minf(0.22, 0.5 * link.tuning.load_feel * 0.3) + link.tuning.engine_feel * 0.15 * (0.3 + 0.7 * 0.8)
	_check(absf(body[0] - expect) < 0.001 and body[1] == -0.1, "body hum = load + engine, as in HapticsPlayer (%.3f)" % body[0])
	_check(r.transients.is_empty(), "no clicks on the first frame")
	f.rear_slip = 0.6 / link.tuning.slip_feel
	link.tick_with(r, dt)
	_check(r.transients.size() == 2 and r.transients[0][1] == 0.55 and r.transients[1][2] == 0.045, "slip breaking away gives the double click")
	var tex: Array = r.continuous.get(1, [0.0, 0.0])
	_check(tex[0] > 0.5 and tex[1] == -0.05, "rear slip onset drives the texture player (%.2f)" % tex[0])
	r.transients.clear()
	f.rear_slip = 0.0
	link.tick_with(r, dt)
	_check(r.transients.size() == 1 and r.transients[0][1] == 0.3, "grip coming back gives the regain click")
	r.transients.clear()
	f.shift_count += 1
	f.last_shift_up = true
	link.tick_with(r, dt)
	_check(r.transients.size() == 1 and r.transients[0][1] == 1.0, "up-shift is one sharp click")
	r.transients.clear()
	f.shift_count += 1
	f.last_shift_up = false
	link.tick_with(r, dt)
	_check(r.transients.size() == 2 and r.transients[1][2] == 0.07, "down-shift is two softer clicks")
	r.transients.clear()
	f.landing_count += 1
	f.landing = 0.5 / link.tuning.bump_feel
	link.tick_with(r, dt)
	_check(r.thuds.size() == 1 and absf(r.thuds[0][1] - 0.17) < 0.001, "a landing gives a decaying thud")
	f.curb_hits += 1
	f.offtrack_count += 1
	r.transients.clear()
	link.tick_with(r, dt)
	_check(r.transients.size() == 4, "a curb hit and leaving the track each give their double click")
	r.transients.clear()
	f.limiter = true
	for i in 12:
		link.tick_with(r, dt)
	_check(r.transients.size() == 1 and r.transients[0][1] == 0.95, "the rev limiter ticks at 12 Hz")
	r.transients.clear()
	f.limiter = false
	f.curb = 0.5 / link.tuning.curb_feel
	f.curb_hz = 40.0
	for i in 120:
		link.tick_with(r, dt)
	_check(r.transients.size() == 10, "curbs at 40 Hz rumble as 10 pulses a second (%d)" % r.transients.size())
	for knob: String in ["master", "bump_feel"]:
		link.tuning.set(knob, 0.0)
		f.curb = 0.0
		link.tick_with(r, dt)
		r.transients.clear()
		r.thuds.clear()
		f.bump = 1.0
		f.bump_count += 1
		f.landing_count += 1
		link.tick_with(r, dt)
		_check(r.transients.is_empty() and r.thuds.is_empty(), "bumps and landings are silent with %s at 0" % knob)
		link.tuning.set(knob, 1.0)
		link.tick_with(r, dt)
		_check(r.transients.is_empty() and r.thuds.is_empty(), "and none is replayed when %s comes back" % knob)
		f.bump_count += 1
		link.tick_with(r, dt)
		_check(r.transients.size() == 1 and r.transients[0][0] == 1.0, "the next bump is felt again")
	link.free()
	f.free()
	print("haptics_local_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)
