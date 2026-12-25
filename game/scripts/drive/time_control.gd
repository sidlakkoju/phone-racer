class_name TimeControl
extends Node

const STRIDE := 4
const HISTORY_SECONDS := 30.0
const TICKS := 120
const CAPACITY := int(HISTORY_SECONDS * TICKS / STRIDE)
const BUTTON_PAUSE := 2
const BUTTON_REWIND := 4
const TYPE_STATE := 6
const STATE_INTERVAL := 0.2
const FAST_AFTER := 2.0
const RESUME_THROTTLE := 0.3
const ARM_THROTTLE := 0.1

var drive: DriveScene
var paused := false
var rewinding := false
var frozen := false
var frame := 0
var playhead := 0.0
var hold_rewind := false

var _history: Array[Dictionary] = []
var _last_buttons := 0
var _held_for := 0.0
var _throttle_armed := false
var _state_timer := 0.0
var _sent := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -30


func history_seconds() -> float:
	if _history.is_empty():
		return 0.0
	var oldest: int = _history[0]["frame"]
	var head := playhead if rewinding or frozen else float(frame)
	return maxf(head - oldest, 0.0) / TICKS


# Match the non-interpolated sample used for the wheels and jet plumes.
func displayed_frame() -> int:
	return _snapshot_at(playhead).get("frame", -1) if rewinding else -1


func history_start_frame() -> int:
	return frame if _history.is_empty() else _history.front()["frame"]


func rewind_offset() -> float:
	if not (rewinding or frozen) or _history.is_empty():
		return 0.0
	return maxf(float(frame) - playhead, 0.0) / TICKS


func toggle_pause() -> void:
	if rewinding:
		return
	if paused:
		resume()
	else:
		pause()


func pause() -> void:
	paused = true
	_set_tree_paused(true)


func resume() -> void:
	if rewinding:
		return
	paused = false
	frozen = false
	_set_tree_paused(false)


func clear() -> void:
	_history.clear()
	rewinding = false
	frozen = false
	paused = false
	_set_tree_paused(false)
	if drive != null and drive.race != null:
		drive.race.clear_states()


func _set_tree_paused(on: bool) -> void:
	if get_tree().paused != on:
		get_tree().paused = on


func _physics_process(delta: float) -> void:
	var receiver := drive.receiver
	var buttons := receiver.buttons if receiver.connected else 0
	var pressed := buttons & ~_last_buttons
	_last_buttons = buttons
	if drive.menu != null and (drive.menu.active or drive.tuning_panel.visible):
		_send_state(delta)
		return
	if pressed & BUTTON_PAUSE:
		toggle_pause()
	var key_rewind := Input.is_physical_key_pressed(KEY_BACKSPACE) and not drive.tuning_panel.visible
	var want_rewind := (buttons & BUTTON_REWIND) != 0 or key_rewind or hold_rewind
	if want_rewind and not _history.is_empty():
		_rewind_step(delta)
	elif rewinding:
		_finish_rewind()
	elif frozen:
		_watch_throttle()
	if not get_tree().paused:
		frame += 1
		if frame % STRIDE == 0:
			_capture()
	_send_state(delta)


func _watch_throttle() -> void:
	var throttle := drive.receiver.throttle if drive.receiver.connected else 0.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		throttle = 1.0
	if throttle < ARM_THROTTLE:
		_throttle_armed = true
	elif _throttle_armed and throttle > RESUME_THROTTLE:
		resume()


func _rewind_step(delta: float) -> void:
	if not rewinding:
		rewinding = true
		frozen = false
		_held_for = 0.0
		playhead = float(frame)
		paused = true
		_set_tree_paused(true)
	_held_for += delta
	var rate := 1.0 if _held_for < FAST_AFTER else 2.0
	var oldest := float(_history[0]["frame"])
	playhead = maxf(playhead - rate * delta * TICKS, oldest)
	_show(playhead)


func _finish_rewind() -> void:
	rewinding = false
	var snap := _snapshot_at(playhead)
	if snap.is_empty():
		return
	_restore(snap)
	frozen = true
	paused = true
	_throttle_armed = false
	_set_tree_paused(true)


func _snapshot_at(head: float) -> Dictionary:
	var best: Dictionary = {}
	for s in _history:
		if float(s["frame"]) <= head + 0.5:
			best = s
		else:
			break
	if best.is_empty() and not _history.is_empty():
		best = _history[0]
	return best


func _cars() -> Array[Car]:
	var cars: Array[Car] = [drive.car]
	if drive.race != null and drive.race.in_race():
		for c in drive.race.ai_cars():
			if is_instance_valid(c):
				cars.append(c)
	return cars


func _capture() -> void:
	var cars := {}
	for car in _cars():
		car.save_state(frame, CAPACITY)
		cars[car] = car.capture_state()
	drive.race.save_state(frame)
	_history.append({
		"frame": frame,
		"cars": cars,
		"race": drive.race.capture_state(),
		"drive": drive.capture_state(),
		"recorder": drive.recorder.capture_state(),
	})
	while _history.size() > CAPACITY:
		_history.pop_front()


func _show(head: float) -> void:
	var a := _snapshot_at(head)
	if a.is_empty():
		return
	var i := _history.find(a)
	var b: Dictionary = _history[i + 1] if i + 1 < _history.size() else a
	var span := float(b["frame"]) - float(a["frame"])
	var t := clampf((head - float(a["frame"])) / span, 0.0, 1.0) if span > 0.0 else 0.0
	var ca: Dictionary = a["cars"]
	var cb: Dictionary = b["cars"]
	for car in ca:
		if not is_instance_valid(car):
			continue
		var sa: Array = ca[car]
		var xa: Transform3D = sa[0]
		var xf := xa
		if cb.has(car):
			var xb: Transform3D = cb[car][0]
			xf = xa.interpolate_with(xb, t)
		car.show_state(xf, sa)


func _restore(snap: Dictionary) -> void:
	var f: int = snap["frame"]
	while not _history.is_empty() and int(_history.back()["frame"]) > f:
		_history.pop_back()
	var cars: Dictionary = snap["cars"]
	for car in cars:
		if is_instance_valid(car):
			car.restore_state(f, cars[car])
	drive.race.restore_state(f, snap["race"])
	drive.restore_state(snap["drive"])
	drive.recorder.restore_state(snap["recorder"])
	frame = f - 1
	playhead = float(frame)
	drive.camera.snap()


func _send_state(delta: float) -> void:
	var receiver := drive.receiver
	if not receiver.connected or receiver.peer_ip == "":
		return
	var body := JSON.stringify({
		"rocket": drive.car.fuel_percent() if drive.rocket_available() else -1,
		"pilot": drive.car.pilot_mode(),
		"flight_stick": true,
		"absolute_roll": true,
		"paused": paused,
		"nav": drive.menu.phone_screen() if drive.menu != null else "",
		"rewinding": rewinding,
		"history": snappedf(history_seconds(), 0.1),
		"race": drive.race.in_race(),
		"frozen_after_rewind": frozen,
		"line": drive.line_view != null and drive.line_view.visible,
		"ai_text": drive.ai_tuner.status_text() if drive.ai_tuner != null else "",
		"watching": drive.watched.name if drive.watched != null else "",
		"overlay": drive.planner_view != null and drive.planner_view.visible,
		"hot_lap": drive.race.hot_lap,
		"menu": drive.menu.screen if drive.menu != null else "",
		"garage": drive.in_garage_panel(),
		"camera": drive.camera.mode_name() if drive.camera != null else "",
	})
	_state_timer -= delta
	if body == _sent and _state_timer > 0.0:
		return
	_sent = body
	_state_timer = STATE_INTERVAL
	receiver.send_message(receiver.peer_ip, receiver.peer_port, TYPE_STATE, body.to_utf8_buffer())
