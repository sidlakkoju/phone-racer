extends SceneTree

# Sweep the imported tyres against the actual body triangles, in model space
# so suspension and body pitch can change without a physics tick per sample.
const SHELL := 1 << 22
const CABIN := 1 << 23
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		failed = true
		push_error(what)


func _test(def: CarDefinition) -> void:
	var car := Car.new()
	car.definition = def
	car.tuning = def.factory_tuning.duplicate()
	car.freeze = true
	root.add_child(car)
	car.set_physics_process(false)
	var model := car.model()
	var shell := Node3D.new()
	root.add_child(shell)
	for mi: MeshInstance3D in model.scene.find_children("*", "MeshInstance3D", true, false):
		# The driven axle intentionally runs inside the hollow rear hub.
		if not mi.is_visible_in_tree() or mi.name == "drive_unit":
			continue
		var body := StaticBody3D.new()
		body.name = mi.name
		body.collision_layer = SHELL
		if mi.name == "interior":
			body.collision_layer |= CABIN
		body.collision_mask = 0
		body.transform = model.global_transform.affine_inverse() * mi.global_transform
		var shape := CollisionShape3D.new()
		shape.shape = mi.mesh.create_trimesh_shape()
		body.add_child(shape)
		shell.add_child(body)
	var tyres: Array[MeshInstance3D] = []
	var queries: Array[PhysicsShapeQueryParameters3D] = []
	for w in car.wheels:
		var tyre := w.spinner.find_child("wheel_*", true, false) as MeshInstance3D
		tyres.append(tyre)
		var q := PhysicsShapeQueryParameters3D.new()
		q.collision_mask = SHELL
		q.shape = tyre.mesh.create_convex_shape(true, false)
		q.shape.margin = 0.0
		queries.append(q)
	await physics_frame
	var space := car.get_world_3d().direct_space_state
	# The fallback Porsche used to have fabric extending down the windscreen.
	var ray := PhysicsRayQueryParameters3D.create(def.driver_eye, def.driver_eye + Vector3.FORWARD * 1.5, CABIN)
	_check(space.intersect_ray(ray).is_empty(), "interior obstructs the driver's view in " + def.model_path())
	for compression in [0.0, 0.05, 0.075, 0.1, 0.30]:
		for w in car.wheels:
			w.compression = compression
		for angle in range(-60, 61, 3):
			car.steer_angle = deg_to_rad(angle)
			car._update_wheel_visuals(0.0)
			for i in 4:
				var w := car.wheels[i]
				_check(is_equal_approx(w.compression, compression), "physics compression changed")
				if w.front:
					_check(is_equal_approx(w.steered.rotation.y, -car.steer_angle), "steering was limited")
				var q := queries[i]
				q.transform = model.global_transform.affine_inverse() * tyres[i].global_transform
				var hit := space.intersect_shape(q, 1)
				if not hit.is_empty():
					_check(false, "%s %s hits %s at %d degrees, %.3f m compression" % [def.model_path(), tyres[i].name, hit[0].collider.name, angle, compression])
					break
			if failed:
				break
		if failed:
			break
	for spring in [10000.0, 250000.0, def.factory_tuning.spring_front]:
		car.tuning.spring_front = spring
		car.set_parked_suspension(car.tuning)
		for w in car.wheels:
			var bottom := w.pivot.position.y - w.radius
			_check(absf(bottom - car.visual_ground_offset()) < 0.001, "parked tyre off the floor")
			var hub := model.to_local(w.pivot.global_position)
			var limit := model.bump.x if w.front else model.bump.y
			_check(hub.y - w.radius <= limit + 0.0001, "parked tyre above the bump stop")
		if spring == 10000.0:
			_check(model.rotation.x < 0.0, "soft front springs should lower the nose")
	shell.free()
	# Let the native suspension settle at minimum front stiffness on level
	# ground. The body should stop at the arch without lifting either tyre.
	car.tuning.spring_front = 10000.0
	car.tuning.max_steer_deg = 60.0
	car.apply_tuning()
	car.freeze = false
	car.set_physics_process(true)
	car.reset_to(Transform3D(Basis.IDENTITY, Vector3(0, 0.7, 1900)))
	for direction in [-1.0, 1.0]:
		car.input_steer = direction
		for tick in 360:
			await physics_frame
		_check(absf(rad_to_deg(car.steer_angle) - direction * 60.0) < 0.1, "full lock unavailable")
		var highest := -INF
		for w in car.wheels:
			var bottom := w.pivot.global_position.y - w.radius
			_check(w.grounded and absf(bottom) < 0.003, "tyre lost contact at minimum front stiffness")
			if w.front:
				highest = maxf(highest, model.to_local(w.pivot.global_position).y - w.radius)
		_check(absf(highest - model.bump.x) < 0.0001, "front bump stop missed")
	print("Checked ", def.model_path())
	car.free()


func _run() -> void:
	var ground := ProvingGround.new()
	ground.decorate = false
	root.add_child(ground)
	await _test(CarCatalog.find("roadster"))
	var gt := CarCatalog.find("gt3rs").duplicate() as CarDefinition
	await _test(gt)
	gt.detailed_model_path = ""
	await _test(gt)
	quit(int(failed))
