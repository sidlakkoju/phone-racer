extends SceneTree

const SPEED := 40.0

var drive: DriveScene
var board: TimingBoard
var ticks := 0
var phase := "start"
var crossed := 0
var first_lap := 0.0
var failed := false


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	failed = failed or not ok


## Puts the car on the straight `before` metres from the line, already moving.
func _approach(before: float) -> void:
	var track := drive.track
	var n := track.points.size()
	var idx := n - int(before / track.length * n)
	var ahead := (track.points[(idx + 1) % n] - track.points[idx]).normalized()
	drive.car.reset_to(Transform3D(Basis.looking_at(ahead), track.points[idx] + Vector3.UP * 0.6))
	drive.car.linear_velocity = ahead * SPEED
	drive._track_index = idx


func _physics_process(_delta: float) -> bool:
	ticks += 1
	if ticks > 3000:
		_check(false, "timed out in phase %s" % phase)
		quit(1)
		return true
	var time := drive.time
	match phase:
		"start":
			if ticks == 5:
				_check(TimingBoard.lap_text(59.9996) == "1:00.000", "a lap just under a minute carries into the minutes")
				_check(TimingBoard.lap_text(59.96, 1) == "0:59.9", "the running clock does not round up")
				board = drive.track.furniture.get_node("TimingBoard")
				drive.start_mode("hotlap", "circuit")
				_approach(60.0)
				phase = "timing"
		"timing":
			if drive._lap_start >= 0.0:
				_approach(60.0)
				phase = "first lap"
		"first lap":
			if drive.laps.size() == 1:
				first_lap = drive.last_lap
				_approach(90.0)
				phase = "second lap"
		"second lap":
			if drive.laps.size() == 2:
				crossed = time.frame
				phase = "drive on"
			else:
				# Stand in for the samples of a whole lap.
				drive._trace.resize(drive.track.points.size())
				drive._trace.fill(1.0)
		"drive on":
			if time.frame > crossed + 30:
				time.hold_rewind = true
				phase = "rewind"
		"rewind":
			if time.playhead < crossed - 40:
				time.hold_rewind = false
				phase = "release"
		"release":
			_check(time.frozen, "stopped before the line")
			_check(drive.laps == PackedFloat32Array([first_lap]), "the rewind takes back the second lap")
			_check(board.compose()["lap"] == 2, "the board is back on lap 2")
			_check(drive._trace.count(-1.0) < drive.track.points.size() * 0.1, "the lap keeps its samples from before the rewind")
			time.resume()
			phase = "again"
		"again":
			if drive.laps.size() != 1:
				_check(drive.laps.size() == 2, "crossing again adds one lap")
				_check(board.compose()["lap"] == 3, "the board moves on to lap 3")
				quit(1 if failed else 0)
				return true
	return false
