extends SceneTree

## The scanned rocks along the water (FrontierShore): resting on the ground or standing in
## the sea, clear of the open ground, and solid wherever a car can reach.
## PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path game --script res://tests/shore_test.gd

var failures := 0


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	var drive: DriveScene = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)
	_run.call_deferred(drive)


func _check(ok: bool, what: String) -> void:
	print("PASS  " if ok else "FAIL  ", what)
	failures += int(not ok)


func _run(drive: DriveScene) -> void:
	for i in 10:
		await physics_frame
	var land := drive.track.frontier.native
	var rocks := drive.track.frontier.shore.rocks
	var water := NativeFrontier.water_level()
	var space := drive.get_world_3d().direct_space_state
	var counts := {}
	var hanging := 0
	var near := 0
	var hollow := 0
	var tried := 0
	for r in rocks:
		counts[r.kind] = counts.get(r.kind, 0) + 1
		var p := r.pose.origin
		var ground := land.height(p.x, p.z)
		var d := land.distance(p.x, p.z)
		if p.y > maxf(ground, water) + 0.05:
			hanging += 1
		if d < 12.0:
			near += 1
		var tall := r.pose.basis.y.length()
		if tall < 0.8 or d > land.edge_at(p.x, p.z):
			continue
		tried += 1
		var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 60.0, p - Vector3.UP * 3.0, Car.WALL_LAYER)
		ray.hit_back_faces = true
		hollow += int(space.intersect_ray(ray).is_empty())
	print("%d rocks %s, %d in reach" % [rocks.size(), counts, tried])
	_check(counts.get("shore_a", 0) + counts.get("shore_b", 0) > 60, "boulders lie along the water")
	_check(counts.get("stack_a", 0) + counts.get("stack_b", 0) + counts.get("stack_c", 0) > 10, "stacks stand in the sea")
	_check(rocks.size() < 6000, "there are not too many")
	_check(hanging == 0, "none hangs in the air (%d)" % hanging)
	_check(near == 0, "none lies near the open ground (%d)" % near)
	_check(tried > 0 and hollow < tried * 0.03, "a car can't drive through them (%d of %d)" % [hollow, tried])
	print("shore_test: %d failures" % failures)
	quit(int(failures > 0))
