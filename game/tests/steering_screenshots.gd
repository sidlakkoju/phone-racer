extends SceneTree

var drive: DriveScene
var out_dir := ""
var cam: Camera3D
var frame := 0
var steps: Array = []
var step_i := 0
var wait := 0


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/camera")
	DirAccess.make_dir_recursive_absolute(out_dir)
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	for side in [["left", -1.0], ["right", 1.0]]:
		steps.append({"name": "steer_full_%s_cockpit" % side[0], "lock": side[1], "view": "cockpit"})
		steps.append({"name": "steer_full_%s_tyres" % side[0], "lock": side[1], "view": "tyres"})


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 60:
		drive.goto("ground")
		drive.set_physics_process(false)
		drive.get_node("UI").visible = false
	if frame < 240:
		return false
	if frame == 240:
		drive.car.set_physics_process(false)
		cam = Camera3D.new()
		cam.fov = 60.0
		get_root().add_child(cam)
	if wait > 0:
		wait -= 1
		if wait == 0:
			_capture()
		return false
	if step_i >= steps.size():
		quit()
		return false
	var s: Dictionary = steps[step_i]
	var car := drive.car
	car.steer_angle = deg_to_rad(car.tuning.max_steer_deg) * s["lock"]
	car._update_wheel_visuals(0.0)
	var cutaway: bool = s["view"] != "cockpit"
	for n in car._model.scene.find_children("*", "MeshInstance3D", true, false):
		var keep := String(n.name).begins_with("steering") or String(n.name).begins_with("branding_steering") or String(n.name).begins_with("wheel_") or String(n.name).begins_with("disc_") or String(n.name).begins_with("caliper_")
		(n as Node3D).visible = keep or not cutaway
	if not cutaway:
		drive.camera.set_mode(ChaseCamera.COCKPIT)
		drive.camera.current = true
	else:
		drive.camera.set_mode(ChaseCamera.CHASE)
		cam.current = true
		var xf := car.global_transform
		cam.global_position = xf * Vector3(-0.344, 1.5, 1.3)
		cam.look_at(xf * Vector3(-0.15, -0.35, -1.5), xf.basis.y)
	wait = 20
	return false


func _capture() -> void:
	var s: Dictionary = steps[step_i]
	var car := drive.car
	var fl: Node3D = car.wheels[0].steered
	var nose := -(fl.global_basis.z)
	var side := nose.dot(car.global_basis.x)
	print("STEER %s steer %.1f deg  front tyre points %s  steering wheel %.0f deg %s as seen by the driver" % [s["name"], rad_to_deg(car.steer_angle), "right" if side > 0.0 else "left", absf(rad_to_deg(car.steer_angle * CarModel.STEERING_RATIO)), "clockwise" if car.steer_angle > 0.0 else "anticlockwise"])
	get_root().get_texture().get_image().save_png("%s/%s.png" % [out_dir, s["name"]])
	step_i += 1
