class_name CarHull
extends RefCounted

const SKIP_PREFIXES := ["wheel_", "disc_", "caliper_", "branding_wheel_", "thruster_", "skirt"]
const DIRECTIONS := 128
const BELT_HEIGHT := 0.9

static var _cache := {}

var _upper := PackedVector3Array()
var _floor := PackedVector3Array()
var _max_floor := BELT_HEIGHT - 0.1
var _last_y := INF
var _shape: ConvexPolygonShape3D


## All inputs to _prepare and _shape_at besides the model itself.
static func bake_key(def: CarDefinition, tuning: CarTuning) -> Array:
	return [def.model_offset, def.trim, tuning.body_width, tuning.wheelbase, def.approach_angle_deg, def.departure_angle_deg, floor_height(tuning) - tuning.ground_offset()]


static func shape_for(def: CarDefinition, tuning: CarTuning) -> ConvexPolygonShape3D:
	var scene := def.model_scene() if def != null else null
	if scene == null:
		return null
	var path := scene.resource_path if not scene.resource_path.is_empty() else str(scene.get_instance_id())
	var bake := def.baked_geometry()
	if bake != null and bake.get_meta("key") == bake_key(def, tuning):
		return bake.get_meta("shape")
	var key := [path, def.model_offset, def.trim, tuning.body_width, tuning.wheelbase, def.approach_angle_deg, def.departure_angle_deg]
	var floor_y := floor_height(tuning) - tuning.ground_offset()
	var hull: CarHull = _cache.get(key)
	if hull != null and hull._last_y == floor_y:
		return hull._shape
	# If the sloping floor reaches the belt, its corners no longer move as
	# a unit. Re-sample those unusual geometries at the requested height.
	if hull == null or maxf(floor_y, hull._last_y) > hull._max_floor:
		hull = CarHull.new()
		hull._prepare(scene, def, tuning, floor_y)
		_cache[key] = hull
	return hull._shape_at(floor_y)


static func floor_height(tuning: CarTuning) -> float:
	return tuning.body_center_y - tuning.body_height * 0.5


func _prepare(scene: PackedScene, def: CarDefinition, tuning: CarTuning, floor_y: float) -> void:
	var root := scene.instantiate() as Node3D
	CarModel.apply_trim(root, def.trim)
	var raw := PackedVector3Array()
	_collect(root, Transform3D(Basis.IDENTITY, def.model_offset), raw)
	root.free()
	if raw.size() < 4:
		return
	var half_width := tuning.body_width * 0.5
	var belt_y := maxf(BELT_HEIGHT, floor_y + 0.1)
	var axle := tuning.wheelbase * 0.5
	var approach := tan(deg_to_rad(def.approach_angle_deg))
	var departure := tan(deg_to_rad(def.departure_angle_deg))
	for p in raw:
		var x := clampf(p.x, -half_width, half_width)
		_upper.append(Vector3(x, maxf(p.y, belt_y), p.z))
		if p.y > belt_y:
			continue
		# Past an axle the floor rises at the approach (front, -z) or
		# departure (rear) angle, so the nose and tail clear a concave curve
		# the way the real car's bumpers do.
		var lift := maxf(-p.z - axle, 0.0) * approach + maxf(p.z - axle, 0.0) * departure
		_max_floor = minf(_max_floor, belt_y - lift)
		_floor.append(Vector3(x, minf(lift, belt_y - floor_y), p.z))
	# Translating the floor adds the same amount to every dot product in
	# a given direction, so only its original support points are needed.
	_upper = _support_points(_upper)
	_floor = _support_points(_floor)


func _shape_at(floor_y: float) -> ConvexPolygonShape3D:
	_last_y = floor_y
	var points := _upper.duplicate()
	for p in _floor:
		points.append(p + Vector3.UP * floor_y)
	# Other cars may still be using the previous shape.
	_shape = null
	var support := _support_points(points)
	if support.size() >= 4:
		_shape = ConvexPolygonShape3D.new()
		_shape.points = support
	return _shape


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


static func _support_points(points: PackedVector3Array, count := DIRECTIONS) -> PackedVector3Array:
	if points.is_empty():
		return points
	var picked := {}
	var golden := PI * (3.0 - sqrt(5.0))
	for i in count:
		var y := 1.0 - 2.0 * (float(i) + 0.5) / float(count)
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
