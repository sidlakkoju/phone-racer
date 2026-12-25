extends Control
## Wall-clock render intervals, independent of simulation speed and generated frames.

class Samples:
	const WINDOW := 10_000_000
	const REFRESH := 500_000

	var fps := 0.0
	var average := 0.0
	var low := 0.0
	var output := 0.0
	var _last_presents := -1
	var _last_midpoints := 0
	var _output_start := 0
	var _last := -1
	var _refresh_start := 0
	var _frames := 0
	var _total := 0
	var _durations := PackedInt64Array()

	# Only read renderer counters at the interval boundaries. A cut or a
	# busy swapchain can leave a real frame without an interpolated partner.
	func record_output(now: int, presents: int, midpoints: int) -> void:
		output = 0.0
		if _last_presents >= 0 and midpoints > _last_midpoints and presents > _last_presents and now > _output_start:
			output = 1e6 * (presents - _last_presents) / (now - _output_start)
		_last_midpoints = midpoints
		_last_presents = presents
		_output_start = now

	# Returns true when the displayed values change. Keep individual intervals
	# so a long frame has its full weight even if it straddles a refresh.
	func record(now: int) -> bool:
		if _last < 0:
			_last = now
			_refresh_start = now
			return false
		if now <= _last:
			return false
		var elapsed := now - _last
		_last = now
		_durations.append(elapsed)
		_total += elapsed
		_frames += 1
		var period := now - _refresh_start
		if period < REFRESH:
			return false
		fps = 1e6 * _frames / period
		_refresh_start = now
		_frames = 0

		var drop := 0
		while _total > WINDOW and drop < _durations.size() - 1:
			_total -= _durations[drop]
			drop += 1
		if drop:
			_durations = _durations.slice(drop)
		average = 1e6 * _durations.size() / _total
		# Same reciprocal p99 frame time as race_fps.gd. A 1% tail needs
		# at least 100 frames to contain even one complete sample.
		low = 0.0
		if _durations.size() >= 100:
			var sorted := _durations.duplicate()
			sorted.sort()
			low = 1e6 / sorted[int(sorted.size() * 0.99)]
		return true


var drive: DriveScene
var presentation_status: Callable
var samples: Samples


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2(DriveHud.M, 6)
	get_window().size_changed.connect(_reset)
	_reset()


func _reset() -> void:
	samples = null
	hide()


func set_enabled(on: bool) -> void:
	set_process(on)
	_reset()


func _process(_delta: float) -> void:
	if drive.menu.active or drive.time.paused or drive.hud.showing_results() \
			or drive.settings_panel.visible or drive.tuning_panel.visible or drive.hud_layout.visible \
			or drive.roadster_console != null or not get_window().has_focus():
		if samples != null:
			_reset()
		return
	var now := Time.get_ticks_usec()
	var first := samples == null
	if first:
		samples = Samples.new()
		show()
	if samples.record(now) or first:
		var state: Dictionary = presentation_status.call()
		samples.record_output(now, state.get("presented_frames", 0), state.get("generated_frames", 0))
		queue_redraw()


func _metric(x: float, width: float, title: String, value: float, highlight := false) -> void:
	var ink := Graphite.BLACK if highlight else Graphite.CREAM
	Graphite.text(self, Vector2(x + 12, 19), title, Graphite.caps(), 13, ink if highlight else Graphite.SOFT)
	var digits := str(roundi(value)) if value > 0 else "–"
	Graphite.text_r(self, Vector2(x + width - 12, 21), digits, Graphite.mono(800), 19, ink)


func _draw() -> void:
	if samples == null:
		return
	Graphite.tape(self, Rect2(0, 0, 344, 28), Color(Graphite.BLACK, 0.88))
	Graphite.tape(self, Rect2(0, 0, 102, 28), Graphite.AMBER)
	_metric(0, 102, "FPS", samples.fps, true)
	_metric(102, 104, "AVG", samples.average)
	draw_line(Vector2(206, 6), Vector2(206, 22), Graphite.LEADER)
	_metric(206, 138, "1% LOW", samples.low)
	if samples.output > 0:
		Graphite.tape(self, Rect2(348, 0, 130, 28), Color(Graphite.BLACK, 0.88))
		Graphite.text(self, Vector2(360, 19), "FG OUT", Graphite.caps(), 13, Graphite.GREEN)
		Graphite.text_r(self, Vector2(466, 21), str(roundi(samples.output)), Graphite.mono(800), 19, Graphite.GREEN)
