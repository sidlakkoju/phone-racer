extends Node2D
## Small race instrument on the dash. The center display stays interactive.
const FONT := preload("res://ui/fonts/InterTight.ttf")
const MONO := preload("res://ui/fonts/JetBrainsMono.ttf")
const ICE := Color("#daeeeb")
const MINT := Color("#45efcf")
const AMBER := Color("#ffad48")
const FRAME := Color("#26363d")
var car: Car
var pod: Node3D
var screen: SubViewport
var warning := ""
var hold := 0.0


func fit(target: Car) -> void:
	car = target
	pod = Node3D.new()
	pod.name = "Instruments"
	car.model().scene.add_child(pod)
	pod.position = Vector3(-0.409, 0.81, -0.555)
	pod.rotation.x = -0.15
	screen = SubViewport.new()
	screen.size = Vector2i(560, 150)
	screen.disable_3d = true
	pod.add_child(screen)
	screen.add_child(self)
	_panel(Vector3(0.113, 0.029, 0.049), -0.03, Color("#141a1f"), -0.047)
	_panel(Vector3(0.237, 0.076, 0.053), -0.028, Color("#13191c"))
	_panel(Vector3(0.228, 0.066, 0.006), 0.0, Color("#282f32"))
	var face := _panel(Vector3(0.218, 0.0584, 0.003), 0.004, Color("#06070a"))
	# The front face uses the top-left sixth of a BoxMesh UV atlas.
	face.uv1_scale = Vector3(3, 2, 1)
	face.emission_enabled = true
	face.emission_texture = screen.get_texture()
	face.emission_energy_multiplier = 1.7


func _panel(size_m: Vector3, at: float, tint: Color, height := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	material.roughness = 0.37
	material.metallic = 0.28
	var panel := BoxMesh.new()
	panel.size = size_m
	panel.material = material
	var part := MeshInstance3D.new()
	part.layers = Graphics.WATCHED_LAYER
	part.mesh = panel
	part.position = Vector3(0.0, height, at)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pod.add_child(part)
	return material


func _process(delta: float) -> void:
	var active := car.model().interior_view
	pod.visible = active
	if not active:
		screen.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	if car.abs_active or car.tc_active:
		warning = "ABS" if car.abs_active else "TC"
		hold = 0.30
	else:
		hold -= delta
	screen.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 0, 560, 150), Color("#04090e"))
	var speed := str(roundi(SpeedUnits.from_mps(absf(car.speed))))
	var gear := "R" if car.gear < 0 else ("N" if car.gear == 0 else "D")
	draw_string(MONO, Vector2(24, 126), gear, HORIZONTAL_ALIGNMENT_CENTER, 77, 97, MINT)
	draw_line(Vector2(125, 44), Vector2(125, 133), FRAME, 5)
	draw_string(FONT, Vector2(141, 132), speed, HORIZONTAL_ALIGNMENT_CENTER, 247, 128, ICE)
	draw_string(MONO, Vector2(400, 128), SpeedUnits.label().to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 39, ICE)
	if hold > 0.0:
		draw_string(MONO, Vector2(400, 79), warning, HORIZONTAL_ALIGNMENT_LEFT, -1, 46, AMBER)
	# Braking fills from the right, acceleration from the left.
	for i in 27:
		var tint := FRAME
		if i < roundi(27 * car.input_throttle):
			tint = MINT
		if 26 - i < roundi(27 * car.input_brake):
			tint = Color("#ff4524")
		draw_rect(Rect2(11 + 20 * i, 9, 16, 15), tint)
