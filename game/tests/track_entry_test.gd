extends SceneTree
## Entering another track must not redo work in the frames the player waits through: the
## terrain's collision cooks on a worker, the playground moves to the new scene, the
## racing line leaves out the lanes no driver reads, and the race starts a frame after
## the scene enters the tree. It also drops tracks partway through that work.
##
##   PHONE_RACER_PORT=0 godot --headless --path . --script res://tests/track_entry_test.gd

var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	OS.set_environment("PHONE_RACER_TRACKS_DIR", "user://track_entry_test_tracks")
	var drive: DriveScene = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	root.add_child(drive)
	_run()


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _run() -> void:
	await _wait(10)
	await _cook()
	var stroke := PackedVector2Array()
	for k in 240:
		var a := TAU * k / 240.0
		stroke.append(Vector2(sin(a) * 400.0, sin(a) * cos(a) * 300.0))
	var id := UserTracks.catalog_id(UserTracks.create(stroke, 2400.0, "Track entry"))
	await _enter(id)
	await _change_mind(id)
	await _go_back(id, false)
	await _go_back(id, true)
	await _leave(id)
	UserTracks.remove(id)
	print("RESULT track entry test %s" % ("failed" if failures else "passed"))
	quit(1 if failures else 0)


func _wait(frames: int) -> void:
	for i in frames:
		await process_frame


## The cook leaves the ground exactly as the engine would build it at tree entry.
func _cook() -> void:
	var rt := RaceTrack.new()
	rt.prepare()
	rt.prepare_terrain_space()
	_check(not rt._cook.done, "the terrain cooks on a worker")
	await rt.finish(BuildPacer.new())
	_check(rt._cook.done, "a paced build waits for the cook")
	var built := DriveScene.current.track
	var same := _ground(rt) == _ground(built)
	rt.free()
	_check(same, "the cooked terrain gives the same ground")


func _ground(rt: RaceTrack) -> Array:
	var space := PhysicsServer3D.space_create()
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_add_shape(body, (rt.get_node("TerrainBody").get_child(0) as CollisionShape3D).shape.get_rid())
	PhysicsServer3D.body_set_space(body, space)
	var state := PhysicsServer3D.space_get_direct_state(space)
	var out := []
	for i in rt.points.size():
		var at := rt.points[i] + rt.tangents[i].cross(Vector3.UP) * float(i % 60 - 30)
		var hit := state.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP * 200.0, at + Vector3.DOWN * 200.0))
		out.append([hit.position, hit.normal, hit.face_index] if not hit.is_empty() else [])
	_check(out.count([]) < out.size() / 10, "the rays reach the ground")
	PhysicsServer3D.free_rid(body)
	PhysicsServer3D.free_rid(space)
	return out


func _enter(id: String) -> void:
	var old := DriveScene.current
	var playground := old.playground
	var shoved := playground.lineup[2]
	var row := playground.lineup.map(func(c: Car) -> Transform3D: return c.global_transform)
	var parts := playground.find_children("*", "", true, false).size()
	shoved.reset_to(Transform3D(Basis(), shoved.global_position + Vector3(9, 3, 4)))
	old.menu.set_value("mode", "race")
	old.menu.set_value("track", id)
	old.menu.start()
	while DriveScene.current == old or DriveScene.current == null:
		await process_frame
	var fresh := DriveScene.current
	_check(not fresh.race.in_race(), "the scene enters the tree before the race starts")
	_check(fresh.playground == playground and playground.get_parent() == fresh, "the playground moves to the new scene")
	await _wait(3)
	_check(fresh.race.in_race() and not fresh.menu.active, "the race starts")
	_check(not is_instance_valid(old), "the old scene is gone")
	_check(playground.find_children("*", "", true, false).size() == parts, "the playground is whole")
	_check(playground.cars_source.get_object() == fresh, "the parked cars watch the new scene's cars")
	# Let the row settle on its springs as it did in the first scene.
	for i in 120:
		await physics_frame
	var off := 0.0
	for k in row.size():
		off = maxf(off, playground.lineup[k].global_position.distance_to((row[k] as Transform3D).origin))
	_check(off < 0.05, "the parked cars are back in their row (%.3f m off)" % off)


## Picking another track mid-build drops the first with its terrain still cooking.
func _change_mind(id: String) -> void:
	var old := DriveScene.current
	old.menu.open("track")
	old.rebuild_for_track("circuit")
	while old._pacer == null:
		await process_frame
	var dropped := old._next_track
	_check(not dropped._cook.done, "the terrain is cooking when the pick changes")
	old.rebuild_for_track(id)
	_check(not is_instance_valid(dropped), "the first pick is dropped at once")
	while DriveScene.current == old or DriveScene.current == null:
		await process_frame
	_check(DriveScene.current.built_track_id() == id, "the second pick opens")


## Going back to the track already here drops the other one, even after the drive starts.
func _go_back(id: String, paced: bool) -> void:
	OS.set_environment("PHONE_RACER_PACED", "1" if paced else "")
	var old := DriveScene.current
	old.menu.set_value("mode", "free")
	old.menu.open("track")
	old.menu.set_value("track", "circuit")
	while old._next == null:
		await process_frame
	old.menu.set_value("track", id)
	_check(not old.menu.rebuild_pending(), "going back stops the build card (paced: %s)" % paced)
	old.menu.start()
	for i in 3600:
		if not is_instance_valid(old) or old._next == null:
			break
		await process_frame
	await _wait(5)
	_check(DriveScene.current == old and not old.menu.active, "the abandoned track doesn't interrupt the drive (paced: %s)" % paced)
	OS.set_environment("PHONE_RACER_PACED", "")


func _leave(id: String) -> void:
	var drive := DriveScene.current
	drive.rebuild_for_track("circuit" if drive.built_track_id() == id else id)
	while drive._pacer == null:
		await process_frame
	var cook: Dictionary = drive._next_track._cook
	drive.queue_free()
	await process_frame
	_check(cook.done, "leaving the game waits for the cook")
