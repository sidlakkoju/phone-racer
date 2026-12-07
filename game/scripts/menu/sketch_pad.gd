class_name SketchPad
extends Control

## Draw a circuit with the mouse (or a finger on a touch screen), see the cleaned
## track straight away, then drive it.
##
## Prototype: `godot --path game res://scenes/sketch_pad.tscn`. Drag to draw one
## closed loop; the cleaned circuit appears over it with its crossings marked
## (blue = bridge, orange = tunnel; the final choice is made with the elevation when
## the track is built). Enter drives it, Backspace clears, 1/2/3 pick the length.

const LENGTHS := [1600.0, 2400.0, 3400.0]
const MIN_STEP := 4.0

var stroke := PackedVector2Array()
var cleaned := PackedVector2Array()
var crossing_marks: Array = []
var length_index := 1
var drawing := false
var info := ""
var _native: NativeTrack


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_native = NativeTrack.new()
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			stroke.clear()
			cleaned.clear()
			crossing_marks.clear()
			drawing = true
			stroke.append(event.position)
		else:
			drawing = false
			_clean()
		queue_redraw()
	elif event is InputEventMouseMotion and drawing:
		if stroke[stroke.size() - 1].distance_to(event.position) >= MIN_STEP:
			stroke.append(event.position)
			queue_redraw()
	elif event is InputEventScreenTouch:
		if event.pressed:
			stroke.clear()
			drawing = true
		else:
			drawing = false
			_clean()
		queue_redraw()
	elif event is InputEventScreenDrag and drawing:
		stroke.append(event.position)
		queue_redraw()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed:
		return
	match event.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			if cleaned.size() > 0:
				RaceTrack.sketch_stroke = stroke
				RaceTrack.sketch_length = LENGTHS[length_index]
				get_tree().change_scene_to_file("res://scenes/drive.tscn")
		KEY_BACKSPACE:
			stroke.clear()
			cleaned.clear()
			crossing_marks.clear()
			info = ""
		KEY_1, KEY_2, KEY_3:
			length_index = event.keycode - KEY_1
			_clean()
	queue_redraw()


func _clean() -> void:
	if stroke.size() < 8:
		return
	var t0 := Time.get_ticks_usec()
	var cps: PackedVector2Array = _native.clean_sketch(stroke, LENGTHS[length_index])
	if cps.size() < 8:
		info = "Couldn't make a circuit from that. Draw one closed loop."
		cleaned.clear()
		return
	# A flat build is enough to find the crossings and sample the outline.
	var count: int = _native.build(cps, Vector3.ZERO)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	var probe := RaceTrack.new()
	probe.control_points = cps
	probe.origin_offset = Vector3.ZERO
	probe._sample()
	var world := PackedVector2Array()
	for p in probe.points:
		world.append(Vector2(p.x, p.z))
	probe.free()
	# Fit the cleaned track over the drawing's bounding box so the two can be compared.
	var src := _bounds(stroke)
	var dst := _bounds(world)
	var k := minf(src.size.x / maxf(dst.size.x, 1.0), src.size.y / maxf(dst.size.y, 1.0))
	var off := src.get_center() - dst.get_center() * k
	cleaned.clear()
	for p in world:
		cleaned.append(p * k + off)
	crossing_marks.clear()
	var c: PackedFloat64Array = _native.crossings()
	for i in range(0, c.size(), 5):
		crossing_marks.append([cleaned[int(c[i])], int(c[i + 2])])
	info = "%.1f km · %d crossing%s · cleaned in %.0f ms · %d points" % [
		LENGTHS[length_index] / 1000.0, crossing_marks.size(), "" if crossing_marks.size() == 1 else "s", ms, count]


static func _bounds(p: PackedVector2Array) -> Rect2:
	var r := Rect2(p[0], Vector2.ZERO)
	for q in p:
		r = r.expand(q)
	return r


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.11, 0.16, 0.1))
	if cleaned.size() > 1:
		var loop := cleaned.duplicate()
		loop.append(cleaned[0])
		draw_polyline(loop, Color(0.2, 0.2, 0.2), 14.0, true)
		draw_polyline(loop, Color(0.55, 0.55, 0.55), 10.0, true)
		draw_circle(cleaned[0], 6.0, Color.WHITE)
		for m: Array in crossing_marks:
			draw_circle(m[0], 9.0, Color(0.29, 0.64, 1.0) if m[1] == 0 else Color(1.0, 0.48, 0.27))
	if stroke.size() > 1:
		draw_polyline(stroke, Color(0.96, 0.77, 0.26, 0.85), 2.0, true)
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(20, 34), "Draw a circuit. Enter: drive  ·  Backspace: clear  ·  1/2/3: short/medium/long", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1, 0.85))
	if info != "":
		draw_string(font, Vector2(20, size.y - 24), info, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1, 1, 1, 0.75))
