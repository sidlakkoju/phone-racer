extends SceneTree
## The web's terrain collision in tiles (RaceTrack._add_collision_tiles) against the
## one shape native builds use: the tiles hold the same triangles in the same order,
## the scene's entry no longer builds them, and rays and shape casts meet the ground
## as before, over the tiles' seams too. Jolt stores a mesh's corners rounded to steps
## of its bounds / 2^21 (0.7 mm across the whole terrain), so a smaller tile rounds them
## finer and a hit can move by a fraction of a millimetre; that is all that may differ.
##
##   PHONE_RACER_PORT=0 godot --headless --path . --script res://tests/terrain_tiles_test.gd
##
## TRACE=<file> instead drives a car over the terrain (off the road, across the seams)
## and writes what its wheels and body did each tick; run it with and without
## PHONE_RACER_TERRAIN_TILES=1 and compare the two files (they should match).

const TILES_LAYER := 1 << 19

var failures := 0
var world: Node3D
var track: RaceTrack


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	world = Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	track = RaceTrack.new()
	world.add_child(track)
	get_root().add_child(world)
	if OS.get_environment("TRACE") != "":
		_trace.call_deferred(OS.get_environment("TRACE"))
	else:
		_compare.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _shapes(body: Node) -> Array[ConcavePolygonShape3D]:
	var out: Array[ConcavePolygonShape3D] = []
	for c in body.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is ConcavePolygonShape3D:
			out.append((c as CollisionShape3D).shape)
	return out


func _compare() -> void:
	await _frames(2)
	var single := track.get_node("TerrainBody") as StaticBody3D
	var faces := _shapes(single)[0].get_faces()
	if OS.get_environment("PHONE_RACER_TERRAIN_TILES") == "1":
		print("run without PHONE_RACER_TERRAIN_TILES for the comparison")
		quit(1)
		return
	# The tiles, built as the web's paced build does, then entered as its scene does.
	var tiled := StaticBody3D.new()
	tiled.collision_layer = TILES_LAYER
	tiled.collision_mask = 0
	var t := Time.get_ticks_usec()
	await track._add_collision_tiles(tiled, faces, null)
	var build_ms := (Time.get_ticks_usec() - t) / 1000.0
	t = Time.get_ticks_usec()
	world.add_child(tiled)
	var enter_ms := (Time.get_ticks_usec() - t) / 1000.0
	# The one shape entering the tree, as before (its own copy, so nothing is cached).
	var again := StaticBody3D.new()
	again.collision_layer = 1 << 20
	again.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var col := CollisionShape3D.new()
	col.shape = shape
	again.add_child(col)
	t = Time.get_ticks_usec()
	world.add_child(again)
	var single_ms := (Time.get_ticks_usec() - t) / 1000.0
	again.queue_free()
	var tiles := _shapes(tiled)
	print("%d faces in %d tiles: built in %.0f ms, entered in %.1f ms; one shape enters in %.0f ms" % [faces.size() / 3, tiles.size(), build_ms, enter_ms, single_ms])
	_check(enter_ms < single_ms * 0.1, "the tiles enter the tree without building (%.1f ms against %.0f ms)" % [enter_ms, single_ms])

	var joined := PackedVector3Array()
	for s in tiles:
		joined.append_array(s.get_faces())
	_check(joined == faces, "the tiles hold the same %d triangles in the same order" % (faces.size() / 3))
	await _frames(2)

	# Rays down onto the ground, at random and along every seam between tiles.
	var space := world.get_world_3d().direct_space_state
	var b := track.bounds
	var points: Array[Vector2] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 20000:
		points.append(Vector2(rng.randf_range(b.position.x, b.end.x), rng.randf_range(b.position.y, b.end.y)))
	var seams := 0
	for k in tiles.size() - 1:
		# The first triangle of the next tile: rays round its corners hit both tiles.
		var f := tiles[k + 1].get_faces()
		for v in 3:
			for dx in [-0.01, 0.0, 0.01]:
				for dz in [-0.01, 0.0, 0.01]:
					points.append(Vector2(f[v].x + dx, f[v].z + dz))
					seams += 1
	var differ := 0
	var hits := 0
	var worst := ""
	var max_d := 0.0
	var max_n := 0.0
	var edge := 0
	var random_edge := 0
	for i in points.size():
		var p := points[i]
		var a := _ray(space, p, Car.GROUND_LAYER)
		var c := _ray(space, p, TILES_LAYER)
		if a.is_empty() != c.is_empty():
			differ += 1
			continue
		if a.is_empty():
			continue
		hits += 1
		var d := (a.position as Vector3).distance_to(c.position)
		var n := (a.normal as Vector3).angle_to(c.normal)
		max_d = maxf(max_d, d)
		if d > 0.001:
			differ += 1
			if worst == "":
				worst = "%s: %s vs %s" % [p, a.position, c.position]
		# A ray within a rounding step of an edge can meet the triangle on either side.
		if n > deg_to_rad(0.1):
			edge += 1
			if i < 20000:
				random_edge += 1
		else:
			max_n = maxf(max_n, n)
	_check(differ == 0 and hits == points.size(), "%d rays (%d round seams) meet the tiles within 1 mm of where they meet the one shape (%d hits; at most %.3f mm apart%s)" % [points.size(), seams, hits, max_d * 1000.0, (", " + worst) if worst != "" else ""])
	_check(random_edge * 100 < 20000, "the ground's slope matches to %.4f degrees, but for rays on an edge, where the triangle on the other side can answer: %d of the 20000 random rays (%.2f%%), %d of the %d at the seams' corners" % [rad_to_deg(max_n), random_edge, random_edge / 200.0, edge - random_edge, seams])
	await _frames(1)

	# A car-sized box resting on the ground: where a cast down stops, and what the
	# contact reports, over the seams.
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 0.4, 4.4)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	differ = 0
	var tried := 0
	worst = ""
	max_d = 0.0
	for i in range(0, points.size(), 7):
		var p := points[i]
		var h := track.surface_height(p.x, p.y)
		q.transform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(p.x, h + 3.0, p.y))
		q.motion = Vector3(0, -6.0, 0)
		q.collision_mask = Car.GROUND_LAYER
		var a := space.cast_motion(q)
		q.collision_mask = TILES_LAYER
		var c := space.cast_motion(q)
		tried += 1
		var d := maxf(absf(a[0] - c[0]), absf(a[1] - c[1])) * 6.0
		max_d = maxf(max_d, d)
		if d > 0.002:
			differ += 1
			if worst == "":
				worst = "%s: %s vs %s" % [p, a, c]
	_check(differ == 0, "%d car-sized box casts stop within 2 mm of where they did (at most %.2f mm apart%s)" % [tried, max_d * 1000.0, (", " + worst) if worst != "" else ""])
	print("terrain_tiles_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _ray(space: PhysicsDirectSpaceState3D, p: Vector2, mask: int) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 400.0, p.y), Vector3(p.x, -400.0, p.y), mask)
	return space.intersect_ray(q)


## Drives a Roadster over the terrain from a few places, off the road and across the
## tiles' seams, and writes one line a tick: body position, rotation and velocity, and
## each wheel's compression, contact and normal.
func _trace(path: String) -> void:
	await _frames(2)
	var out := FileAccess.open(path, FileAccess.WRITE)
	var b := track.bounds
	var c := b.get_center()
	# [start (x, z), heading (deg), throttle, steer amplitude, steer period (s), seconds]
	var runs := [
		[Vector2(c.x - b.size.x * 0.3, b.position.y + 40.0), 0.0, 0.7, 0.15, 3.0, 14.0],
		[Vector2(c.x + b.size.x * 0.3, b.end.y - 40.0), 180.0, 0.8, 0.25, 4.0, 14.0],
		[Vector2(c.x, c.y), 45.0, 0.9, 0.0, 1.0, 12.0],
		[Vector2(c.x - b.size.x * 0.2, c.y + b.size.y * 0.2), 120.0, 0.6, 0.6, 100.0, 12.0],
		[Vector2(c.x + b.size.x * 0.25, c.y - b.size.y * 0.25), -30.0, 1.0, 0.35, 2.0, 12.0],
	]
	var def := CarCatalog.find("roadster")
	var tick := 0
	for r: Array in runs:
		var car := Car.new()
		car.definition = def
		car.tuning = def.load_tuning()
		car.track = track
		world.add_child(car)
		var at: Vector2 = r[0]
		var y := track.surface_height(at.x, at.y) + 0.7
		car.reset_to(Transform3D(Basis(Vector3.UP, deg_to_rad(r[1])), Vector3(at.x, y, at.y)))
		var n := int(float(r[5]) * Engine.physics_ticks_per_second)
		for i in n:
			var s := float(i) / Engine.physics_ticks_per_second
			car.input_throttle = r[2] if s > 0.5 else 0.0
			car.input_brake = 0.0
			car.input_steer = float(r[3]) * sin(TAU * s / float(r[4]))
			await physics_frame
			var line := PackedStringArray([str(tick), str(car.global_position), str(car.global_basis.get_euler()), str(car.linear_velocity), str(car.angular_velocity)])
			for w in car.wheels:
				line.append("%s %.9f %s %s" % [w.grounded, w.compression, w.contact, w.normal])
			out.store_line(" | ".join(line))
			tick += 1
		car.queue_free()
		await _frames(2)
	out.close()
	print("trace: %d ticks written to %s" % [tick, path])
	quit(0)
