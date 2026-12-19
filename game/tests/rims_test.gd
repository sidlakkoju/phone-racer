extends SceneTree

var drive: DriveScene
var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	drive.carried_settings = RaceSettings.new()
	drive.carried_settings.car = CarCatalog.index_of("roadster")
	root.add_child(drive)
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _wait(n := 3) -> void:
	for i in n:
		await process_frame


func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = down
		root.push_input(e, true)
	await _wait()


func _wheels(car: Car) -> Array[Mesh]:
	var out: Array[Mesh] = []
	for w in car.wheels:
		var wheel := w.spinner.find_child("wheel_*", true, false) as MeshInstance3D
		if wheel == null or w.spinner.get_parent() != w.steered or w.steered.get_parent() != w.pivot:
			return []
		out.append(wheel.mesh)
	return out


func _tyres(mesh: Mesh) -> Dictionary:
	var found := {}
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i)
		if mat != null and mat.resource_name in ["rubber", "tyre_wall"]:
			found[mat.resource_name] = mat
	return found


func _custom(wheels: Array[Mesh], stock: Array[Mesh]) -> bool:
	if wheels.size() != 4 or stock.size() != 4:
		return false
	for i in 4:
		var tyres := _tyres(stock[i])
		if wheels[i] == stock[i] or tyres.size() != 2 or _tyres(wheels[i]) != tyres:
			return false
		if not wheels[i].get_aabb().is_equal_approx(stock[i].get_aabb()):
			return false
	return true


func _surface(mesh: Mesh, key: String) -> int:
	for i in mesh.get_surface_count():
		if mesh.surface_get_material(i).resource_name == key:
			return i
	return -1


func _run() -> void:
	await _wait(15)
	var m := drive.menu
	var room := drive.showroom
	var stock := _wheels(room.display)
	_check(m.rim_index() == 0 and m.settings().roadster_rims == "stock" and stock.size() == 4, "factory wheels by default")
	var wheel := room.display.wheels[2].spinner.get_node("wheel_rl") as MeshInstance3D
	var basis := wheel.basis
	var wet := StandardMaterial3D.new()
	wheel.set_surface_override_material(_surface(wheel.mesh, "tyre_wall"), wet)
	await _key(KEY_R)
	_check(room.rims_open, "R opens the Roadster rim preview")
	await _key(KEY_RIGHT)
	var apex := _wheels(room.display)
	_check(room.display.roadster_rims == "apex" and _custom(apex, stock), "Apex keeps the tyres and suspension on all four wheels")
	_check(wheel.basis.x.x < -0.99 and wheel.get_active_material(_surface(wheel.mesh, "tyre_wall")) == wet, "left face points out and keeps the sidewall override")
	await _key(KEY_SPACE)
	_check(room.rims_open and not room.rim_detail and _wheels(room.display) == apex, "whole-car view keeps the same wheels")
	await _key(KEY_RIGHT)
	var forge := _wheels(room.display)
	var distinct := not apex.is_empty() and not forge.is_empty() and forge[0].get_faces() != apex[0].get_faces()
	_check(room.display.roadster_rims == "forge" and _custom(forge, stock) and distinct, "Forge has distinct spoke geometry")
	await _key(KEY_RIGHT)
	_check(m.rim_index() == 0 and _wheels(room.display) == stock, "cycling restores the original GLB meshes")
	_check(wheel.basis == basis and wheel.get_active_material(_surface(wheel.mesh, "tyre_wall")) == wet, "restores the original orientation and finish")
	await _key(KEY_LEFT)
	await _key(KEY_ESCAPE)
	_check(not room.rims_open and m.screen == "car" and m.settings().roadster_rims == "forge", "Left wraps and Esc keeps the choice")
	m.settings().roadster_rims = "retired"
	await _wait()
	_check(m.rim_index() == 0 and _wheels(room.display) == stock, "an unknown saved style falls back to factory wheels")
	m.set_value("rims", 1)
	await _key(KEY_R)
	await _key(KEY_ENTER)
	_check(not room.rims_open and m.screen == "car", "Enter exits the preview without advancing")
	m.set_value("car", "gt3rs")
	await _wait()
	await _key(KEY_R)
	_check(not room.rims_open and room.display.definition.id == "gt3rs", "other cars have no Roadster rim selector")
	_check(not m.set_value("rims", 2), "other cars cannot overwrite the Roadster choice")
	var path := "user://rims_test_%d.tres" % OS.get_process_id()
	_check(ResourceSaver.save(m.settings(), path) == OK, "save while a different car is selected")
	var saved := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as RaceSettings
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_check(saved != null and saved.roadster_rims == "apex", "the Roadster style survives a settings round trip")
	m.set_value("car", "roadster")
	await _wait()
	_check(m.rim_index() == 1 and _custom(_wheels(room.display), stock), "returning to the Roadster restores Apex")
	m.set_value("opponents", 1)
	m.start()
	await _wait()
	_check(drive.car.roadster_rims == "apex" and _custom(_wheels(drive.car), stock), "the player races on the selected rims")
	var ai := drive.race.ai_cars()
	_check(ai.size() == 1 and _wheels(ai[0]) == stock, "a newly spawned opponent still uses the unmodified GLB")
	for c in drive.race.competitors:
		c.driver = null
	drive.race.end_race()
	await _wait()
	print("rims_test: %d failures" % failures)
	quit(1 if failures else 0)
