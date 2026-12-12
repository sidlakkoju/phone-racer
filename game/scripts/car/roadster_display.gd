extends "res://scripts/car/cockpit_display.gd"

## Only the active cockpit renders telemetry on the centre screen.
## Parked and distant cars use the still embedded in the GLB.
const SIZE := Vector2i(1024, 640)
const RED := Color("ff2e29")
const MID := Color("dc3637")
const LOW := Color("8f2529")
const PANEL := Color("160609")
const MAP_CENTER := Vector2(531, 245)

var spill: SpotLight3D


func attach(target: Car, screen: MeshInstance3D) -> SubViewport:
	for i in screen.mesh.get_surface_count():
		var base := screen.mesh.surface_get_material(i) as StandardMaterial3D
		if base == null or base.resource_name != "screen_ui":
			continue
		var vp := _attach(target, screen, SIZE, MAP_CENTER, Vector2(493, 317))
		# Backlight spill onto the adjacent grip, console and overwrap at night.
		# The panel is in model space. Aim aft so the screen cannot light itself.
		spill = SpotLight3D.new()
		spill.name = "PanelGlow"
		spill.position = Vector3(0.0, 0.685, -0.35)
		spill.rotation.y = PI
		spill.spot_range = 0.64
		spill.spot_angle = 82.0
		spill.spot_angle_attenuation = 0.55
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


func _process(delta: float) -> void:
	super(delta)
	spill.visible = CarLights.on


func _text(x: float, y: float, s: String, size := 20, col := MID, right := false) -> void:
	var f := Graphite.mono(600)
	if right:
		x -= f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(f, Vector2(x, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


func _bar(y: float, title: String, value: float) -> void:
	_text(34, y, title, 20)
	_text(228, y, "%d%%" % roundi(value * 100), 20, RED, true)
	draw_rect(Rect2(34, y + 15, 194, 7), LOW)
	draw_rect(Rect2(34, y + 15, 194 * clampf(value, 0, 1), 7), RED)


func _map() -> void:
	if path.is_empty() or (drive != null and drive.in_playground()):
		_text(376, 247, "PROVING GROUND", 36)
		return
	_text(281, 99, "Circuit", 19)
	draw_polyline(path, Color("5a1115"), 10.0, true)
	draw_polyline(path, RED, 3.2, true)
	draw_circle(path[0], 6, RED)
	var here := _project(car.global_position).clamp(Vector2(275, 79), Vector2(787, 388))
	var direction := -car.global_basis.z
	var angle := Vector2(direction.x, direction.z).angle()
	var arrow := PackedVector2Array()
	for p in [Vector2(16, 0), Vector2(-12, -10), Vector2(-6, 0), Vector2(-12, 10)]:
		arrow.append(here + p.rotated(angle))
	draw_colored_polygon(arrow, Color.WHITE)


func _draw() -> void:
	var speed := str(roundi(SpeedUnits.from_mps(absf(car.speed))))
	var units := SpeedUnits.label().to_upper()
	var gear := "R" if car.gear < 0 else ("N" if car.gear == 0 else "D")
	_timing()
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color("050507"))
	for r in [Rect2(14, 62, 234, 208), Rect2(14, 280, 234, 278), Rect2(258, 62, 546, 343),
			  Rect2(258, 415, 546, 143), Rect2(814, 62, 196, 496)]:
		draw_rect(r, PANEL)
		draw_rect(r, Color("4f1114"), false, 1.5)
	_text(27, 39, "R O A D S T E R", 23, RED)
	_text(455, 39, "TRACK MODE", 21, RED)
	_text(989, 39, "ROCKET", 22, RED, true)
	_text(36, 112, gear, 35, RED)
	_text(225, 170, speed, 86, RED, true)
	_text(221, 215, units, 26, MID, true)
	_bar(326, "Accel", car.input_throttle)
	_bar(408, "Brake", car.input_brake)
	_bar(490, "Steer", absf(car.input_steer))
	_map()
	_text(281, 456, "Lap", 21)
	_text(281, 525, _time(lap), 42, RED)
	_text(781, 458, "Session best", 17, MID, true)
	_text(781, 520, _time(best), 23, RED, true)
	var aero := car._model.actuators
	_text(834, 99, "Dynamics", 22, RED)
	var wing := "Stowed"
	if aero.state("wing") > 0.01:
		wing = {"low": "Low drag", "high": "Downforce", "brake": "Air brake"}.get(aero.mode, "Deployed")
	var y := 149
	for pair in [["Rear wing", wing], ["Front flap", "%d%%" % roundi(100 * aero.state("flap"))],
			["Fan", "%d%%" % roundi(100 * aero.fan_level())], ["ABS", "Active" if car.abs_active else "Standby"],
			["Traction", "Active" if car.tc_active else "Standby"]]:
		_text(835, y, pair[0], 18)
		_text(985, y + 33, pair[1], 22, RED, true)
		y += 85
	draw_rect(Rect2(14, 576, 996, 49), Color("26080b"))
	_text(32, 610, "AERO", 20)
	_text(462, 610, "TELEMETRY", 20, RED)
	_text(987, 610, "LAST   " + _time(last), 20, MID, true)
