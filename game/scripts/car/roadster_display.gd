extends "res://scripts/car/cockpit_display.gd"

## Only the active cockpit renders telemetry on the centre screen.
## Exterior views use the still embedded in the GLB.
const SIZE := Vector2i(1024, 640)
const RED := Color("ff3128")
const MID := Color("ee4339")
const LOW := Color("91302a")
const LINE := Color("57110f")
const PANEL := Color("180403")
const MAP_CENTER := Vector2(604, 200)
const MAP_SIZE := Vector2(346, 190)
const PRESETS := {
	"Auto": ["auto", "auto", "auto", "auto"],
	"Low Drag": ["low", "closed", "in", "auto"],
	"High Downforce": ["high", "open", "out", "on"],
}
const SURFACES := ["wing", "flap", "bargeboards", "fans"]

var _grid := PackedVector2Array()
var _route := PackedVector2Array()
var _risers := PackedVector2Array()
var spill: Light3D
var acceleration := Vector2.ZERO
var _velocity := Vector3.ZERO
var _pane := Rect2()
var _glass := Plane()
var docked: Node2D


func attach(target: Car, screen: MeshInstance3D) -> SubViewport:
	for i in screen.mesh.get_surface_count():
		var base := screen.mesh.surface_get_material(i) as StandardMaterial3D
		if base == null or base.resource_name != "screen_ui":
			continue
		# Only the flat glass accepts taps. Exclude the bezel and stalk.
		var vertices: PackedVector3Array = screen.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		_glass = Plane(vertices[0], vertices[1], vertices[2])
		_pane = Rect2(Vector2(vertices[0].x, vertices[0].y), Vector2.ZERO)
		for vertex in vertices:
			_pane = _pane.expand(Vector2(vertex.x, vertex.y))
		var vp := _attach(target, screen, SIZE, MAP_CENTER, MAP_SIZE)
		# Backlight spill onto the adjacent grip, console and overwrap at night.
		# The panel is in model space. Aim aft so the screen cannot light itself.
		# Tail lamps already prepare a local point light on WebGL. Match
		# that path so entering the cabin doesn't link spot programs for
		# every surface the backlight touches, including the moving wiper.
		if Graphics.web():
			var lamp := OmniLight3D.new()
			lamp.omni_range = 0.54
			lamp.position = Vector3(0.0, 0.685, -0.27)
			spill = lamp
		else:
			var lamp := SpotLight3D.new()
			lamp.position = Vector3(0.0, 0.685, -0.35)
			lamp.rotation.y = PI
			lamp.spot_range = 0.64
			lamp.spot_angle = 82.0
			lamp.spot_angle_attenuation = 0.55
			spill = lamp
		spill.name = "PanelGlow"
		spill.light_color = Color("ff3930")
		spill.light_energy = 0.055
		spill.light_size = 0.022
		spill.light_specular = 0.12
		spill.light_cull_mask = Graphics.WATCHED_LAYER | Graphics.CAR_LAYER
		spill.visible = CarLights.on
		screen.add_child(spill)
		vp.tree_exiting.connect(spill.queue_free)
		var surface := base.duplicate() as StandardMaterial3D
		surface.albedo_texture = null
		surface.albedo_color = Color("060609")
		surface.emission_texture = vp.get_texture()
		surface.emission_energy_multiplier = 1.55
		surface.metallic_specular = 0.14
		surface.roughness = 0.27
		screen.set_surface_override_material(i, surface)
		return vp
	queue_free()
	return null


# Intersect the cockpit glass directly so a tap on mobile never has to build
# collision shapes for the whole car. Return the anchor in the screen's frame.
func pick_glass(cam: Camera3D, at: Vector2) -> Variant:
	var inv := car.model()._screen.get_global_transform_interpolated().affine_inverse()
	var local: Variant = _glass.intersects_ray(inv * cam.project_ray_origin(at), inv.basis * cam.project_ray_normal(at))
	if local == null or not _pane.has_point(Vector2(local.x, local.y)):
		return null
	return local


func _process(delta: float) -> void:
	super(delta)
	spill.visible = CarLights.on


func _physics_process(delta: float) -> void:
	var local := car.global_basis.inverse() * (car.linear_velocity - _velocity)
	_velocity = car.linear_velocity
	var sample := Vector2(local.x, local.z) / (9.81 * delta) if car.linear_velocity.length() > 0.25 else Vector2.ZERO
	acceleration = acceleration.lerp(sample.limit_length(6), 1.0 - exp(-delta * 12.0))


func _ready() -> void:
	super()
	_velocity = car.linear_velocity
	# A shallow perspective grid and a raised trace, sampled once per circuit.
	for row in 15:
		var k := row / 14.0
		var spacing := lerpf(10, 24, k)
		var y := 100.0 + k * (88 + 140 * k)
		for col in range(-floori(186 / spacing), floori(186 / spacing) + 1):
			var p := Vector2(MAP_CENTER.x + col * spacing, y)
			_grid.append(p)
			_grid.append(p + Vector2(1.4, 0))
	for i in path.size():
		var p := _tilt(path[i])
		_route.append(p)
		if i % 3 == 0:
			_risers.append(p)
			_risers.append(p + Vector2(0, 12))


func _tilt(p: Vector2) -> Vector2:
	var v := p - MAP_CENTER
	return MAP_CENTER + Vector2(v.x * (1.0 + v.y * 0.0011), v.y * 0.89)


func _text(x: float, y: float, s: String, px := 17, col := MID, align := 0.0) -> void:
	var font := Graphite.display() if px >= 22 else Graphite.title(550)
	if align != 0:
		x -= Graphite.width(font, s, px) * align
	draw_string(font, Vector2(x, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


func _panel(r: Rect2, active := false) -> void:
	draw_rect(r, Color("440806") if active else PANEL)
	draw_rect(r, RED if active else Color("360907"), false, 1.0)
	if active:
		draw_rect(r.grow(2), Color(1, 0.08, 0, 0.14), false, 4)


func _status(expanded := false, page := "Track") -> void:
	var gear := "R" if car.gear < 0 else ("N" if car.gear == 0 else "D")
	for i in 4:
		var lit := "PRND"[i] == gear
		_text(12 + i * 19, 34, "PRND"[i], 17, RED if lit else LOW)
		if lit:
			draw_rect(Rect2(12 + i * 19, 39, 11, 2), RED)
	_text(104, 35, "%d %s" % [roundi(SpeedUnits.from_mps(absf(car.speed))), SpeedUnits.label()], 22, RED)
	var racer := _racer()
	var mode := "Track Mode" if page in ["Track", "Setup"] else "Roadster"
	if racer != null:
		mode = "%d / %d    ·    %s    ·    POS %d" % [racer.lap_number(drive.race.laps), drive.race.laps, _time(lap), racer.position]
	elif drive != null and drive.in_playground():
		mode = "Proving Ground"
	elif lap >= 0:
		mode = "Lap    ·    " + _time(lap)
	_text(512, 34, mode, 18, RED, 0.5)
	var now := Time.get_datetime_dict_from_system()
	_text(884 if expanded else 1012, 34, "%s %d   ·   %02d:%02d" % [["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][now.month - 1], now.day, now.hour, now.minute], 17, MID, 1)


func _racer() -> Competitor:
	if drive == null or drive.race == null or not drive.race.racing:
		return null
	return drive.watched if drive.watched != null else drive.race.player


func _bar(x: int, y: int, title: String, value: float, reading := "") -> void:
	_panel(Rect2(x, y, 190, 62))
	_text(x + 12, y + 25, title)
	_text(x + 178, y + 25, reading if reading != "" else "%d%%" % roundi(value * 100), 17, RED, 1)
	draw_rect(Rect2(x + 12, y + 40, 166, 7), LINE)
	draw_rect(Rect2(x + 12, y + 40, 166 * clampf(value, 0, 1), 7), RED)
	for i in 3:
		draw_rect(Rect2(x + 53 + i * 41.5, y + 37, 1, 10), PANEL)


func _car_icon(p: Vector2, k: float) -> void:
	draw_set_transform(p, 0, Vector2.ONE * k)
	var outline := PackedVector2Array([Vector2(-23,-40), Vector2(-20,-47), Vector2(-13,-50),
		Vector2(13,-50), Vector2(20,-47), Vector2(23,-40), Vector2(21,0), Vector2(24,38),
		Vector2(19,48), Vector2(-19,48), Vector2(-24,38), Vector2(-21,0), Vector2(-23,-40)])
	draw_polyline(outline, LOW, 1.6, true)
	draw_polyline(PackedVector2Array([Vector2(-20,-20), Vector2(-15,-24), Vector2(15,-24),
		Vector2(20,-20), Vector2(15,-7), Vector2(-15,-7), Vector2(-20,-20)]), LOW, 1.5, true)
	draw_polyline(PackedVector2Array([Vector2(-16,17), Vector2(16,17), Vector2(19,34),
		Vector2(-19,34), Vector2(-16,17)]), LOW, 1.5, true)
	draw_rect(Rect2(-19, 42, 38, 2), RED)
	draw_set_transform(Vector2.ZERO)


func _wheels(x: int, grip: bool) -> void:
	_panel(Rect2(x, 334, 190, 214))
	_text(x + 12, 362, "Tyre grip" if grip else "Wheel load")
	_text(x + 178, 362, "%" if grip else "kN", 15, MID, 1)
	var center := Vector2(x + 95, 456)
	_car_icon(center, 1.43)
	for i in 4:
		var w := car.wheels[i]
		var side := -1 if i % 2 == 0 else 1
		var p := center + Vector2(side * 35, -42 if i < 2 else 42)
		var reading := str(roundi(w.grip_usage * 100)) if grip else "%.1f" % (w.load / 1000.0)
		draw_rect(Rect2(p - Vector2(4, 12), Vector2(8, 24)), RED if w.grounded else LINE)
		_text(p.x + side * 9, p.y + 6, reading if w.grounded else "–", 17, RED, 1 if side < 0 else 0)


func _g_meter() -> void:
	_panel(Rect2(204, 126, 190, 200))
	_text(216, 152, "G meter")
	var g := acceleration
	_text(382, 152, "%.2f" % g.length(), 17, RED, 1)
	var p := Vector2(299, 237)
	for i in [1, 2, 3]:
		draw_arc(p, 22 * i, 0, TAU, 64, LINE, 1.0, true)
	draw_line(p - Vector2(78, 0), p + Vector2(78, 0), LINE)
	draw_line(p - Vector2(0, 71), p + Vector2(0, 71), LINE)
	var dot := p + (g * 22).limit_length(66)
	draw_line(p, dot, MID, 2, true)
	draw_circle(dot, 10, RED, false, 1.5, true)
	draw_circle(dot, 4, RED, true, -1, true)


func _map(xf := Transform2D.IDENTITY) -> void:
	_panel(Rect2(402, 56, 404, 270))
	draw_multiline(_grid, LINE, 1.4)
	if path.is_empty() or (drive != null and drive.in_playground()):
		_text(604, 183, "Proving Ground", 26, RED, 0.5)
		_text(604, 221, "Top speed   %d %s" % [roundi(SpeedUnits.from_mps(drive.run_top if drive else 0)), SpeedUnits.label()], 19, MID, 0.5)
		return
	_text(414, 82, "Lap")
	_text(794, 82, "Elevation  %d m" % roundi(car.global_position.y), 16, MID, 1)
	if not _risers.is_empty():
		draw_multiline(_risers, LINE, 1)
	draw_polyline(_route, Color("610f0b"), 8, true)
	draw_polyline(_route, RED, 3, true)
	draw_circle(_route[0], 5, RED)
	if _racer() != null:
		for other in drive.race.competitors:
			if other.car != car:
				draw_circle(_tilt(_project(other.car.global_position)).clamp(Vector2(410, 96), Vector2(798, 316)), 3, Color("ffa28b"))
	var here := _tilt(_project(car.global_position)).clamp(Vector2(418, 102), Vector2(790, 309))
	var forward := -car.global_basis.z
	draw_set_transform_matrix(xf * Transform2D(Vector2(forward.x, forward.z).angle(), here))
	draw_colored_polygon(PackedVector2Array([Vector2(15, 0), Vector2(-10, -9), Vector2(-6, 0), Vector2(-10, 9)]), Color.WHITE)
	draw_set_transform(Vector2.ZERO)


func _session() -> void:
	_panel(Rect2(402, 334, 404, 214))
	_text(416, 362, "Session")
	_text(416, 398, "Last", 16)
	_text(416, 429, _time(last), 27, RED)
	_text(416, 488, "Best", 16)
	_text(416, 519, _time(best), 27, RED)
	draw_line(Vector2(580, 378), Vector2(580, 526), LINE)
	var racer := _racer()
	if racer != null and not racer.lap_times.is_empty():
		for i in mini(racer.lap_times.size(), 5):
			var n := racer.lap_times.size() - i
			_text(599, 398 + i * 30, "Lap %d" % n, 16)
			_text(790, 398 + i * 30, _time(racer.lap_times[n - 1]), 18, RED, 1)
	else:
		_text(600, 398, "Current lap", 16)
		_text(600, 429, _time(lap), 27, RED)
		_text(600, 488, "Speed", 16)
		_text(600, 519, "%d %s" % [roundi(SpeedUnits.from_mps(absf(car.speed))), SpeedUnits.label()], 27, RED)


func _preset() -> String:
	var a := car.model().actuators
	var current := []
	for key in SURFACES:
		current.append(a.get_control(key))
	var key: Variant = PRESETS.find_key(current)
	return key if key != null else "Custom"


func _dynamics() -> void:
	var a := car.model().actuators
	var wing: String = "Stowed" if a.state("wing") < 0.01 else CarControls.OPTION_NAMES[a.mode]
	_panel(Rect2(814, 56, 202, 202))
	_text(826, 83, "Dynamics", 18, RED)
	_text(1004, 107, _preset(), 17, RED, 1)
	var y := 143
	for pair in [["Wing", wing], ["Hood vent", "Open" if a.state("flap") > 0.5 else "Closed"],
			["Bargeboards", "Out" if a.state("bargeboard") > 0.5 else "In"], ["Fans", "%d%%" % roundi(a.fan_level() * 100)]]:
		_text(826, y, pair[0], 16)
		_text(1004, y, pair[1], 16, RED, 1)
		y += 32
	var t := car.tuning
	var total := t.downforce_front + t.downforce_rear
	_balance(266, "Brake balance", t.brake_bias_front)
	_balance(354, "Aero balance", t.downforce_front / total if total > 0 else -1)
	_panel(Rect2(814, 442, 202, 106))
	for i in 2:
		var active := car.abs_active if i == 0 else car.tc_active
		var enabled := t.abs_enabled if i == 0 else t.tc_enabled
		_text(866 + i * 96, 480, "ABS" if i == 0 else "TCS", 17, MID, 0.5)
		_text(866 + i * 96, 519, "Active" if active else ("On" if enabled > 0.5 else "Off"), 20, RED, 0.5)


func _balance(y: int, title: String, front: float) -> void:
	_panel(Rect2(814, y, 202, 80))
	_text(826, y + 25, title)
	if front < 0:
		_text(826, y + 61, "No load")
		return
	_text(826, y + 61, "%d%%" % roundi(front * 100), 19, RED)
	_text(1004, y + 61, "%d%%" % (100 - roundi(front * 100)), 19, RED, 1)
	draw_rect(Rect2(878, y + 50, 74, 5), LINE)
	draw_rect(Rect2(878, y + 50, front * 74, 5), RED)


func _dashboard() -> void:
	_bar(6, 56, "Brake", car.input_brake)
	_bar(204, 56, "Accel", car.input_throttle)
	_bar(6, 126, "Steering", absf(car.input_steer), "%d°" % roundi(rad_to_deg(car.steer_angle)))
	_bar(6, 196, "Motor", car.engine_rpm / car.tuning.redline_rpm, "%d rpm" % roundi(car.engine_rpm))
	_bar(6, 266, "Load", car.engine_load)
	_g_meter()
	_wheels(6, false)
	_wheels(204, true)
	_map()
	_session()
	_dynamics()


func _track_footer(setup: bool) -> void:
	_text(102, 607, "Dashboard" if setup else "Setup", 21, RED, 0.5)
	_text(916, 607, "Exit Track Mode", 19, RED, 0.5)
	var load := car.downforce_kg()
	draw_rect(Rect2(204, 570, 602, 63), PANEL)
	draw_rect(Rect2(204, 630, 602, 3), LINE)
	var fan := car.model().actuators.fan_level()
	draw_rect(Rect2(204, 630, 602 * fan, 3), RED)
	_text(222, 607, "Downforce    %d kgf" % roundi(load.x + load.y), 18, RED)
	_text(787, 607, "Fans    %d%%" % roundi(100 * fan), 18, RED, 1)


func _draw() -> void:
	if is_instance_valid(docked) and not docked.is_queued_for_deletion():
		return
	_timing()
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color.BLACK)
	_status()
	_dashboard()
	_track_footer(false)
