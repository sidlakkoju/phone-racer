extends SceneTree
## Validate the triangle buffers for Metal without requiring an Apple GPU.

const Geometry := preload("res://scripts/rain/metal_geometry.gd")
const Cars := preload("res://scripts/rain/ray_cars.gd")

var failures := 0
var geometry := Geometry.new()


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failures += 1


func _validate(data: Array, label: String) -> Dictionary:
	if data.size() != 3:
		_check(false, label + " missing mesh")
		return {}
	var points: PackedVector3Array = data[0]
	var indices: PackedInt32Array = data[1]
	var kinds: PackedInt32Array = data[2]
	if kinds.is_empty() or indices.size() != 3 * kinds.size():
		_check(false, label + " missing triangle material")
		return {}
	print(label, " vertices ", points.size(), " triangles ", kinds.size())
	for point in points:
		if not point.is_finite():
			_check(false, label + " non-finite vertex")
			return {}
	var bounds := {}
	for i in kinds.size():
		var kind := kinds[i]
		for j in 3:
			var index := indices[3 * i + j]
			if index < 0 or index >= points.size():
				_check(false, label + " out-of-range triangle index")
				return {}
			var point := points[index]
			var box: AABB = bounds.get(kind, AABB(point, Vector3.ZERO))
			bounds[kind] = box.expand(point)
	return bounds


func _car(id: String) -> void:
	var car := Car.new()
	car.definition = CarCatalog.find(id)
	car.freeze = true
	car.transform = Transform3D(Basis(Vector3.UP, 1.8), Vector3(34, 2, 72))
	root.add_child(car)
	car.set_physics_process(false)
	for wheel in car.wheels:
		wheel.pivot.position.y += 0.1
		wheel.spinner.rotation.x = 1.1
		wheel.steered.rotation.y = 0.3
	var key := geometry.car_key(car)
	var data := geometry.car_mesh(car)
	var boxes := _validate(data, id)
	_check(boxes.size() == 6, id + " unexpected material count")
	for kind in [Cars.PAINT, Cars.TRIM, Cars.GLASS, Cars.TAIL, Cars.HEAD, Cars.METAL]:
		if not boxes.has(kind):
			_check(false, id + " missing material " + str(kind))
			continue
		var box: AABB = boxes[kind]
		_check(AABB(Vector3(-1.4, -0.7, -2.7), Vector3(2.8, 2, 5.4)).encloses(box), id + " mesh outside local frame")
		if kind == Cars.TAIL:
			_check(box.position.z > 1.5 and box.size.x > 1.0, id + " misplaced tail lamps")
		elif kind == Cars.HEAD:
			_check(box.end.z < -1.5, id + " misplaced headlights")
		elif kind == Cars.TRIM:
			_check(absf(box.position.y - car.visual_ground_offset()) < 0.01, id + " wheels must rest on the ground")
	car.free()

	var copy := Car.new()
	copy.definition = CarCatalog.find(id)
	copy.freeze = true
	root.add_child(copy)
	copy.set_paint(Color.BLUE)
	_check(geometry.car_key(copy) == key, id + " geometry must be shared across paints and cars")
	copy.free()


func _face(mesh: Mesh, name: String) -> Color:
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as StandardMaterial3D
		if mat != null and mat.resource_name == name:
			return mat.albedo_color.srgb_to_linear()
	return Color.TRANSPARENT


func _roadster_parts() -> void:
	var car := Car.new()
	car.definition = CarCatalog.find("roadster")
	car.freeze = true
	root.add_child(car)
	car.set_physics_process(false)
	var wheel := car.wheels[3]
	var desktop := Cars.new()
	var colors := {}
	var receive := func(_v, _i, color, kind, frame, _xf):
		if color == car.body_color.srgb_to_linear():
			colors.body = kind
		if frame == wheel.spinner and kind == Cars.METAL and color != Cars.COLORS[Cars.METAL]:
			colors.rim = color
		if frame == wheel.steered and kind == Cars.PAINT:
			colors.brake = color
	var stock_key := geometry.car_key(car)
	var stock := geometry.car_mesh(car)
	var previous := stock
	for style in ["open", "apex", "disc"]:
		car.set_rims(style)
		var key := geometry.car_key(car)
		var mesh := geometry.car_mesh(car)
		var bounds := _validate(mesh, "Roadster " + style)
		_check(bounds.size() == 6 and mesh[2].size() < 60000, style + " stays within the compact palette and triangle budget")
		_check(key != stock_key and mesh != previous and mesh != stock, style + " has its own wheel geometry")
		previous = mesh
		var face := _face(Car.Rims.active(wheel).mesh, "rim_face")
		for paint in ["blue", "yellow"]:
			car.set_roadster_calipers(paint)
			colors.clear()
			desktop.collect(car, receive)
			var coat: Color = Car.Brakes.COLORS[Car.Brakes.IDS.find(paint)]
			if style == "open":
				_check(not colors.has("rim") and mesh[2].size() < stock[2].size(), "Stock Open omits the white covers in reflections")
			else:
				_check(colors.get("rim") == face and face.a > 0.0, style + " rotating face reflects its finish")
			_check(colors.get("brake") == coat.srgb_to_linear(), paint + " caliper follows the steering frame")
			_check(geometry.car_key(car) == key, "Caliper colors share the Metal geometry")
	car.set_rims("stock")
	car.set_paint(car.definition.paint(0))
	colors.clear()
	desktop.collect(car, receive)
	_check(colors.get("body") == Cars.TRIM, "Ano White uses diffuse secondary rays")
	_check(colors.get("rim") == _face(Car.Rims.active(wheel).mesh, "rim_disc"), "Stock reflects the white covers")
	_check(geometry.car_key(car) == stock_key, "Restoring stock removes the fitted rim")
	car.set_paint(car.definition.paint(1))
	colors.clear()
	desktop.collect(car, receive)
	_check(colors.get("body") == Cars.PAINT, "Switching paint restores glossy secondary rays")
	car.free()


func _porsche_parts() -> void:
	var car := Car.new()
	car.definition = CarCatalog.find("gt3rs")
	car.freeze = true
	root.add_child(car)
	var desktop := Cars.new()
	var wheel := car.wheels[3]
	var colors := []
	var receive := func(_v, _i, color, kind, frame, _xf):
		if frame == wheel.spinner and kind == Cars.METAL:
			colors.append(color)
	var stock_key := geometry.car_key(car)
	var stock := geometry.car_mesh(car)
	for style in ["white", "black"]:
		car.set_rims(style)
		var mesh := geometry.car_mesh(car)
		var bounds := _validate(mesh, "GT3 RS " + style)
		_check(bounds.size() == 6 and mesh[2].size() < 60000, style + " stays within the compact palette and triangle budget")
		_check((geometry.car_key(car) == stock_key) == (style == "white") and (style == "white" or mesh != stock), style + " uses the correct Porsche geometry")
		colors.clear()
		desktop.collect(car, receive)
		var face := Car.Rims.WHITE.srgb_to_linear() if style == "white" else _face(Car.Rims.active(wheel).mesh, "rim_face")
		_check(face in colors, style + " reflects the fitted face")
	car.set_rims("stock")
	_check(geometry.car_key(car) == stock_key, "Graphite restores the stock Porsche geometry")
	car.free()


func _road() -> void:
	var track := RaceTrack.new()
	_check(geometry.road_mesh(track).is_empty(), "Track without surfaces should have no geometry")
	track.track_id = "circuit"
	root.add_child(track)
	track.surfaces.position.y += 4.0
	var data := geometry.road_mesh(track)
	var boxes := _validate(data, "Circuit")
	if boxes.is_empty():
		track.free()
		return
	_check(boxes.size() == 1 and boxes.has(Geometry.GROUND), "Road and pit should share the ground material")
	var triangles := 0
	for part in ["Road", "PitLane"]:
		var node := track.surfaces.get_node(part) as MeshInstance3D
		for i in node.mesh.get_surface_count():
			var a := node.mesh.surface_get_arrays(i)
			var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			for j in [0, indices.size() - 1]:
				var expected := node.global_transform * points[indices[j]]
				var actual: Vector3 = data[0][data[1][3 * triangles + j]]
				_check(actual.is_equal_approx(expected), part + " world-space triangle placement")
			triangles += indices.size() / 3
	_check(data[2].size() == triangles, "Every road and pit triangle should be present once")
	track.free()


func _camera() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1600, 760)
	root.add_child(viewport)
	var eye := Camera3D.new()
	viewport.add_child(eye)
	eye.position = Vector3(4.0, 1.5, 2.0)
	eye.look_at(Vector3(-2.0, 1.0, -3.0))
	for keep in [Camera3D.KEEP_HEIGHT, Camera3D.KEEP_WIDTH]:
		eye.keep_aspect = keep
		var frame := preload("res://scripts/rain/metal_rays.gd").camera_packet(eye, true)
		_check(frame.size() == 16 and frame[3] == 1.0, "Wet camera packet layout")
		var right := Vector3(frame[4], frame[5], frame[6])
		var up := Vector3(frame[8], frame[9], frame[10])
		var forward := Vector3(frame[12], frame[13], frame[14])
		for uv: Vector2 in [Vector2(0.07, 0.92), Vector2(0.85, 0.22), Vector2(0.5, 0.5)]:
			# Metal's top row corresponds to the top of the game viewport.
			var ray := (forward + right * (2.0 * uv.x - 1.0) + up * (1.0 - 2.0 * uv.y)).normalized()
			_check(ray.distance_to(eye.project_ray_normal(uv * Vector2(viewport.size))) < 0.0001, "Ray matches viewport projection")
	viewport.free()


func _run() -> void:
	for id in ["roadster", "gt3rs", "classic"]:
		_car(id)
	_roadster_parts()
	_porsche_parts()
	_road()
	_camera()
	print("Metal geometry failures ", failures)
	quit(1 if failures else 0)
