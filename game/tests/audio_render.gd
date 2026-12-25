extends SceneTree

const OUT_RATE := 44100
const TICK := 1.0 / 120.0
const OUT_DIR := "res://../logs/audio"
const SCENARIOS := [
	["01_accel_through_gears", 26.0, false],
	["02_lift_overrun_reapply", 21.0, false],
	["03_limiter_hold", 9.0, true],
	["04_drift_power_oversteer", 14.0, false],
	["05_understeer_scrub", 10.0, false],
	["06_brake_abs_then_lockup", 16.0, false],
	["07_curb_grass_bump_landing", 17.0, true],
	["08_steady_cruise", 18.0, false],
	["09_wheelspin_launch", 8.0, false],
	["10_track_lap", 75.0, false],
	["11_engine_rpm_sweep", 30.0, true],
	["12_idle_hold", 10.0, true],
	["13_long_drift_30s", 34.0, true],
	["14_gravel_trap", 18.0, true],
]

var car: Car
var feedback: CarFeedback
var fake: CarFeedback
var audio: CarAudio
var track: RaceTrack
var world: Node3D
var index := -1
var t := 0.0
var state := {}
var rows: PackedStringArray = []
var only := ""
var settle := 0
var summary: PackedStringArray = []
## Tunnels and bridges on a drawn track (SKETCH_TRACK): per tick, the cover the chase
## camera is in and where, for the offline tunnel effect. TUNNEL_OFF=1 renders without it.
var acoustics: TunnelAcoustics
var tunnel_ticks: Array = []
const CHASE_BACK := 6.0
const CHASE_HEIGHT := 2.3
## AUDIO_VIEW=cockpit: the listener sits behind the engine's sound point, at head height.
const COCKPIT_REACH := CarAudio.SOURCE_SPREAD
const COCKPIT_HEIGHT := 1.1


func _initialize() -> void:
	only = OS.get_environment("AUDIO_ONLY")
	world = Node3D.new()
	var ground := ProvingGround.new()
	world.add_child(ground)
	track = RaceTrack.new()
	world.add_child(track)
	car = Car.new()
	car.tuning = CarTuning.new()
	world.add_child(car)
	feedback = CarFeedback.new()
	feedback.car = car
	world.add_child(feedback)
	fake = CarFeedback.new()
	audio = CarAudio.new()
	audio.offline = true
	audio.car = car
	audio.feedback = feedback
	audio.tuning = AudioTuning.new()
	var car_id := OS.get_environment("AUDIO_CAR") if OS.get_environment("AUDIO_CAR") != "" else "gt3rs"
	car.tuning = CarCatalog.find(car_id).factory_tuning.duplicate()
	car.definition = CarCatalog.find(car_id)
	# CarAudio loads the car's own sound, tuned or not, unless it already has one for this car.
	audio.engine = car.definition.engine_sound.duplicate()
	audio._engine_def = car.definition
	for key in ["cylinders", "flat", "engine_burble", "exhaust_tone", "engine_rasp", "intake_roar", "overrun_crackle", "scream"]:
		var value := OS.get_environment("AUDIO_" + key.to_upper())
		if value != "":
			audio.engine.set(key, float(value))
	world.add_child(audio)
	get_root().add_child(world)


func _report_bank() -> void:
	print("bank render ms: %.0f  clips: %d" % [audio.bank.render_msec, audio.bank.clips.size()])
	var seconds := 0.0
	var bytes := 0
	for clip: AudioClip in audio.bank.clips.values():
		seconds += float(clip.frames) / clip.rate
		bytes += clip.bytes.size()
	print("bank audio seconds: %.1f  memory MB: %.1f" % [seconds, bytes / 1048576.0])
	var slow := audio.bank.job_msec.keys()
	slow.sort_custom(func(a: String, b: String) -> bool: return audio.bank.job_msec[a] > audio.bank.job_msec[b])
	var cpu := 0.0
	for key in slow:
		cpu += audio.bank.job_msec[key]
	var top: PackedStringArray = []
	for key in slow.slice(0, int(OS.get_environment("AUDIO_TOP")) if OS.get_environment("AUDIO_TOP") != "" else 8):
		top.append("%s %.0f" % [key, audio.bank.job_msec[key]])
	print("bank cpu ms total: %.0f  slowest: %s" % [cpu, ", ".join(top)])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	if OS.get_environment("AUDIO_CLIPS") != "":
		for clip: AudioClip in audio.bank.clips.values():
			_write_clip(clip)


func _next() -> void:
	if index >= 0 and audio.timeline != null:
		_finish(SCENARIOS[index][0])
	index += 1
	while index < SCENARIOS.size() and only != "" and not String(SCENARIOS[index][0]).contains(only):
		index += 1
	if index >= SCENARIOS.size():
		audio.timeline = null
		fake.free()
		for line in summary:
			print(line)
		quit()
		return
	t = 0.0
	state = {}
	rows = []
	tunnel_ticks = []
	acoustics = TunnelAcoustics.for_track(track) if OS.get_environment("TUNNEL_OFF") != "1" else null
	var scripted: bool = SCENARIOS[index][2]
	car.tuning.abs_enabled = 1.0
	car.tuning.tc_enabled = 1.0
	car.track = track if SCENARIOS[index][0] == "10_track_lap" else null
	for w in car.wheels:
		w.surface = 1.0
		w.surface_kind = 0
	if car.track != null:
		car.reset_to(track.start_transform())
	else:
		car.reset_to(Transform3D(Basis(), Vector3(0, 0.7, 1900.0)))
	car.input_steer = 0.0
	car.input_throttle = 0.0
	car.input_brake = 0.0
	fake.free()
	fake = CarFeedback.new()
	audio.director = AudioDirector.new()
	audio.director.tuning = audio.tuning
	audio.director.engine = audio.engine
	audio.director.redline = car.tuning.redline_rpm
	audio.director.hood = float(OS.get_environment("AUDIO_VIEW") == "hood")
	audio.director.cabin = float(OS.get_environment("AUDIO_VIEW") == "cockpit")
	audio.director.bumper = float(OS.get_environment("AUDIO_VIEW") == "bumper")
	audio.feedback = fake if scripted else feedback
	audio.car = null if scripted else car
	audio.timeline = null
	settle = 150


func _speed(v: float, gear := 0) -> void:
	if gear == 0:
		gear = 1
		while gear < mini(6, car.tuning.gear_ratios.size()) and v / car.tuning.wheel_radius_rear * car.tuning.gear_ratios[gear - 1] * car.tuning.final_drive * 60.0 / TAU > 5800.0:
			gear += 1
	car.gear = gear
	car.linear_velocity = -car.global_transform.basis.z * v
	for w in car.wheels:
		w.spin = v / w.radius


func _hold(target: float) -> float:
	return clampf((target - car.speed) * 0.6, 0.0, 1.0)


func _once(key: String) -> bool:
	if state.has(key):
		return false
	state[key] = true
	return true


func _physics_process(delta: float) -> bool:
	if index >= SCENARIOS.size():
		return true
	if index < 0:
		_report_bank()
		_next()
		return false
	if settle > 0:
		settle -= 1
		if settle == 0:
			audio.timeline = AudioTimeline.new()
		return false
	t += delta
	var name: String = SCENARIOS[index][0]
	var steer := 0.0
	var throttle := 0.0
	var brake := 0.0
	var slip := car.body_slip
	match name:
		"01_accel_through_gears":
			throttle = 1.0 if t > 1.5 else 0.0
		"02_lift_overrun_reapply":
			if t > 0.5 and t < 7.5:
				throttle = 1.0
			elif t > 10.5 and t < 13.0:
				throttle = 1.0
			elif t > 13.0 and t < 14.0:
				throttle = 0.35
			elif t > 15.0:
				brake = 0.45
		"03_limiter_hold":
			_limiter_script(delta)
		"04_drift_power_oversteer":
			car.tuning.tc_enabled = 0.0
			if t > 0.5 and _once("go"):
				_speed(85.0 / 3.6, 2)
			if t > 0.5 and t < 1.5:
				throttle = _hold(85.0 / 3.6)
			elif t >= 1.5 and t < 10.0:
				var angle := absf(slip)
				steer = clampf(0.5 - 2.4 * angle, -0.7, 0.5)
				throttle = clampf(0.55 + (0.32 - angle) * 3.0, 0.1, 1.0)
				if t < 2.1:
					throttle = 1.0
			elif t < 12.0:
				throttle = 0.25
		"05_understeer_scrub":
			if t > 0.5 and _once("go"):
				_speed(115.0 / 3.6)
			if t > 0.5:
				throttle = _hold(115.0 / 3.6)
				if t < 7.5:
					steer = clampf((t - 1.5) / 2.5, 0.0, 1.0)
				else:
					steer = clampf(1.0 - (t - 7.5) / 0.8, 0.0, 1.0)
		"06_brake_abs_then_lockup":
			if t > 0.5 and _once("go"):
				_speed(190.0 / 3.6)
			if t > 0.5 and t < 1.5:
				throttle = _hold(190.0 / 3.6)
			elif t >= 1.5 and t < 8.0:
				brake = 1.0 if car.speed > 1.0 else 0.0
			elif t >= 8.0:
				car.tuning.abs_enabled = 0.0
				if _once("again"):
					car.reset_to(Transform3D(Basis(), Vector3(0, 0.7, 1500.0)))
					_speed(150.0 / 3.6)
				if t < 9.0:
					throttle = _hold(150.0 / 3.6)
				elif t < 14.5:
					brake = 1.0 if car.speed > 1.0 else 0.0
		"07_curb_grass_bump_landing":
			_surface_script(delta)
		"14_gravel_trap":
			_gravel_script(delta)
		"13_long_drift_30s":
			var f := fake
			var sliding := t > 2.0 and t < 32.0
			f.gear = 3
			f.limiter = false
			f.speed_kmh = 95.0 + 6.0 * sin(t * 0.7)
			f.speed_norm = f.speed_kmh / 250.0
			f.road_texture = f.speed_kmh / 3.6 / 60.0
			f.rpm = 5300.0 + 500.0 * sin(t * 1.3) + 200.0 * sin(t * 3.1)
			f.rpm_norm = f.rpm / car.tuning.redline_rpm
			f.throttle = 0.65 + 0.25 * sin(t * 1.3 + 0.5)
			f.engine_load = f.throttle * 0.9
			f.rear_slip = clampf(0.75 + 0.2 * sin(t * 2.1) + 0.1 * sin(t * 5.3), 0.0, 1.0) if sliding else 0.0
			f.front_slip = 0.12 if sliding else 0.0
			f.wheelspin = (0.2 + 0.1 * sin(t * 1.7)) if sliding else 0.0
		"12_idle_hold":
			var f := fake
			var idle := car.tuning.idle_rpm
			var red := car.tuning.redline_rpm
			f.gear = 1
			f.limiter = false
			f.speed_kmh = 0.0
			var blip := (t > 4.0 and t < 4.35) or (t > 6.0 and t < 6.25) or (t > 6.7 and t < 6.95) or (t > 8.0 and t < 8.8)
			f.throttle = (0.9 if t > 8.0 else 0.5) if blip else 0.0
			var target := (red * 0.82 if t > 8.0 else red * 0.4) if blip else idle
			f.rpm = move_toward(f.rpm, target, (9000.0 if blip else 3600.0) * delta) if t > 0.05 else idle
			f.engine_load = (0.8 if t > 8.0 else 0.5) if blip and f.rpm < target else (-0.13 * f.rpm / red if f.rpm > idle + 50.0 else 0.0)
			f.rpm_norm = f.rpm / red
		"11_engine_rpm_sweep":
			var f := fake
			f.gear = 3
			f.limiter = false
			var idle := car.tuning.idle_rpm
			var red := car.tuning.redline_rpm
			if t < 14.0:
				f.rpm = idle * pow(red / idle, clampf((t - 1.0) / 12.0, 0.0, 1.0))
				f.throttle = 1.0 if t > 1.0 else 0.0
				f.engine_load = (0.6 + 0.4 * sin(clampf(f.rpm / (red * 0.67), 0.0, 1.0) * PI * 0.5)) * f.throttle
			elif t < 26.0:
				f.rpm = red * pow(idle / red, clampf((t - 14.5) / 11.0, 0.0, 1.0))
				f.throttle = 0.0
				f.engine_load = -0.13 * f.rpm / red if f.rpm > idle + 50.0 else 0.0
			else:
				f.rpm = idle
				f.engine_load = 0.0
			f.rpm_norm = f.rpm / red
		"08_steady_cruise":
			var target := 60.0
			if t > 6.0:
				target = 120.0
			if t > 12.0:
				target = 200.0
			if _once("s%d" % int(target)):
				_speed(target / 3.6)
				if target > 100.0:
					car.gear = mini(4 if target < 150.0 else 6, car.tuning.gear_ratios.size())
			throttle = _hold(target / 3.6)
		"09_wheelspin_launch":
			car.tuning.tc_enabled = 0.0
			throttle = 1.0 if t > 1.0 and t < 6.0 else 0.0
		"10_track_lap":
			var pedals := _lap_driver()
			steer = pedals.x
			throttle = pedals.y
			brake = pedals.z
	car.input_steer = steer
	car.input_throttle = throttle
	car.input_brake = brake
	if acoustics != null and car.track != null:
		var here: int = state.get("hint", track.nearest(car.global_position, -1))
		var at := acoustics.locate(here, 0.0 if OS.get_environment("AUDIO_VIEW") == "cockpit" else -CHASE_BACK)
		tunnel_ticks.append([at[0], at[1], track.lateral_offset(car.global_position, here)])
	var f: CarFeedback = audio.feedback
	rows.append("%.4f,%.1f,%.1f,%d,%.3f,%.3f,%.1f,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.1f,%.3f,%.3f,%.3f,%.0f" % [t, f.rpm, audio.director.rpm, f.gear, f.engine_load, f.throttle, f.speed_kmh, int(f.limiter), f.front_slip, f.rear_slip, f.wheelspin, f.lock, f.curb, f.curb_hz, f.grass, audio.director.slide, rad_to_deg(slip), audio.engine.cylinders])
	if t >= SCENARIOS[index][1]:
		_next()
	return false


func _lap_driver() -> Vector3:
	var n := track.points.size()
	var here := track.nearest(car.global_position, state.get("hint", -1))
	state["hint"] = here
	var speed := maxf(car.speed, 1.0)
	var ahead := int(clampf(4.0 + speed * 0.28, 4.0, 22.0))
	var target := track.points[(here + ahead) % n]
	var local := car.global_transform.affine_inverse() * target
	var steer := clampf(atan2(local.x, -local.z) * 2.2, -1.0, 1.0)
	var limit := 80.0
	for k in range(0, 110):
		var c := absf(track.curvature[(here + k) % n])
		var corner := sqrt(8.8 / maxf(c, 0.0005))
		var distance := k * RaceTrack.SAMPLE_SPACING
		limit = minf(limit, sqrt(corner * corner + 2.0 * 6.5 * distance))
	var error := limit - speed
	var throttle := clampf(error * 0.5, 0.0, 1.0) * (1.0 - 0.6 * absf(steer)) * (1.0 if absf(car.body_slip) < 0.2 else 0.3)
	var brake := clampf(-error * 0.35, 0.0, 1.0)
	return Vector3(steer, throttle, brake)


func _limiter_script(delta: float) -> void:
	var f := fake
	var idle := car.tuning.idle_rpm
	var red := car.tuning.redline_rpm
	f.gear = 1
	f.speed_kmh = 0.0
	if t < 1.0:
		f.rpm = idle
		f.throttle = 0.0
		f.engine_load = 0.0
		f.limiter = false
	elif t < 5.5:
		f.throttle = 1.0
		f.rpm = minf(f.rpm + 9000.0 * delta, red + 30.0)
		var hit := f.rpm >= red
		if hit:
			state["flip"] = not state.get("flip", false)
			f.limiter = state["flip"]
			f.rpm = red + 30.0 if f.limiter else red - 10.0
		f.engine_load = 0.0 if f.limiter else 0.8
		f.wheelspin = 0.0
	else:
		f.limiter = false
		f.throttle = 0.0
		f.rpm = maxf(f.rpm - 2600.0 * delta, idle)
		f.engine_load = -0.13 * f.rpm / red if f.rpm > idle + 50.0 else 0.0
	f.rpm_norm = f.rpm / red


# Runs wide at 115 km/h into a gravel trap sliding, ploughs down to a crawl, then drives out
# through the gravel and rejoins.
func _gravel_script(delta: float) -> void:
	var f := fake
	var v := 115.0
	if t > 2.0:
		v = maxf(115.0 - (t - 2.0) * 21.0, 22.0)
	if t > 8.0:
		v = 22.0 + 6.0 * sin((t - 8.0) * 1.3)
	if t > 11.0:
		v = minf(22.0 + (t - 11.0) * 9.0, 60.0)
	f.speed_kmh = v
	f.speed_norm = v / 250.0
	f.road_texture = clampf(v / 3.6 / 60.0, 0.0, 1.0)
	f.gear = 1 if v < 40.0 else (2 if v < 75.0 else 3)
	f.rpm = clampf(1800.0 + v * 55.0, 900.0, 7000.0)
	f.rpm_norm = f.rpm / car.tuning.redline_rpm
	f.throttle = 0.0 if t < 8.0 else 0.6
	f.engine_load = -0.06 if t < 8.0 else 0.5
	f.curb = 0.0
	f.grass = 0.0
	f.airborne = false
	var on := t > 2.0 and t < 15.5
	f.gravel = clampf((t - 2.0) / 0.25, 0.0, 1.0) if on else 0.0
	f.rear_slip = clampf(0.9 - (t - 2.0) * 0.3, 0.0, 1.0) if on and t < 5.0 else 0.0
	f.front_slip = f.rear_slip * 0.5
	f.wheelspin = 0.25 if t > 11.0 and t < 13.0 else 0.0
	if t > 2.0 and _once("off"):
		f.offtrack_count += 1
	if t > 15.5 and _once("rejoin"):
		f.rejoin_count += 1


func _surface_script(delta: float) -> void:
	var f := fake
	var speed := 28.0
	if t > 4.0 and t < 7.5:
		speed = lerpf(14.0, 52.0, (t - 4.0) / 3.5)
	f.speed_kmh = speed * 3.6
	f.speed_norm = f.speed_kmh / 250.0
	f.road_texture = clampf(speed / 60.0, 0.0, 1.0)
	f.gear = 3
	f.rpm = 2200.0 + speed * 70.0
	f.rpm_norm = f.rpm / car.tuning.redline_rpm
	f.throttle = 0.3
	f.engine_load = 0.25
	f.curb_hz = speed / 0.5
	f.curb = 0.0
	f.grass = 0.0
	f.airborne = false
	if t > 1.5 and t < 3.0:
		if _once("hit1"):
			f.curb_hits += 1
		f.curb = 0.25
	if t > 4.0 and t < 7.5:
		if _once("hit2"):
			f.curb_hits += 1
		f.curb = 0.5
	if t > 8.5 and t < 11.0:
		if _once("off"):
			f.offtrack_count += 1
		f.grass = clampf((t - 8.5) / 0.3, 0.0, 1.0) * (0.5 if t < 9.2 else 1.0)
		f.throttle = 0.0
		f.engine_load = -0.06
	if t >= 11.0 and _once("rejoin"):
		f.rejoin_count += 1
	for hit in [[12.0, 0.2], [12.6, 0.55], [13.2, 1.0]]:
		if t >= hit[0] and _once("bump%.1f" % hit[0]):
			f.bump = hit[1]
			f.bump_count += 1
	if t > 14.2 and t < 14.9:
		f.airborne = true
		f.engine_load = 0.5
		f.rpm += 900.0
	if t >= 14.9 and _once("land"):
		f.landing = 0.85
		f.landing_count += 1


func _write_clip(clip: AudioClip) -> void:
	var path := ProjectSettings.globalize_path(OUT_DIR + "/clips")
	DirAccess.make_dir_recursive_absolute(path)
	_write_wav(path + "/" + clip.name + ".wav", clip.bytes, clip.rate, 2 if clip.stereo else 1)


func _write_wav(path: String, pcm: PackedByteArray, rate: int, channels: int) -> void:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = channels == 2
	wav.mix_rate = rate
	wav.data = pcm
	wav.save_to_wav(path)


func _pan_matrix(bus: String, pan: float) -> PackedFloat32Array:
	if bus == "TiresL":
		pan = -CarAudio.SIDE_PAN
	elif bus == "TiresR":
		pan = CarAudio.SIDE_PAN
	elif bus != "Surface":
		pan = 0.0
	var lvol := clampf(1.0 - pan, 0.0, 1.0)
	var rvol := clampf(1.0 + pan, 0.0, 1.0)
	return PackedFloat32Array([lvol, 1.0 - rvol, 1.0 - lvol, rvol])


func _group(bus: String) -> int:
	if bus == "Engine":
		return 0
	if bus == "Ambience":
		return 2
	if bus == "Impacts":
		return 3
	return 1


func _mix_voice(v: int, tl: AudioTimeline, total: int, left: PackedFloat32Array, right: PackedFloat32Array) -> void:
	var director := audio.director
	var clip: AudioClip = audio.bank.clips[director.clip_names[v]]
	var bus := director.bus_names[v]
	var data := clip.data
	var frames := clip.frames
	var stereo := clip.stereo
	var pos := director.offsets[v] * frames
	var base := float(clip.rate) / OUT_RATE
	var per_tick := OUT_RATE * TICK
	var count := AudioDirector.COUNT
	for k in tl.ticks - 1:
		var g0 := tl.gains[k * count + v]
		var g1 := tl.gains[(k + 1) * count + v]
		var p0 := tl.pitches[k * count + v] * base
		var p1 := tl.pitches[(k + 1) * count + v] * base
		var n0 := int(ceil(k * per_tick))
		var n1 := mini(int(ceil((k + 1) * per_tick)), total)
		if g0 < 0.0004 and g1 < 0.0004:
			pos = fposmod(pos + (p0 + p1) * 0.5 * (n1 - n0), float(frames))
			continue
		var m := _pan_matrix(bus, (tl.pans[k] + tl.pans[k + 1]) * 0.5)
		var ll := m[0]
		var rl := m[1]
		var lr := m[2]
		var rr := m[3]
		var span := float(n1 - n0)
		for n in range(n0, n1):
			var f := (n - n0) / span
			var g := g0 + (g1 - g0) * f
			var i0 := int(pos)
			var frac := pos - i0
			var i1 := i0 + 1
			if i1 >= frames:
				i1 -= frames
			var sl: float
			var sr: float
			if stereo:
				sl = data[i0 * 2] + (data[i1 * 2] - data[i0 * 2]) * frac
				sr = data[i0 * 2 + 1] + (data[i1 * 2 + 1] - data[i0 * 2 + 1]) * frac
			else:
				sl = data[i0] + (data[i1] - data[i0]) * frac
				sr = sl
			left[n] += g * (sl * ll + sr * rl)
			right[n] += g * (sr * rr + sl * lr)
			pos += p0 + (p1 - p0) * f
			if pos >= frames:
				pos -= frames


func _mix_event(e: Array, total: int, left: PackedFloat32Array, right: PackedFloat32Array) -> void:
	var clip: AudioClip = audio.bank.clips[e[1]]
	var data := clip.data
	var gain: float = e[2]
	var step: float = float(e[3]) * clip.rate / OUT_RATE
	var n := int(e[0] * OUT_RATE * TICK)
	var pos := 0.0
	while pos < clip.frames - 1 and n < total:
		var i0 := int(pos)
		var s := data[i0] + (data[i0 + 1] - data[i0]) * (pos - i0)
		left[n] += s * gain
		right[n] += s * gain
		pos += step
		n += 1


## Runs the compressed mix through the tunnel effect in place (it is on the Car bus between
## the compressor and the limiter in the game), as the chase camera hears it.
func _tunnel(tl: AudioTimeline, total: int, out_l: PackedFloat64Array, out_r: PackedFloat64Array) -> void:
	if acoustics == null or tunnel_ticks.is_empty():
		return
	var covered := false
	for row: Array in tunnel_ticks:
		covered = covered or row[0] >= 0
	if not covered:
		return
	var fx := NativeTunnelEffect.new()
	var cockpit := OS.get_environment("AUDIO_VIEW") == "cockpit"
	var wet := float(OS.get_environment("TUNNEL_WET")) if OS.get_environment("TUNNEL_WET") != "" else (CarAudio.COCKPIT_WET if cockpit else 1.0)
	var per_tick := OUT_RATE * TICK
	# The timeline starts after the settle ticks; tunnel rows are per physics tick of the run.
	var skip := tunnel_ticks.size() - tl.ticks
	var block_in := PackedVector2Array()
	var busy_until := -1
	for k in tl.ticks:
		var n0 := int(ceil(k * per_tick))
		var n1 := mini(int(ceil((k + 1) * per_tick)), total)
		if n1 <= n0:
			continue
		var row: Array = tunnel_ticks[clampi(k + skip, 0, tunnel_ticks.size() - 1)]
		if row[0] >= 0:
			if cockpit:
				fx.place(acoustics.fields[row[0]], row[1], row[2], COCKPIT_REACH, COCKPIT_HEIGHT, CarAudio.SOURCE_HEIGHT, 1.0, wet)
			else:
				fx.place(acoustics.fields[row[0]], row[1], row[2], CHASE_BACK, CHASE_HEIGHT, CarAudio.SOURCE_HEIGHT, 1.0, wet)
			busy_until = k + int(4.0 / TICK)
		elif k > busy_until:
			# Far from any structure and its tail gone: leave the mix untouched.
			continue
		else:
			fx.open_air()
		block_in.resize(n1 - n0)
		for i in n1 - n0:
			block_in[i] = Vector2(out_l[n0 + i], out_r[n0 + i])
		var block := fx.process(OUT_RATE, block_in)
		for i in block.size():
			out_l[n0 + i] = block[i].x
			out_r[n0 + i] = block[i].y


func _finish(name: String) -> void:
	var started := Time.get_ticks_msec()
	var tl := audio.timeline
	var total := int(tl.ticks * OUT_RATE * TICK)
	var lefts := []
	var rights := []
	for g in 4:
		var l := PackedFloat32Array()
		l.resize(total)
		var r := PackedFloat32Array()
		r.resize(total)
		lefts.append(l)
		rights.append(r)
	for v in AudioDirector.COUNT:
		var g := _group(audio.director.bus_names[v])
		_mix_voice(v, tl, total, lefts[g], rights[g])
	for e in tl.events:
		var g := _group(e[4])
		_mix_event(e, total, lefts[g], rights[g])
	var per_tick := OUT_RATE * TICK
	var synth := NativeEngineSynth.new()
	synth.set_rate(OUT_RATE)
	synth.configure(AudioBank.engine_params(audio.engine, car.tuning.idle_rpm, car.tuning.redline_rpm))
	var engine_l: PackedFloat32Array = lefts[0]
	var engine_r: PackedFloat32Array = rights[0]
	for k in tl.ticks:
		var n0 := int(ceil(k * per_tick))
		var n1 := mini(int(ceil((k + 1) * per_tick)), total)
		if n1 <= n0:
			continue
		var c := k * 7
		synth.set_control(tl.engine[c], tl.engine[c + 1], tl.engine[c + 2], tl.engine[c + 3], tl.engine[c + 4], tl.engine[c + 5], tl.engine[c + 6])
		var block := synth.render(n1 - n0)
		for i in block.size():
			engine_l[n0 + i] += block[i].x
			engine_r[n0 + i] += block[i].y
	for side in [lefts[1], rights[1]]:
		var buf: PackedFloat32Array = side
		var z1 := 0.0
		var z2 := 0.0
		for k in tl.ticks:
			var c := AudioDsp.lowpass(tl.cutoffs[k], 0.707, OUT_RATE)
			var b0 := c[0]
			var b1 := c[1]
			var b2 := c[2]
			var a1 := c[3]
			var a2 := c[4]
			for n in range(int(ceil(k * per_tick)), mini(int(ceil((k + 1) * per_tick)), total)):
				var x := buf[n]
				var y := b0 * x + z1
				z1 = b1 * x - a1 * y + z2
				z2 = b2 * x - a2 * y
				buf[n] = y
	var tuning := audio.tuning
	var volumes := [tuning.engine_volume, tuning.tire_volume, tuning.wind_road_volume, tuning.impact_volume]
	var pcm := PackedByteArray()
	pcm.resize(total * 4)
	var threshold := db_to_linear(-14.0)
	var makeup := db_to_linear(1.0)
	var ceiling := db_to_linear(-1.0)
	var attack := 1.0 - exp(-1.0 / (0.015 * OUT_RATE))
	var release := 1.0 - exp(-1.0 / (0.18 * OUT_RATE))
	var limit_release := 1.0 - exp(-1.0 / (0.1 * OUT_RATE))
	var env := 0.0
	var limit_gain := 1.0
	var window := OUT_RATE / 20
	var sums := [0.0, 0.0, 0.0, 0.0, 0.0]
	var peak := 0.0
	var pre_peak := 0.0
	var min_comp := 1.0
	var levels: PackedStringArray = ["t,engine_db,tires_db,ambience_db,impacts_db,out_db,out_peak_db,pre_master_peak_db,compressor_db"]
	var e_l: PackedFloat32Array = lefts[0]
	var e_r: PackedFloat32Array = rights[0]
	var t_l: PackedFloat32Array = lefts[1]
	var t_r: PackedFloat32Array = rights[1]
	var a_l: PackedFloat32Array = lefts[2]
	var a_r: PackedFloat32Array = rights[2]
	var i_l: PackedFloat32Array = lefts[3]
	var i_r: PackedFloat32Array = rights[3]
	var v0: float = volumes[0]
	var v1: float = volumes[1]
	var v2: float = volumes[2]
	var v3: float = volumes[3]
	var master := tuning.volume
	# Float64, so a track without tunnels renders exactly as it did before they existed.
	var out_l := PackedFloat64Array()
	out_l.resize(total)
	var out_r := PackedFloat64Array()
	out_r.resize(total)
	var gains := PackedFloat32Array()
	gains.resize(total)
	var inputs := PackedFloat32Array()
	inputs.resize(total)
	for n in total:
		var l := (e_l[n] * v0 + t_l[n] * v1 + a_l[n] * v2 + i_l[n] * v3) * master
		var r := (e_r[n] * v0 + t_r[n] * v1 + a_r[n] * v2 + i_r[n] * v3) * master
		var mag := maxf(absf(l), absf(r))
		inputs[n] = mag
		env += (mag - env) * (attack if mag > env else release)
		var comp := makeup
		if env > threshold:
			comp *= pow(env / threshold, 1.0 / 2.5 - 1.0)
		gains[n] = comp
		out_l[n] = l * comp
		out_r[n] = r * comp
	_tunnel(tl, total, out_l, out_r)
	for n in total:
		var el := e_l[n] * v0
		var er := e_r[n] * v0
		var tl_ := t_l[n] * v1
		var tr := t_r[n] * v1
		var al := a_l[n] * v2
		var ar := a_r[n] * v2
		var il := i_l[n] * v3
		var ir := i_r[n] * v3
		pre_peak = maxf(pre_peak, inputs[n])
		min_comp = minf(min_comp, gains[n])
		var l := out_l[n]
		var r := out_r[n]
		var mag := maxf(absf(l), absf(r))
		var wanted := minf(1.0, ceiling / maxf(mag, 1e-9))
		if wanted < limit_gain:
			limit_gain = wanted
		else:
			limit_gain += (wanted - limit_gain) * limit_release
		l *= limit_gain
		r *= limit_gain
		peak = maxf(peak, maxf(absf(l), absf(r)))
		pcm.encode_s16(n * 4, int(clampf(l, -1.0, 1.0) * 32767.0))
		pcm.encode_s16(n * 4 + 2, int(clampf(r, -1.0, 1.0) * 32767.0))
		sums[0] += el * el + er * er
		sums[1] += tl_ * tl_ + tr * tr
		sums[2] += al * al + ar * ar
		sums[3] += il * il + ir * ir
		sums[4] += l * l + r * r
		if (n + 1) % window == 0:
			var parts: PackedStringArray = ["%.2f" % (float(n + 1) / OUT_RATE)]
			for s in 5:
				parts.append("%.1f" % linear_to_db(maxf(sqrt(sums[s] / (2.0 * window)), 1e-6)))
				sums[s] = 0.0
			parts.append("%.1f" % linear_to_db(maxf(peak, 1e-6)))
			parts.append("%.1f" % linear_to_db(maxf(pre_peak, 1e-6)))
			parts.append("%.1f" % linear_to_db(min_comp))
			levels.append(",".join(parts))
			peak = 0.0
			pre_peak = 0.0
			min_comp = 1.0
	var prefix := OS.get_environment("AUDIO_PREFIX")
	var base := ProjectSettings.globalize_path(OUT_DIR) + "/" + prefix + name
	_write_wav(base + ".wav", pcm, OUT_RATE, 2)
	var cues := FileAccess.open(base + "_cues.csv", FileAccess.WRITE)
	cues.store_line("t,rpm,audio_rpm,gear,load,throttle,speed_kmh,limiter,front_slip,rear_slip,wheelspin,lock,curb,curb_hz,grass,slide,body_slip_deg,cylinders")
	for row in rows:
		cues.store_line(row)
	cues.close()
	var events := FileAccess.open(base + "_events.csv", FileAccess.WRITE)
	events.store_line("t,clip,gain,pitch,bus")
	for e in tl.events:
		events.store_line("%.3f,%s,%.3f,%.3f,%s" % [e[0] * TICK, e[1], e[2], e[3], e[4]])
	events.close()
	var level_file := FileAccess.open(base + "_levels.csv", FileAccess.WRITE)
	for line in levels:
		level_file.store_line(line)
	level_file.close()
	summary.append("%-28s %5.1fs  events=%d  render=%dms" % [name, float(total) / OUT_RATE, tl.events.size(), Time.get_ticks_msec() - started])
