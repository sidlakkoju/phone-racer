extends SceneTree

# Exercises the imported GLB and the actual view switch, including a second
# switch in the same frame while the old viewport is queued for deletion.
const Display := preload("res://scripts/car/roadster_display.gd")
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	failed = failed or not ok


func _run() -> void:
	var track := RaceTrack.new()
	track.points = PackedVector3Array([Vector3.ZERO, Vector3(60, 0, 50), Vector3(150, 0, 0)])
	track.bounds = Rect2(0, 0, 150, 50)
	var car := Car.new()
	car.definition = CarCatalog.find("roadster")
	car.track = track
	root.add_child(car)
	var model := car._model
	var seat := model.scene.find_child("seat_r", true, false) as Node3D
	var tank := model.scene.find_child("copv_cabin", true, false) as Node3D
	_check(tank.visible and not seat.visible, "Rocket replaces the passenger seat with the tank")
	CarModel.apply_trim(model.scene, "thrust")
	_check(seat.visible and not tank.visible, "Second seat still available on the other trim")
	CarModel.apply_trim(model.scene, "rocket")
	var screen := model.scene.find_child("screen", true, false) as MeshInstance3D
	var panel := -1
	for i in screen.mesh.get_surface_count():
		if screen.mesh.surface_get_material(i).resource_name == "screen_ui":
			panel = i
	if panel < 0:
		push_error("The Roadster screen has no screen_ui surface")
		quit(1)
		return
	# The centre glass is a single planar surface. Additional display
	# polygons at the base of the windscreen would extend beyond this plane.
	var vertices: PackedVector3Array = screen.mesh.surface_get_arrays(panel)[Mesh.ARRAY_VERTEX]
	var pane := Plane(vertices[0], vertices[1], vertices[2])
	var planar := pane.normal.is_normalized()
	for vertex in vertices:
		planar = planar and absf(pane.distance_to(vertex)) < 0.001
	_check(planar, "Only the flat centre panel carries display pixels")
	var parked := screen.get_active_material(panel) as StandardMaterial3D
	_check(parked.emission_texture.get_size() == Vector2(Display.SIZE), "Parked image fits the centre screen")
	_check(model._instruments == null, "Parked car uses the embedded display")
	car.set_interior_view(true)
	var vp := model._instruments
	if vp == null:
		push_error("Cockpit did not start the live display")
		quit(1)
		return
	var display := vp.get_child(0) as Display
	var glow := display.spill
	CarLights.on = true
	display._process(Display.REFRESH)
	_check(glow.visible, "Screen spill is enabled at night")
	CarLights.on = false
	display._process(Display.REFRESH)
	_check(not glow.visible, "Daylight disables screen spill")
	var material := screen.get_active_material(panel) as StandardMaterial3D
	_check(material.emission_texture == vp.get_texture(), "Live telemetry drives the centre screen")
	_check(display.path.size() == 4 and display.path[0] == display.path[-1], "Circuit is closed")
	_check(display._project(Vector3(75, 0, 25)) == Display.MAP_CENTER, "Map uses the track bounds")
	_check(display._time(61.125) == "01:01.125" and display._time(-1) == "--:--.---", "Lap display")
	car.set_interior_view(true)
	_check(model._instruments == vp, "Repeated cockpit updates reuse the viewport")
	car.set_interior_view(false)
	_check(screen.get_active_material(panel) == parked, "External view restores the original material")
	car.set_interior_view(true)
	await process_frame
	_check(not is_instance_valid(vp) and model._instruments != null, "Only the new viewport survives")
	car.set_interior_view(false)
	await process_frame
	await process_frame
	_check(screen.find_children("*", "SpotLight3D", true, false).is_empty(), "No cockpit lights left behind")
	car.free()
	track.free()
	quit(1 if failed else 0)
