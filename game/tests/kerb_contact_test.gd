extends SceneTree
## Compare visual contact against the actual strip vertices, including
## both kerb ends. No change to the suspension or tyre model is expected.

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failures += 1


func _run() -> void:
	var track := RaceTrack.new()
	track.track_id = "circuit"
	track.elevated = false
	track.prepare()
	var ground := track.surfaces
	# A folded strip may put another triangle above this vertex.
	# Raycast the rendered triangles on a test-only layer to see the top.
	var body := StaticBody3D.new()
	body.collision_layer = 1 << 16
	for tile: MeshInstance3D in ground.get_node("Curbs").get_children():
		var shape := CollisionShape3D.new()
		var triangles := tile.mesh.create_trimesh_shape()
		triangles.backface_collision = true
		shape.shape = triangles
		body.add_child(shape)
	root.add_child(body)
	await physics_frame
	await physics_frame
	var space := body.get_world_3d().direct_space_state
	var samples := 0
	var worst := 0.0
	for tile: MeshInstance3D in ground.get_node("Curbs").get_children():
		var arrays := tile.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var coords: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		for k in range(0, vertices.size(), 7):
			var p := vertices[k]
			if p.y < 0.003: # Vertical skirt or exact end of a taper.
				continue
			var i := posmod(roundi(coords[k].x), track.points.size())
			var height := ground.wheel_lift(p, i, Vector3.ZERO)
			# On the shared inner edge the road covers the low end caps.
			var top := maxf(p.y, TrackSurfaces.ROAD_LIFT) if uv[k].y < 0.01 else p.y
			if height > top + 0.001:
				var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p - Vector3.UP, body.collision_layer)
				var hit := space.intersect_ray(ray)
				if not hit.is_empty():
					top = maxf(top, hit.position.y)
			if absf(height - top) > 0.002:
				print("Mismatch ",coords[k]," ",top," ",height)
			worst = maxf(worst, absf(height - top))
			samples += 1
	print("Kerb samples ", samples, " max error ", worst * 1000.0, " mm")
	_check(samples > 1000 and worst < 0.002, "Wheel support does not follow the kerb mesh")
	var i := 380
	var side := track.tangents[i].cross(Vector3.UP).normalized()
	for sign_side: float in [-1.0, 1.0]:
		var p := track.points[i] + side * (sign_side * 6.46)
		_check(ground.wheel_lift(p, i, 0.14 * side) > TrackSurfaces.ROAD_LIFT, "Shoulder misses kerb")
		_check(is_zero_approx(ground.wheel_lift(p + side * (sign_side * 2.0), i, side * 0.14)), "Lift outside kerb")
	for id in ["roadster", "gt3rs", "classic"]:
		var car := Car.new()
		car.definition = CarCatalog.find(id)
		car.tuning = car.definition.factory_tuning.duplicate()
		car.freeze = true
		car.track = track
		root.add_child(car)
		car.set_physics_process(false)
		var w := car.wheels[3]
		var travel := car.tuning.static_compression(false)
		var p := track.points[i] + side * 7.2
		var hub := w.mount - Vector3.UP * (car.tuning.rest_length - travel)
		car.position = p + Vector3.UP * w.radius - hub
		w.grounded = true
		w.track_hint = i
		w.contact = p
		w.compression = travel
		car._update_wheel_visuals(0.0)
		var patch := w.pivot.global_position.y - w.radius
		_check(absf(patch - 0.036) < 0.001, id + " sinks into the crown")
		_check(w.contact == p and w.compression == travel, id + " changed physics")
		w.grounded = false
		car._update_wheel_visuals(0.0)
		_check(is_zero_approx(w.visual_lift), id + " keeps lift in the air")
		car.free()
	body.free()
	track.free()
	print("Kerb contact failures ", failures)
	quit(1 if failures else 0)
