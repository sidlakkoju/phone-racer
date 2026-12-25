extends SceneTree

const TOLERANCE := 0.01


func _initialize() -> void:
	_go.call_deferred()


func _go() -> void:
	var track := RaceTrack.new()
	get_root().add_child(track)
	await physics_frame
	await physics_frame
	var space := track.get_world_3d().direct_space_state
	var worst := 0.0
	var misses := 0
	var count := 0
	for i in range(0, track.points.size(), 7):
		for off in [-6.0, -2.0, 0.0, 3.0, 7.5, 20.0]:
			var side: Vector3 = track.tangents[i].cross(Vector3.UP).normalized()
			var p: Vector3 = track.points[i] + side * off
			var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 5, 0), p - Vector3(0, 50, 0), Car.GROUND_LAYER)
			var hit := space.intersect_ray(q)
			count += 1
			if hit.is_empty():
				misses += 1
				continue
			var native_h := track.surface_height(p.x, p.z)
			worst = maxf(worst, absf(hit.position.y - native_h))
	print("PROBE rays %d misses %d worst |jolt - native| %.6f m  heights %.1f..%.1f" % [count, misses, worst, _min(track), _max(track)])
	var b := track.bounds
	var far_misses := 0
	var far_worst := 0.0
	var far_count := 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for k in 3000:
		var x := rng.randf_range(b.position.x - 150.0, b.end.x + 150.0)
		var z := rng.randf_range(b.position.y - 150.0, b.end.y + 150.0)
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 200, z), Vector3(x, -50, z), Car.GROUND_LAYER)
		var hit := space.intersect_ray(q)
		far_count += 1
		if hit.is_empty():
			far_misses += 1
			continue
		far_worst = maxf(far_worst, absf(hit.position.y - track.surface_height(x, z)))
	print("PROBE whole landscape: rays %d misses %d worst |jolt - native| %.6f m" % [far_count, far_misses, far_worst])
	var ok := misses + far_misses == 0 and maxf(worst, far_worst) < TOLERANCE
	print("RESULT %s" % ("ok" if ok else "the collision does not match the terrain"))
	quit(0 if ok else 1)


func _min(t: RaceTrack) -> float:
	var m := INF
	for p in t.points:
		m = minf(m, p.y)
	return m


func _max(t: RaceTrack) -> float:
	var m := -INF
	for p in t.points:
		m = maxf(m, p.y)
	return m
