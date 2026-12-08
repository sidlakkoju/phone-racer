class_name CarHull
extends RefCounted

const SKIP_PREFIXES := ["wheel_", "disc_", "caliper_", "branding_wheel_", "thruster_", "skirt"]
const DIRECTIONS := 128
const BELT_HEIGHT := 0.9

static var _cache := {}


static func shape_for(def: CarDefinition, tuning: CarTuning) -> ConvexPolygonShape3D:
	if def == null or def.model_scene() == null:
		return null
	var key := "%s|%.3f|%.3f|%.3f|%.3f|%.1f|%.1f" % [def.model_scene().resource_path, tuning.body_width, floor_height(tuning), tuning.ground_offset(), tuning.wheelbase, def.approach_angle_deg, def.departure_angle_deg]
	if _cache.has(key):
		return _cache[key]
	var points := build_points(def.model_scene(), tuning, def.model_offset, def.trim, def.approach_angle_deg, def.departure_angle_deg)
	var shape: ConvexPolygonShape3D = null
	if points.size() >= 4:
		shape = ConvexPolygonShape3D.new()
		shape.points = points
	_cache[key] = shape
	return shape


static func floor_height(tuning: CarTuning) -> float:
	return tuning.body_center_y - tuning.body_height * 0.5


static func build_points(scene: PackedScene, tuning: CarTuning, offset := Vector3.ZERO, trim := "", approach_deg := 0.0, departure_deg := 0.0) -> PackedVector3Array:
	var root := scene.instantiate() as Node3D
	CarModel.apply_trim(root, trim)
	var raw := PackedVector3Array()
	_collect(root, Transform3D(Basis.IDENTITY, offset), raw)
	root.free()
	if raw.size() < 4:
		return PackedVector3Array()
	var half_width := tuning.body_width * 0.5
	var floor_y := floor_height(tuning) - tuning.ground_offset()
	var belt_y := maxf(BELT_HEIGHT, floor_y + 0.1)
	var shell := PackedVector3Array()
	var axle := tuning.wheelbase * 0.5
	var approach := tan(deg_to_rad(approach_deg))
	var departure := tan(deg_to_rad(departure_deg))
	for p in raw:
		# Past an axle the floor rises at the approach (front, -z) or
		# departure (rear) angle, so the nose and tail clear a concave curve
		# the way the real car's bumpers do.
		var lift := maxf(-p.z - axle, 0.0) * approach + maxf(p.z - axle, 0.0) * departure
		var floor_here := minf(floor_y + lift, belt_y)
		var q := Vector3(clampf(p.x, -half_width, half_width), maxf(p.y, floor_here), p.z)
		if q.y <= belt_y:
			shell.append(Vector3(q.x, floor_here, q.z))
			shell.append(Vector3(q.x, belt_y, q.z))
		else:
			shell.append(q)
	return _support_points(shell)


static func _collect(node: Node, parent: Transform3D, out: PackedVector3Array) -> void:
	for prefix: String in SKIP_PREFIXES:
		if String(node.name).begins_with(prefix):
			return
	if node is Node3D and not (node as Node3D).visible:
		return
	var xf := parent
	if node is Node3D:
		xf = parent * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var hull := (node as MeshInstance3D).mesh.create_convex_shape(true, false)
		if hull != null:
			for p in hull.points:
				out.append(xf * p)
	for child in node.get_children():
		_collect(child, xf, out)


static func _support_points(points: PackedVector3Array) -> PackedVector3Array:
	var picked := {}
	var golden := PI * (3.0 - sqrt(5.0))
	for i in DIRECTIONS:
		var y := 1.0 - 2.0 * (float(i) + 0.5) / float(DIRECTIONS)
		var r := sqrt(maxf(0.0, 1.0 - y * y))
		var d := Vector3(cos(golden * i) * r, y, sin(golden * i) * r)
		var best := 0
		var best_dot := -INF
		for k in points.size():
			var v := points[k].dot(d)
			if v > best_dot:
				best_dot = v
				best = k
		picked[best] = true
	var out := PackedVector3Array()
	for k: int in picked:
		out.append(points[k])
	return out
