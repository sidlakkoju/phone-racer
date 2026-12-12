extends "res://scripts/car/cockpit_display.gd"

# The upper row of screen_gt3rs holds the two flanking displays, the face under
# the mechanical needle and the Sport Chrono clock. The lower row is the PCM.
const SIZE := Vector2i(1280, 640)
const TACH := Vector2(504, 148)
const CHRONO := Vector2(1144, 148)
const MAP := Rect2(734, 390, 350, 180)
const WHITE := Color("f5f6fa")
const GREY := Color("a1abb5")
const RULE := Color("414956")
const RED := Color("ff433d")
const GREEN := Color("62ebac")
const AMBER := Color("ffbb42")
const BLUE := Color("5cbfff")
const CAR_OUTLINE := [
	Vector2(-16, -51), Vector2(16, -51), Vector2(24, -44), Vector2(25, -25),
	Vector2(22, -18), Vector2(22, 13), Vector2(27, 24), Vector2(27, 43),
	Vector2(20, 51), Vector2(-20, 51), Vector2(-27, 43), Vector2(-27, 24),
	Vector2(-22, 13), Vector2(-22, -18), Vector2(-25, -25), Vector2(-24, -44),
	Vector2(-16, -51),
]

var _ticks := PackedVector2Array()
var _redline := PackedVector2Array()
var _seconds := PackedVector2Array()
var _numbers := PackedVector2Array()
var _outline := PackedVector2Array(CAR_OUTLINE)


func _ready() -> void:
	super()
	# The needle mesh points up at its authored rest RPM.
	for i in 51:
		var angle := deg_to_rad((200 * i - CarModel.TACH_MODEL_RPM) * CarModel.TACH_DEG_PER_RPM)
		var v := Vector2.UP.rotated(angle)
		var ticks := _redline if i >= 45 else _ticks
		ticks.append(TACH + v * 124)
		ticks.append(TACH + v * (108 if i % 5 == 0 else 117))
		if i % 5 == 0:
			_numbers.append(TACH + v * 92)
	for i in 60:
		var v := Vector2.UP.rotated(i * TAU / 60.0)
		_seconds.append(CHRONO + v * 118)
		_seconds.append(CHRONO + v * (97 if i % 5 == 0 else 111))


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


func _tachometer() -> void:
	draw_circle(TACH, 135, Color("141519"))
	draw_arc(TACH, 128, 0, TAU, 96, RULE, 3, true)
	draw_arc(TACH, 122, 0.035, 0.46, 16, Color("a71922"), 12, true)
	draw_multiline(_ticks, GREY, 3, true)
	draw_multiline(_redline, RED, 4, true)
	for i in _numbers.size():
		var p := _numbers[i]
		_label(p.x, p.y + 10, str(i), 27, WHITE if i < 9 else RED)
	var speed := roundi(SpeedUnits.from_mps(absf(car.speed)))
	_label(504, 167, str(speed), 56 if speed >= 100 else 65)
	_label(504, 197, SpeedUnits.label(), 23, GREY)
	_label(504, 106, "GT3 RS" if car.definition.show_branding else "RS", 18, GREY)
	_label(504, 238, "× 1000", 19, GREY)
	# Shift lights follow the bezel, clear of the tire and gear displays.
	var rpm := car.engine_rpm / maxf(car.tuning.shift_up_rpm, 1.0)
	for i in 6:
		if rpm >= 0.78 + i * 0.04:
			var color := GREEN if i < 2 else (AMBER if i < 4 else RED)
			var angle := 0.22 - i * 0.155
			draw_arc(TACH, 128, angle - 0.12, angle, 6, color, 6, true)
			draw_arc(TACH, 128, PI - angle, PI - angle + 0.12, 6, color, 6, true)


func _tires() -> void:
	# Four contact patches, ordered FL, FR, RL, RR as in Car.wheels.
	var centre := Vector2(231, 142)
	draw_set_transform(centre, 0, Vector2(0.76, 0.86))
	draw_colored_polygon(_outline, Color("414751"))
	draw_polyline(_outline, GREY, 2.0, true)
	draw_rect(Rect2(-17, -25, 34, 54), Color("101216"))
	draw_rect(Rect2(-13, -10, 26, 28), GREY)
	draw_rect(Rect2(-23, 36, 46, 4), RED if car.input_brake > 0.15 else RULE)
	draw_rect(Rect2(-32, 45, 64, 4), GREY)
	draw_set_transform(Vector2.ZERO)
	for i in 4:
		var usage := car.wheels[i].grip_usage
		var color := RED if usage > 1.0 else (AMBER if usage > 0.86 else WHITE)
		var offset := Vector2(-31 if i % 2 == 0 else 31, -30 if i < 2 else 30)
		draw_rect(Rect2(centre + offset - Vector2(5, 12), Vector2(10, 24)), color)
		var reading := str(mini(999, roundi(usage * 100))) if car.wheels[i].grounded else "–"
		_label(centre.x + offset.x * 1.84, centre.y + offset.y + 9, reading, 19, color)
	_label(231, 86, "Grip %", 20, GREY)
	if car.abs_active:
		_label(212, 207, "ABS", 21, AMBER)
	if car.tc_active:
		_label(266, 207, "TC", 21, AMBER)


func _gear_and_aero() -> void:
	var act := car.model().actuators
	var drs := act.mode == "low" and car.speed > CarActuators.DRS_SPEED
	var brake := act.mode == "brake"
	var status := act.mode.to_upper()
	if drs:
		status = "DRS"
	elif brake:
		status = "AIR BRAKE"
	var gear := "R" if car.gear < 0 else ("N" if car.gear == 0 else str(car.gear))
	_label(755, 112, gear, 49)
	_label(817, 109, "PDK", 23, GREY)
	draw_line(Vector2(733, 122), Vector2(854, 122), RULE, 2)
	var manual := act.get_control("aero") != "auto"
	_label(793, 154, status, 24 if brake else 30, GREEN if drs else (RED if brake else WHITE))
	if manual:
		_label(746, 212, "MAN", 17, AMBER)
	var load := car.downforce_kg()
	_label(793, 187, "%d kgf" % roundi(load.x + load.y), 25, GREY)


func _stopwatch() -> void:
	draw_multiline(_seconds, WHITE, 3, true)
	for i in range(0, 60, 10):
		var pos := CHRONO + Vector2.UP.rotated(i * TAU / 60.0) * 76
		_label(pos.x, pos.y + 9, str(60 if i == 0 else i), 26)
	var hand := Vector2.UP.rotated(maxf(lap, 0.0) * TAU / 60.0)
	draw_line(CHRONO - hand * 21, CHRONO + hand * 109, RED, 6, true)
	draw_circle(CHRONO, 8, WHITE)


func _circuit() -> void:
	if path.is_empty() or (drive != null and drive.in_playground()):
		_label(909, 485, "Proving ground", 37)
		return
	draw_polyline(path, Color("263b4c"), 19.0, true)
	draw_polyline(path, Color("99d4ff"), 6.0, true)
	draw_circle(path[0], 7, WHITE)
	var here := _project(car.global_position).clamp(MAP.position, MAP.end)
	var forward := -car.global_basis.z
	draw_set_transform(here, Vector2(forward.x, forward.z).angle())
	draw_colored_polygon(PackedVector2Array([Vector2(23, 0), Vector2(-14, 14), Vector2(-7, 0), Vector2(-14, -14)]), RED)
	draw_set_transform(Vector2.ZERO)


func _pedal(y: float, label: String, value: float, color: Color) -> void:
	Graphite.text(self, Vector2(198, y), label, Graphite.title(600), 25, GREY)
	Graphite.text_r(self, Vector2(605, y), "%d%%" % roundi(100 * value), Graphite.mono(600), 25, WHITE)
	draw_rect(Rect2(343, y - 13, 178, 8), RULE)
	draw_rect(Rect2(343, y - 13, 178 * clampf(value, 0, 1), 8), color)


func _pcm() -> void:
	draw_rect(Rect2(67, 316, 1130, 300), Color("0c1118"))
	draw_rect(Rect2(649, 376, 514, 218), Color("111d29"))
	draw_line(Vector2(160, 370), Vector2(1142, 370), RULE, 2)
	draw_line(Vector2(198, 369), Vector2(388, 369), BLUE, 4)
	Graphite.text(self, Vector2(198, 353), "Track Precision", Graphite.title(600), 27, WHITE)
	Graphite.text_r(self, Vector2(1100, 353), "911 GT3 RS" if car.definition.show_branding else car.definition.plain_name, Graphite.title(600), 25, WHITE)
	# Time, pedal and route icons align with their respective sections.
	draw_arc(Vector2(118, 412), 14, 0, TAU, 20, BLUE, 4, true)
	draw_line(Vector2(118, 413), Vector2(118, 402), BLUE, 3)
	draw_line(Vector2(118, 413), Vector2(126, 418), BLUE, 3)
	for i in 3:
		draw_rect(Rect2(106 + 10 * i, 507 - 8 * i, 6, 9 + 8 * i), GREEN)
	draw_colored_polygon(PackedVector2Array([Vector2(119, 552), Vector2(104, 583), Vector2(119, 576), Vector2(134, 583)]), RED)
	Graphite.text(self, Vector2(198, 422), "Lap", Graphite.title(600), 29, GREY)
	Graphite.text_r(self, Vector2(605, 427), _time(lap) if lap >= 0 else "Ready", Graphite.mono(600), 41, WHITE)
	Graphite.text(self, Vector2(198, 475), "Best", Graphite.title(600), 27, GREY)
	Graphite.text_r(self, Vector2(605, 475), _time(best) if best > 0 else "—", Graphite.mono(600), 31, GREY)
	_pedal(533, "Throttle", car.input_throttle, GREEN)
	_pedal(582, "Brake", car.input_brake, RED)
	_circuit()


func _draw() -> void:
	_timing()
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color("080a0e"))
	_tachometer()
	_tires()
	_gear_and_aero()
	_stopwatch()
	_pcm()
