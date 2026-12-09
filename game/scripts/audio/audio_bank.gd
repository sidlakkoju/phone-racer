class_name AudioBank
extends RefCounted

var clips := {}
var keep_float := false
var render_msec := 0.0
var job_msec := {}

var _jobs: Array = []
var _results: Array = []
var _threads: Array[Thread] = []
var _mutex := Mutex.new()
var _next := 0
var _done := 0
var _started := 0
var _inline := false

# Main-thread time spent rendering clips per poll() where there are no threads.
const INLINE_BUDGET_USEC := 6000


static func engine_params(sound: EngineSound, idle: float, redline: float) -> Dictionary:
	return {
		"idle": idle,
		"redline": redline,
		"cylinders": clampi(int(round(sound.cylinders)), 3, 12),
		"flat": sound.flat > 0.5,
		"burble": clampf(sound.engine_burble, 0.0, 1.0),
		"tone": clampf(sound.exhaust_tone, 0.5, 2.0),
		"rasp": clampf(sound.engine_rasp, 0.0, 1.0),
		"intake": maxf(sound.intake_roar, 0.0),
		"crackle": maxf(sound.overrun_crackle, 0.0),
		"scream": clampf(sound.scream, 0.0, 1.0),
		"electric": sound.electric > 0.5,
		"whine": clampf(sound.motor_whine, 0.0, 2.0),
		"rush": clampf(sound.gear_rush, 0.0, 2.0),
		"inverter": clampf(sound.inverter_sing, 0.0, 2.0),
		"fan": clampf(sound.fan_hum, 0.0, 2.0),
	}


func busy() -> bool:
	return _inline or not _threads.is_empty()


func start(params: Dictionary, include_sfx: bool) -> void:
	finish()
	_jobs = []
	for i in 6:
		_jobs.append({"name": "pop_%d" % i, "kind": "pop", "index": i, "tone": params["tone"]})
	if include_sfx:
		for n in ["wind_low", "wind_high", "road", "hiss", "grass", "gravel", "gravel_slow", "gravel_spray", "tire_scrub", "tire_squeal", "tire_skid", "tire_spin", "offtrack", "rejoin", "shift_up", "shift_down", "grip_tick"]:
			_jobs.append({"name": n, "kind": n})
		for i in 3:
			_jobs.append({"name": "curb_%d" % i, "kind": "curb", "index": i})
			_jobs.append({"name": "bump_%d" % i, "kind": "bump", "index": i})
			_jobs.append({"name": "curb_hit_%d" % i, "kind": "curb_hit", "index": i})
			_jobs.append({"name": "chirp_%d" % i, "kind": "chirp", "index": i})
		for i in 2:
			_jobs.append({"name": "land_%d" % i, "kind": "land", "index": i})
	_results = []
	_results.resize(_jobs.size())
	_started = Time.get_ticks_usec()
	_next = 0
	_done = 0
	# The single-threaded web build renders a few clips per poll() instead.
	if OS.has_feature("nothreads"):
		_inline = true
		return
	var workers := clampi(OS.get_processor_count() - 3, 2, 7)
	if OS.get_environment("AUDIO_THREADS") != "":
		workers = int(OS.get_environment("AUDIO_THREADS"))
	for i in workers:
		var thread := Thread.new()
		thread.start(AudioBank._worker.bind(self), Thread.PRIORITY_LOW)
		_threads.append(thread)


static func _worker(bank: AudioBank) -> void:
	bank._work()


func _work() -> void:
	while true:
		_mutex.lock()
		var i := _next
		_next += 1
		_mutex.unlock()
		if i >= _jobs.size():
			return
		_run(i)
		_mutex.lock()
		_done += 1
		_mutex.unlock()


func poll() -> bool:
	if _inline:
		var until := Time.get_ticks_usec() + INLINE_BUDGET_USEC
		while _next < _jobs.size() and Time.get_ticks_usec() < until:
			_next += 1
			_run(_next - 1)
			_done += 1
		if _next < _jobs.size():
			return false
		finish()
		return true
	if _threads.is_empty():
		return false
	_mutex.lock()
	var complete := _done >= _jobs.size()
	_mutex.unlock()
	if not complete:
		return false
	finish()
	return true


func finish() -> void:
	if _inline:
		while _next < _jobs.size():
			_next += 1
			_run(_next - 1)
		_inline = false
	elif _threads.is_empty():
		return
	for thread in _threads:
		thread.wait_to_finish()
	_threads.clear()
	render_msec = (Time.get_ticks_usec() - _started) / 1000.0
	job_msec = {}
	for i in _results.size():
		var clip: AudioClip = _results[i]
		clips[clip.name] = clip
		job_msec[clip.name] = _jobs[i]["usec"] / 1000.0
	_results = []
	_jobs = []


func _run(i: int) -> void:
	var job: Dictionary = _jobs[i]
	var started := Time.get_ticks_usec()
	var clip: AudioClip
	match job["kind"]:
		"pop":
			clip = EngineSynth.render_pop(job["index"], job["tone"])
		"wind_low":
			clip = SfxSynth.wind_low()
		"wind_high":
			clip = SfxSynth.wind_high()
		"road":
			clip = SfxSynth.road()
		"hiss":
			clip = SfxSynth.hiss()
		"grass":
			clip = SfxSynth.grass()
		"gravel":
			clip = SfxSynth.gravel()
		"gravel_slow":
			clip = SfxSynth.gravel_slow()
		"gravel_spray":
			clip = SfxSynth.gravel_spray()
		"tire_scrub":
			clip = SfxSynth.tire_scrub()
		"tire_squeal":
			clip = SfxSynth.tire_squeal()
		"tire_skid":
			clip = SfxSynth.tire_skid()
		"tire_spin":
			clip = SfxSynth.tire_spin()
		"offtrack":
			clip = SfxSynth.offtrack()
		"rejoin":
			clip = SfxSynth.rejoin()
		"shift_up":
			clip = SfxSynth.shift(true)
		"shift_down":
			clip = SfxSynth.shift(false)
		"grip_tick":
			clip = SfxSynth.grip_tick()
		"curb":
			clip = SfxSynth.curb(job["index"])
		"bump":
			clip = SfxSynth.bump(job["index"])
		"curb_hit":
			clip = SfxSynth.curb_hit(job["index"])
		"chirp":
			clip = SfxSynth.chirp(job["index"])
		"land":
			clip = SfxSynth.land(job["index"])
	clip.name = job["name"]
	if clip.bytes.is_empty():
		clip.encode()
	job["usec"] = Time.get_ticks_usec() - started
	if not keep_float:
		clip.data = PackedFloat32Array()
	_results[i] = clip
