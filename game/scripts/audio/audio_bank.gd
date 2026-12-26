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
# Web: the baked clips come in a later pack (WebContent), so this waits for it instead
# of rendering them.
var _waiting := false

# Main-thread time spent rendering clips per poll() where there are no threads.
const INLINE_BUDGET_USEC := 6000
## The web build's clips, baked at export (see BakedSfx). Not in git: tools/build_web.sh
## bakes it before exporting and removes it after.
const BAKED := "res://audio/baked/sfx_bank.res"

## Every track rebuild makes a new CarAudio, and rendering its clips takes seconds of
## CPU time. So each clip is kept for the rest of the session and later banks share it:
## names other than the pops here, and the pops by exhaust tone. Nothing may change a
## clip once it is here. On the single-threaded web build even the first render would
## freeze the page, so it starts from the baked clips.
static var _shared := {}
static var _pops := {}
static var _baked_loaded := false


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


func start(params: Dictionary, include_sfx: bool) -> void:
	finish()
	_jobs = []
	for i in 6:
		_jobs.append({"name": "pop_%d" % i, "kind": "pop", "index": i, "tone": params["tone"]})
	if include_sfx:
		for n in ["wind_low", "wind_high", "road", "hiss", "grass", "gravel", "gravel_slow", "gravel_spray", "sand", "water", "tire_scrub", "tire_squeal", "tire_skid", "tire_spin", "offtrack", "rejoin", "shift_up", "shift_down", "grip_tick"]:
			_jobs.append({"name": n, "kind": n})
		for i in 3:
			_jobs.append({"name": "curb_%d" % i, "kind": "curb", "index": i})
			_jobs.append({"name": "bump_%d" % i, "kind": "bump", "index": i})
			_jobs.append({"name": "curb_hit_%d" % i, "kind": "curb_hit", "index": i})
			_jobs.append({"name": "chirp_%d" % i, "kind": "chirp", "index": i})
		for i in 2:
			_jobs.append({"name": "land_%d" % i, "kind": "land", "index": i})
			_jobs.append({"name": "splash_%d" % i, "kind": "splash", "index": i})
	_results = []
	_results.resize(_jobs.size())
	_started = Time.get_ticks_usec()
	_next = 0
	_done = 0
	# The single-threaded web build renders a few clips per poll() instead, after taking
	# the ones it already has.
	if OS.has_feature("nothreads"):
		_inline = true
		if not keep_float:
			_waiting = not WebContent.has(BAKED)
			if not _waiting:
				_reuse()
		return
	if not keep_float:
		_reuse()
	var workers := clampi(OS.get_processor_count() - 3, 2, 7)
	for i in workers:
		var thread := Thread.new()
		thread.start(AudioBank._worker.bind(self), Thread.PRIORITY_LOW)
		_threads.append(thread)


## Takes the clips this session already has (baked or rendered by an earlier bank), so
## only the rest are rendered.
func _reuse() -> void:
	_load_baked()
	for job: Dictionary in _jobs:
		var have: Variant = (_pops.get(job["tone"], {}) as Dictionary).get(job["name"]) if job["kind"] == "pop" else _shared.get(job["name"])
		if have != null:
			job["was"] = job["kind"]
			job["kind"] = "reuse"
			job["clip"] = have


## Remembers the clips this bank rendered for later banks (see _shared).
func _keep(clip: AudioClip, job: Dictionary) -> void:
	if job["kind"] == "reuse":
		return
	if job["kind"] == "pop":
		if not _pops.has(job["tone"]):
			_pops[job["tone"]] = {}
		_pops[job["tone"]][clip.name] = clip
	else:
		_shared[clip.name] = clip


## Web only. A native build renders, so that a bake (BakedSfx.bake) never copies an old one.
static func _load_baked() -> void:
	if _baked_loaded or not OS.has_feature("nothreads") or not WebContent.has(BAKED):
		return
	_baked_loaded = true
	if not ResourceLoader.exists(BAKED):
		return
	var baked := load(BAKED) as BakedSfx
	if baked == null:
		return
	for e: Dictionary in baked.clips:
		var clip := BakedSfx.clip(e)
		if e["tone"] == null:
			_shared[clip.name] = clip
		else:
			if not _pops.has(e["tone"]):
				_pops[e["tone"]] = {}
			_pops[e["tone"]][clip.name] = clip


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
	if _waiting:
		if not WebContent.has(BAKED):
			return false
		_waiting = false
		_reuse()
	if _inline:
		# At least one clip per poll, then more while the last one's time still fits.
		var until := Time.get_ticks_usec() + INLINE_BUDGET_USEC
		var last := 0
		while _next < _jobs.size() and Time.get_ticks_usec() + last < until:
			_next += 1
			_run(_next - 1)
			_done += 1
			last = _jobs[_next - 1]["usec"]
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
	if _waiting:
		_waiting = false
		_reuse()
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
		if not keep_float:
			_keep(clip, _jobs[i])
	_results = []
	_jobs = []


## Like finish(), but the single-threaded web build drops the clips it hasn't rendered
## yet instead of rendering them all now: a scene being freed doesn't need them.
func cancel() -> void:
	if _inline:
		_jobs.resize(_next)
		_results.resize(_next)
	finish()


func _run(i: int) -> void:
	var job: Dictionary = _jobs[i]
	var started := Time.get_ticks_usec()
	var clip: AudioClip
	match job["kind"]:
		"reuse":
			# Baked clips decode here, the first time a bank takes them, so poll()
			# spreads the decoding over frames like the rendering it replaces.
			clip = job["clip"]
			if not clip.unpack():
				# Render a clip that won't decode rather than play it silent; _keep
				# then replaces the broken one for later banks.
				job["kind"] = job["was"]
				_run(i)
				return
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
		"sand":
			clip = SfxSynth.sand()
		"water":
			clip = SfxSynth.water()
		"splash":
			clip = SfxSynth.splash(job["index"])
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
