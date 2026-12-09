class_name LapRecorder
extends Node

const OUT_DIR := "res://../logs/laps"

var car: Car
var line: RacingLine

var _idx := -1
var _prev_s := -1.0
var _rows := PackedStringArray()
var _clock := 0.0
var _lap_start := -1.0
var best := INF


func _ready() -> void:
	process_physics_priority = 30
	# A development aid: exported builds (the web and the iPhone) have nowhere to
	# keep the laps, so they skip the per-tick bookkeeping.
	if not SavePath.project_writable():
		set_physics_process(false)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))


func _physics_process(delta: float) -> void:
	if car == null or line == null:
		return
	_clock += delta
	var pos := car.global_position
	_idx = line.locate(pos, _idx)
	var s := line.s_of(pos, _idx)
	var d := line.d_of(pos, _idx)
	if _prev_s > line.length * 0.8 and s < line.length * 0.2:
		_finish_lap()
	elif _prev_s >= 0.0 and _prev_s < line.length * 0.2 and s > line.length * 0.8:
		_lap_start = -1.0
		_rows.clear()
	_prev_s = s
	var surface := 1.0
	for w in car.wheels:
		if w.grounded:
			surface = minf(surface, w.surface)
	if _lap_start >= 0.0:
		_rows.append("%.3f,%.2f,%.3f,%.2f,%.2f,%.3f,%.2f,%.2f,%.2f" % [_clock - _lap_start, s, d, car.speed * 3.6, surface, car.input_steer, car.input_throttle, car.input_brake, rad_to_deg(car.body_slip)])


func capture_state() -> Array:
	return [_idx, _prev_s, _rows.size(), _clock, _lap_start]


func restore_state(s: Array) -> void:
	_idx = s[0]
	_prev_s = s[1]
	_clock = s[3]
	_lap_start = s[4]
	if _rows.size() >= s[2]:
		_rows.resize(s[2])
	else:
		_rows.clear()
		_lap_start = -1.0


func _finish_lap() -> void:
	if _lap_start >= 0.0 and _rows.size() > 100:
		var lap := _clock - _lap_start
		var cut := 0
		for r in _rows:
			if float(r.split(",")[4]) < 0.8:
				cut += 1
		var name := "lap_%s_%.3f.csv" % [Time.get_datetime_string_from_system().replace(":", "-"), lap]
		var f := FileAccess.open(OUT_DIR + "/" + name, FileAccess.WRITE)
		if f != null:
			f.store_line("t,s,d,kmh,surface,steer,throttle,brake,slip")
			f.store_string("\n".join(_rows))
			f.close()
		print("LAP %.3f  off-surface samples %d  saved %s" % [lap, cut, name])
	_lap_start = _clock
	_rows.clear()
