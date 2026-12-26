extends SceneTree
## The desktop boot scene opens the garage, and its worker build hands the game a
## finished circuit and racing line, so nothing is built twice.
##
##   PHONE_RACER_PORT=0 godot --headless --path . --script res://tests/desktop_boot_test.gd

var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	print(("PASS " if ok else "FAIL ") + message)
	if not ok:
		failures += 1


func _run() -> void:
	for platform in ["linux", "macos", "windows"]:
		_check(ProjectSettings.get_setting("application/run/main_scene." + platform) == "res://scenes/boot_desktop.tscn", "%s starts on the loading screen" % platform)
	var boot: Node = load("res://scenes/boot_desktop.tscn").instantiate()
	root.add_child(boot)
	current_scene = boot
	for i in 5:
		await process_frame
	_check(not is_instance_valid(boot) and current_scene is DriveScene and current_scene.menu.active, "The loading screen gives way to the menu")
	current_scene.queue_free()
	await process_frame

	# The headless shortcut above already opened the Roadster. Start the
	# desktop build with a cold pick cache, like a fresh process.
	CarPicker._shapes.clear()
	var drive: DriveScene = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	await drive.prebuild()
	var line := drive.prebuilt_line
	var prepared := CarPicker._shapes.duplicate()
	var changed := []
	for shape: Shape3D in prepared.values():
		if shape != null:
			shape.changed.connect(func() -> void: changed.append(true), CONNECT_ONE_SHOT)
	_check((drive.get_node("RaceTrack") as RaceTrack).prepared, "The circuit is built before the game enters the tree")
	_check((drive.get_node("RaceTrack") as RaceTrack).finished, "The scenery is placed before the game enters the tree")
	root.add_child(drive)
	current_scene = drive
	_check(drive.race.line == line, "The game drives the racing line the loading screen built")
	_check(drive.track.find_children("TerrainBody", "", false, false).size() == 1, "The terrain has one collision body")
	_check(drive.menu.active, "The menu is open")
	await process_frame
	for id in ["roadster", "gt3rs"]:
		var car := drive.showroom.car_at(CarCatalog.index_of(id))
		_check(_picks_ready(car, prepared), "%s uses prepared or baked shapes with the exact mesh triangles" % id)
	_check(changed.is_empty(), "Attaching pick bodies leaves the cooked shapes unchanged")
	print("RESULT desktop boot test %s" % ("failed" if failures else "passed"))
	quit(1 if failures else 0)


func _picks_ready(car: Car, prepared: Dictionary) -> bool:
	if CarPicker.for_car(car) == null:
		return false
	var bodies := car.find_children("Pick", "StaticBody3D", true, false)
	for body in bodies:
		var mesh := (body.get_parent() as MeshInstance3D).mesh
		var shape := (body.get_child(0) as CollisionShape3D).shape as ConcavePolygonShape3D
		# Non-factory rims carry an exact baked shape on the replacement mesh.
		var expected: Shape3D = mesh.get_meta("pick_shape") if mesh.has_meta("pick_shape") else prepared.get(mesh.get_instance_id())
		if shape == null or shape != expected or shape.get_faces() != mesh.get_faces():
			return false
	return not bodies.is_empty()
