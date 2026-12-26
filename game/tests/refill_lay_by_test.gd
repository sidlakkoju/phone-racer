extends SceneTree

## Drawn tracks without a pit lane get their refill pad on the verge: it must be clear of
## the road, the barriers and every other stretch of track.
##
##   PHONE_RACER_PORT=0 godot --headless --path game --script res://tests/refill_lay_by_test.gd

const SHAPES := [["circle", 900.0], ["star", 1600.0], ["waves", 2400.0], ["eight", 1600.0]]

var failed := false


func _initialize() -> void:
	_go()


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	failed = failed or not ok


static func stroke(shape: String) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 200:
		var t := TAU * i / 200
		var p := Vector2(cos(t), sin(t)) * 200.0
		match shape:
			"star": p *= 1.0 + 0.3 * sin(5 * t)
			"waves": p *= 1.0 + 0.125 * sin(9 * t)
			"eight": p = Vector2(sin(t) * 300.0, sin(t) * cos(t) * 270.0)
		out.append(Vector2(700, 450) + p)
	return out


func _go() -> void:
	await process_frame
	for shape: Array in SHAPES:
		RaceTrack.sketch_stroke = stroke(shape[0])
		RaceTrack.sketch_length = shape[1]
		var t := RaceTrack.new()
		root.add_child(t)
		var what := "%s, %d m" % [shape[0], roundi(t.length)]
		_check(t.surfaces.pad.is_empty() and t.lay_by.size() == 4, "%s: no pit lane, so a lay-by" % what)
		if t.lay_by.size() == 4:
			_spot(t, what)
		t.queue_free()
		await process_frame
	RaceTrack.sketch_stroke = PackedVector2Array()
	quit(1 if failed else 0)


func _spot(t: RaceTrack, what: String) -> void:
	var i: int = t.lay_by[0]
	var side: int = t.lay_by[1]
	var inner: float = t.lay_by[2]
	var outer: float = inner + t.lay_by[3]
	_check(inner >= RaceTrack.HALF_WIDTH, "%s: beside the road, not on it (%.1f to %.1f m, %d m after the line)" % [what, inner, outer, roundi(t.surfaces.s_at[i])])
	var barrier := INF
	var near := INF
	var steep := 0.0
	var across := t.tangents[i].cross(Vector3.UP).normalized() * side
	for k in range(-4, 5):
		var j := posmod(i + k, t.points.size())
		var d: float = t.furniture.line_d[side][j]
		if d >= 0.0:
			barrier = minf(barrier, d)
	var middle := t.points[i] + across * (inner + outer) * 0.5
	for j in t.points.size():
		var gap := absi(j - i)
		if mini(gap, t.points.size() - gap) > 40:
			near = minf(near, Vector2(middle.x - t.points[j].x, middle.z - t.points[j].z).length())
	for lat: float in [inner, outer]:
		var q := t.points[i] + across * lat
		steep = maxf(steep, absf(t.surface_height(q.x, q.z) - t.points[i].y))
	_check(barrier > outer + 0.3, "%s: the barrier is behind it (%.1f m)" % [what, barrier])
	_check(near > 15.0, "%s: no other road close by (%.0f m)" % [what, near])
	_check(steep < 1.0, "%s: level with the road (%.2f m)" % [what, steep])
