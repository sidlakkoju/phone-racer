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
	DirAccess.make_dir_recursive_absolute(out_dir)
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)
	var paint := OS.get_environment("PAINT")
	for k in 8:
		var a := TAU * k / 8.0
		steps.append({"name": "turn_%d" % k, "orbit": a, "dist": 5.6, "height": 1.3})
	steps.append({"name": "wheel_front", "eye": Vector3(-2.2, 0.55, -1.9), "look": Vector3(-0.8, 0.35, -1.2)})
	steps.append({"name": "interior", "eye": Vector3(-1.6, 1.15, -0.1), "look": Vector3(0.1, 0.8, -0.3)})
	steps.append({"name": "rear_braking", "eye": Vector3(0.0, 1.1, 6.0), "look": Vector3(0, 0.7, 0), "brake": true})
	steps.append({"name": "track_chase", "track": true})
	steps.append({"name": "done"})
	if paint != "":
		drive.race.settings.paint = float(paint)



func _process(_delta: float) -> bool:
	frame += 1
	if frame == 30 and OS.get_environment("CAR") != "":
		drive.race.settings.car = float(OS.get_environment("CAR"))
	if frame == 90:
		drive.goto("ground")
		drive.set_physics_process(false)
	if frame < 240:
		return false
	if wait > 0:
		wait -= 1
		if wait == 0:
			_capture()
		return false
	if step_i >= steps.size():
		return false
	var s: Dictionary = steps[step_i]
	if s["name"] == "done":
		_contact_report()
		quit()
		return false
	_setup(s)
	wait = 20
	return false


func _setup(s: Dictionary) -> void:
	var car := drive.car
	car.input_brake = 1.0 if s.get("brake", false) else 0.0
	if s.get("track", false):
		drive.goto("track")
		drive.camera.current = true
		if cam != null:
			cam.current = false
		wait = 120
		return
	if cam == null:
		cam = Camera3D.new()
		cam.fov = 40.0
		get_root().add_child(cam)
	cam.current = true
	var xf := car.global_transform
	var eye: Vector3
	var look: Vector3
	if s.has("orbit"):
		var a: float = s["orbit"]
		eye = Vector3(sin(a) * s["dist"], s["height"], cos(a) * s["dist"])
		look = Vector3(0, 0.45, 0)
	else:
		eye = s["eye"]
		look = s["look"]
	cam.global_position = xf * eye
	cam.look_at(xf * look, Vector3.UP)


func _capture() -> void:
	var s: Dictionary = steps[step_i]
	get_root().get_texture().get_image().save_png("%s/%s.png" % [out_dir, s["name"]])
	step_i += 1


func _contact_report() -> void:
	var car := drive.car
	for i in 4:
		var w: Car.Wheel = car.wheels[i]
		var lowest := INF
		for n in w.spinner.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			var box := mi.global_transform * mi.get_aabb()
			lowest = minf(lowest, box.position.y)
		print("CONTACT wheel %d lowest %.3f contact %.3f gap %+.3f grounded %s" % [i, lowest, w.contact.y, lowest - w.contact.y, w.grounded])
