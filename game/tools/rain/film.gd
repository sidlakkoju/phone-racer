extends Camera3D
## A hands-off lap. Positions are in the Roadster's local frame.
const SHOTS := [
	[Vector3(3.8, 0.55, -5.5), Vector3(2.3, 0.25, -5.8), 27.0],
	[Vector3(-3.1, 0.36, 5.7), Vector3(-4.0, 0.64, 6.3), 27.0],
	[Vector3(0.6, 1.15, 6.8), Vector3(-1.2, 3.3, 8.7), 32.0],
	[Vector3(-4.0, 0.24, -5.2), Vector3(-3.5, 0.57, -6.7), 28.0],
	[Vector3(5.7, 0.54, 4.8), Vector3(2.4, 0.34, 5.9), 31.0],
	[Vector3(1.25, 0.54, -6.5), Vector3(-1.7, 0.20, -5.9), 23.0],
]
const DURATION := 4.0
var elapsed := 0.0
var car: Car
var lens := CameraAttributesPractical.new()
var shutter := preload("shutter.gd").new()


func start(drive: DriveScene) -> void:
	car = drive.car
	drive.set_physics_process(false)
	drive.race.settings.opponents = 0
	drive.race.settings.laps = 5
	drive.race.bot_level = 5
	drive.goto("race")
	drive.get_node("UI").hide()
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_priority = 90
	drive.add_child(self)
	lens.dof_blur_far_enabled = true
	lens.dof_blur_far_transition = 19.0
	lens.dof_blur_amount = 0.085
	attributes = lens
	compositor = Compositor.new()
	compositor.compositor_effects = [shutter]
	make_current()


func _process(delta: float) -> void:
	elapsed += delta
	shutter.exposure = 0.0 if fmod(elapsed, DURATION) < delta * 1.5 else minf(2.5, 0.012 / delta)
	var shot: Array = SHOTS[int(elapsed / DURATION) % SHOTS.size()]
	var t := fmod(elapsed, DURATION) / DURATION
	var xf := car.get_global_transform_interpolated()
	var offset: Vector3 = shot[0].lerp(shot[1], t)
	global_position = xf * offset
	look_at(xf * Vector3(0, 0.18, 0))
	fov = shot[2]
	lens.dof_blur_far_distance = offset.length() + 2.3


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		get_viewport().set_input_as_handled()
		if event.keycode == KEY_ESCAPE:
			get_tree().quit()
