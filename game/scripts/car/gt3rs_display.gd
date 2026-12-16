extends "res://scripts/car/cockpit_display.gd"

# The upper row of screen_gt3rs holds the two flanking displays, the face under
# the mechanical needle and the Sport Chrono clock. The lower row is the PCM.
const SIZE := Vector2i(1280, 640)
const TACH := Vector2(504, 148)
const CHRONO := Vector2(1144, 148)
const MAP := Rect2(698, 371, 342, 203)
const WHITE := Color("f5f6fa")
const GREY := Color("bfc5ce")
const RULE := Color("414956")
const RED := Color("ff433d")
const GREEN := Color("62ebac")
const AMBER := Color("ffbb42")
const BLUE := Color("55b2ff")
const CAR_OUTLINE := [
	Vector2(-16, -51), Vector2(16, -51), Vector2(24, -44), Vector2(25, -25),
	Vector2(22, -18), Vector2(22, 13), Vector2(27, 24), Vector2(27, 43),
	Vector2(20, 51), Vector2(-20, 51), Vector2(-27, 43), Vector2(-27, 24),
	Vector2(-22, 13), Vector2(-22, -18), Vector2(-25, -25), Vector2(-24, -44),
	Vector2(-16, -51),
]

var _panel: MeshInstance3D
var _spill: OmniLight3D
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
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://scripts/car/gt3rs_display.gdshader")
	surface.set_shader_parameter("instruments", vp.get_texture())
	screen.set_surface_override_material(0, surface)

	# A soft pool of light from the cluster and PCM. Only the current
	# cockpit owns a light and it leaves with its instrument viewport.
	_panel = screen
	_spill = OmniLight3D.new()
	_spill.name = "InstrumentGlow"
	_spill.position = Vector3(-0.22, 0.87, -0.08)
	_spill.omni_range = 0.67
	_spill.light_color = Color("c4dbff")
	_spill.light_energy = 0.18
	_spill.light_specular = 0.12
	_spill.light_cull_mask = screen.layers
	_spill.visible = CarLights.on
	screen.add_child(_spill)
	vp.tree_exiting.connect(_spill.queue_free)
	return vp


func _process(delta: float) -> void:
	super(delta)
	_spill.visible = CarLights.on
	# GraphicsRig can change the car's layer after a model swap.
	if CarLights.on and _spill.light_cull_mask != _panel.layers:
		_spill.light_cull_mask = _panel.layers


func _label(x: float, y: float, text: String, size: int, ink := WHITE) -> void:
	Graphite.text_c(self, Vector2(x, y), text, Graphite.title(600), size, ink)


func _tachometer() -> void:
	draw_circle(TACH, 135, Color("101116"))
	draw_arc(TACH, 116, 0, TAU, 96, Color("282a30"), 22, true)
	draw_arc(TACH, 128, 0, TAU, 96, RULE, 3, true)
	draw_arc(TACH, 122, 0.035, 0.46, 16, Color("a71922"), 12, true)
	draw_multiline(_ticks, WHITE, 3, true)
	draw_multiline(_redline, RED, 4, true)
	for i in _numbers.size():
		var p := _numbers[i]
		_label(p.x, p.y + 10, str(i), 28, WHITE if i < 9 else RED)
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
	_side_dial(centre)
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


func _side_dial(center: Vector2) -> void:
	draw_circle(center, 112, Color("11151b"))
	draw_arc(center, 110, 0, TAU, 72, RULE, 3, true)
	draw_arc(center, 106, -2.1, -1.04, 16, BLUE, 4, true)


func _gear_and_aero() -> void:
	_side_dial(Vector2(793, 142))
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
	draw_circle(CHRONO, 122, Color("111319"))
	draw_arc(CHRONO, 118, 0, TAU, 80, GREY, 3, true)
	draw_multiline(_seconds, WHITE, 4, true)
	for i in range(0, 60, 10):
		var pos := CHRONO + Vector2.UP.rotated(i * TAU / 60.0) * 76
		_label(pos.x, pos.y + 9, str(60 if i == 0 else i), 26)
	var hand := Vector2.UP.rotated(maxf(lap, 0.0) * TAU / 60.0)
	draw_line(CHRONO - hand * 21, CHRONO + hand * 109, RED, 6, true)
	draw_circle(CHRONO, 8, WHITE)


func _circuit() -> void:
	if path.is_empty() or (drive != null and drive.in_playground()):
		_label(MAP.get_center().x, 487, "Proving ground", 40)
		return
	draw_polyline(path, Color("185d96"), 16.0, true)
	draw_polyline(path, Color("dbf1ff"), 8.0, true)
	draw_circle(path[0], 9, WHITE)
	var here := _project(car.global_position).clamp(MAP.position, MAP.end)
	var forward := -car.global_basis.z
	draw_circle(here, 23, Color("101820"))
	draw_set_transform(here, Vector2(forward.x, forward.z).angle())
	draw_colored_polygon(PackedVector2Array([Vector2(20, 0), Vector2(-12, 14), Vector2(-6, 0), Vector2(-12, -14)]), RED)
	draw_set_transform(Vector2.ZERO)


func _pedal(x: float, label: String, value: float, color: Color) -> void:
	var amount := clampf(value, 0.0, 1.0)
	Graphite.text(self, Vector2(x, 561), label, Graphite.title(600), 32, GREY)
	Graphite.text_r(self, Vector2(x + 218, 561), "%d%%" % roundi(100 * amount), Graphite.title(600), 32, WHITE)
	draw_rect(Rect2(x, 575, 218, 12), RULE)
	draw_rect(Rect2(x, 575, 218 * amount, 12), color)


func _pcm() -> void:
	# The right upper corner of the glass sits behind the dash surround.
	# Leave it clear and use the full height at the centre of the map.
	draw_rect(Rect2(62, 316, 1134, 300), Color("0c0f14"))
	draw_rect(Rect2(614, 316, 582, 300), Color("111c27"))
	for x in range(638, 1196, 48):
		draw_line(Vector2(x, 316), Vector2(x, 616), Color("1b2a37"), 2)
	for y in range(338, 616, 40):
		draw_line(Vector2(614, y), Vector2(1196, y), Color("1b2a37"), 2)
	draw_line(Vector2(614, 316), Vector2(614, 616), RULE, 2)
	_circuit()

	# Keep the time in fixed-width cells. The display is only about 300
	# pixels wide at the driver's eye, even with a full-resolution viewport.
	for row in 3:
		for col in 5:
			if (row + col) % 2 == 0:
				draw_rect(Rect2(107 + col * 9, 338 + row * 9, 9, 9), WHITE)
	Graphite.text(self, Vector2(172, 364), "Track Precision", Graphite.title(600), 36, WHITE)
	Graphite.text_r(self, Vector2(574, 364), "GT3 RS" if car.definition.show_branding else car.definition.plain_name, Graphite.title(600), 30, BLUE)
	draw_rect(Rect2(106, 382, 468, 2), RULE)
	draw_rect(Rect2(106, 382, 156, 4), BLUE)
	Graphite.text(self, Vector2(106, 446), "Lap", Graphite.title(600), 38, GREY)
	var time := _time(lap) if lap >= 0 else "Ready"
	var font := Graphite.title(600)
	var size := 70 if time.length() <= 9 else 59
	var width := Graphite.tabular_width(font, time, size)
	Graphite.text_tabular(self, Vector2(574 - width, 451), time, font, size, WHITE)
	Graphite.text(self, Vector2(106, 502), "Best", font, 34, GREY)
	Graphite.text_r(self, Vector2(574, 502), _time(best) if best > 0 else "—", font, 42, GREY)
	_pedal(106, "Throttle", car.input_throttle, GREEN)
	_pedal(356, "Brake", car.input_brake, RED)


func _draw() -> void:
	_timing()
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color("080a0e"))
	_tachometer()
	_tires()
	_gear_and_aero()
	_stopwatch()
	_pcm()
