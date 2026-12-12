extends "res://scripts/car/cockpit_display.gd"

# The upper half wraps the two instrument banks around the physical tach.
# The lower half fills the centre touchscreen, on the same mesh and draw.
const SIZE := Vector2i(1152, 640)
const WHITE := Color("f3f5fa")
const GREY := Color("abb4c2")
const RIM := Color("424955")
const RED := Color("ff3432")
const GREEN := Color("70efac")
const AMBER := Color("ffb326")
const MAP := Rect2(466, 410, 331, 169)


var _ticks := PackedVector2Array()
var _seconds := PackedVector2Array()


func _ready() -> void:
	super()
	# Batch the fixed tick marks and only recompute the moving hands and arcs.
	for i in 31:
		var v := Vector2.from_angle(lerpf(PI * 0.76, PI * 2.24, i / 30.0))
		_ticks.append(v * 90)
		_ticks.append(v * (80 if i % 5 == 0 else 85))
	for i in 60:
		var v := Vector2.UP.rotated(i * TAU / 60.0)
		_seconds.append(v * 114)
		_seconds.append(v * (93 if i % 5 == 0 else 106))


func attach(target: Car, screen: MeshInstance3D) -> SubViewport:
	var vp := _attach(target, screen, SIZE, MAP.get_center(), MAP.size)
	var surface := StandardMaterial3D.new()
	surface.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	surface.albedo_texture = vp.get_texture()
	surface.texture_repeat = false
	screen.set_surface_override_material(0, surface)
	return vp


func _label(x: float, y: float, text: String, size: int, ink := WHITE) -> void:
	Graphite.text_c(self, Vector2(x, y), text, Graphite.title(600), size, ink)


func _dial(x: float, reading: String, caption: String, level: float, ink: Color) -> void:
	var center := Vector2(x, 157)
	var start := PI * 0.76
	var end := PI * 2.24
	draw_circle(center, 102, Color("11151c"))
	draw_arc(center, 99, start, end, 64, RIM, 6, true)
	draw_arc(center, 99, start, lerpf(start, end, clampf(level, 0, 1)), 64, ink, 6, true)
	draw_set_transform(center)
	draw_multiline(_ticks, GREY, 2, true)
	draw_set_transform(Vector2.ZERO)
	_label(x, 182, reading, 79)
	_label(x, 234, caption, 29, ink)


func _cluster() -> void:
	var gear := "R" if car.gear < 0 else ("N" if car.gear == 0 else str(car.gear))
	var kph := absf(car.speed) * 3.6
	var rpm := car.engine_rpm / maxf(car.tuning.shift_up_rpm, 1.0)
	_dial(280, str(roundi(SpeedUnits.from_mps(absf(car.speed)))), SpeedUnits.label(), kph / 320.0, WHITE)
	var mode := car.model().actuators.mode
	var drs := mode == "low" and car.speed > CarActuators.DRS_SPEED
	var caption := "DRS" if drs else ("BRAKE" if mode == "brake" else "PDK")
	_dial(872, gear, caption, rpm, GREEN if drs else RED)
	# Progressive shift lights, both sides of the mechanical tachometer.
	for i in 6:
		var lit := rpm >= 0.78 + i * 0.04
		var color := GREEN if i < 2 else (AMBER if i < 4 else RED)
		for x in [388, 741]:
			draw_rect(Rect2(x, 222 - i * 31, 23, 21), color if lit else RIM)
	_label(110, 146, "ABS", 26, AMBER if car.abs_active else GREY)
	_label(110, 193, "TC", 26, AMBER if car.tc_active else GREY)
	_label(1042, 146, "TRACK", 24)
	_label(1042, 193, "AUTO" if car.model().actuators.get_control("aero") == "auto" else "MAN", 25, GREY)


# Sport Chrono sits between the banks in UV space, behind the physical tach.
func _stopwatch() -> void:
	var center := Vector2(576, 160)
	draw_set_transform(center)
	draw_multiline(_seconds, WHITE, 3, true)
	draw_set_transform(Vector2.ZERO)
	for i in range(0, 60, 10):
		var pos := center + Vector2.UP.rotated(i * TAU / 60.0) * 73
		_label(pos.x, pos.y + 9, str(60 if i == 0 else i), 26)
	var hand := Vector2.UP.rotated(maxf(lap, 0.0) * TAU / 60.0)
	draw_line(center - hand * 21, center + hand * 109, RED, 7, true)
	draw_circle(center, 9, WHITE)


func _circuit() -> void:
	if path.is_empty() or (drive != null and drive.in_playground()):
		_label(610, 505, "Proving ground", 37)
		return
	draw_polyline(path, RIM, 16.0, true)
	draw_polyline(path, WHITE, 6.0, true)
	draw_circle(path[0], 9, GREY)
	var here := _project(car.global_position).clamp(MAP.position, MAP.end)
	var forward := -car.global_basis.z
	var heading := Vector2(forward.x, forward.z).angle()
	draw_set_transform(here, heading)
	draw_colored_polygon(PackedVector2Array([Vector2(22, 0), Vector2(-14, 14), Vector2(-7, 0), Vector2(-14, -14)]), RED)
	draw_set_transform(Vector2.ZERO)


func _pedal(y: float, label: String, value: float, color: Color) -> void:
	Graphite.text(self, Vector2(841, y), label, Graphite.title(600), 27, WHITE)
	Graphite.text_r(self, Vector2(1082, y), "%d%%" % roundi(100 * value), Graphite.mono(600), 25, color)
	draw_rect(Rect2(841, y + 15, 241, 11), RIM)
	draw_rect(Rect2(841, y + 15, 241 * clampf(value, 0, 1), 11), color)


func _draw() -> void:
	_timing()
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color("07090c"))
	_cluster()
	_stopwatch()
	draw_rect(Rect2(122, 392, 848, 2), RIM)
	draw_rect(Rect2(122, 392, 270, 4), RED)
	Graphite.text(self, Vector2(122, 374), "Track Precision", Graphite.title(600), 33, WHITE)
	Graphite.text_r(self, Vector2(970, 374), "911 GT3 RS" if car.definition.show_branding else car.definition.plain_name, Graphite.title(800), 31, WHITE)
	Graphite.text(self, Vector2(122, 443), "Lap time", Graphite.title(600), 28, GREY)
	Graphite.text(self, Vector2(118, 509), _time(lap), Graphite.mono(600), 55, WHITE)
	Graphite.text(self, Vector2(122, 570), "Best", Graphite.title(600), 27, GREY)
	Graphite.text_r(self, Vector2(417, 570), _time(best), Graphite.mono(600), 34, WHITE)
	_circuit()
	_pedal(456, "Throttle", car.input_throttle, GREEN)
	_pedal(545, "Brake", car.input_brake, RED)
