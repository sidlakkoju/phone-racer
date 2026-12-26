class_name CarPicker
extends RefCounted

# Finds which of a car's controls (CarActuators.CONTROLS) is under the cursor.
# Every visible mesh of the model gets a static body on its own collision layer,
# shaped like the mesh and riding on its node, so moving parts stay pickable as
# they open, and the body, wheels and cabin hide whatever is behind them. Only
# cars someone points at get these bodies, and only once.

const LAYER := 1 << 19
# The windscreen and other glass that isn't part of a control: it blocks clicks
# from outside the car, and is let through from the cockpit, where it hides.
const GLASS_LAYER := 1 << 20
const REACH := 400.0
# Which control a mesh belongs to, by the name of the mesh or of a node above it.
const OWNERS := [
	["aero_", "aero"],
	# The recess the wing stows into.
	["wing_well", "wing"],
	["wing_", "wing"],
	["bargeboard", "bargeboards"],
	# The bullet fairings on the bargeboards' faces.
	["thruster_fairing_f", "bargeboards"],
	["flap_front", "flap"],
	# The opening under the flap, seen when it is open.
	["body_front_duct", "flap"],
	["skirt_", "fans"],
	["fan_", "fans"],
	# The four-cell duct box in the tail the fans blow out of, and the
	# underfloor ramp that feeds them.
	["body_rear", "fans"],
	["body_under_duct", "fans"],
	["glass_headlights", "headlights"],
	["headlight", "headlights"],
	["light_head", "headlights"],
	["door_hinge_l", "door_l"],
	["door_hinge_r", "door_r"],
	["trunk", "trunk"],
	["copv_trunk", "trunk"],
]
# Meshes that pick their control but don't glow with it: fixed body around a
# moving part, and things seen through glass, which would tint the whole window.
const NO_GLOW := ["wing_well", "thruster_fairing_f", "body_front_duct", "body_rear", "body_under_duct", "door_card_", "copv_trunk", "headlight_bucket"]
# The mesh a control's label points at: the one of these nearest the camera.
const ANCHORS := {
	"aero": ["wing_flap"],
	"wing": ["wing_main"],
	"bargeboards": ["bargeboard_l", "bargeboard_r"],
	"flap": ["flap_front"],
	"fans": ["fan_2", "fan_3"],
	"headlights": ["headlight_cover_l", "headlight_cover_r"],
	"door_l": ["door_l"],
	"door_r": ["door_r"],
	"trunk": ["trunk"],
}

static var _shapes := {}

var car: Car
var model: CarModel
# Control id -> its meshes that glow when it is picked.
var meshes := {}
var _anchors := {}
var _bounds := AABB()
var _query := PhysicsRayQueryParameters3D.new()


## Desktop launch has the imported meshes before it has any cars. Prepare their
## shared shapes while the track builds. Only _build attaches bodies, since it
## knows the current trim, visible parts and wheels of that particular car.
static func prepare_shapes() -> Array[Shape3D]:
	var shapes: Array[Shape3D] = []
	var pacer := BuildPacer.new()
	for index in CarCatalog.LINEUP:
		var def := CarCatalog.get_car(index)
		var scene := def.model_scene()
		if scene == null:
			continue
		var baked := _baked_shapes(def)
		var parts := _model_meshes(scene)
		if def.id == "roadster":
			parts.append_array(Car.Brakes.load_meshes())
		for mesh in parts:
			if _shapes.has(mesh.get_instance_id()):
				continue
			var shape := _shape(mesh, baked)
			if shape != null:
				# In debug builds the first CollisionShape3D applies its debug
				# colour to the resource. That resends the faces to Jolt and
				# invalidates an earlier cook. Do it before handing off.
				if OS.is_debug_build():
					var node := CollisionShape3D.new()
					node.shape = shape
					node.free()
				shapes.append(shape)
			# Pace the reads here. On a worker, each surface would have
			# to wait for the renderer to service its request.
			if pacer.due():
				await pacer.frame()
	return shapes


## Read the imported meshes without instantiating another copy of the car.
static func _model_meshes(scene: PackedScene) -> Array[Mesh]:
	var out: Array[Mesh] = []
	var state := scene.get_state()
	for i in state.get_node_count():
		if state.get_node_type(i) != &"MeshInstance3D":
			continue
		for j in state.get_node_property_count(i):
			if state.get_node_property_name(i, j) == &"mesh":
				var mesh := state.get_node_property_value(i, j) as Mesh
				if mesh != null:
					out.append(mesh)
				break
	return out


static func for_car(c: Car) -> CarPicker:
	if c == null or not is_instance_valid(c) or c.model() == null:
		return null
	var m := c.model()
	if m.has_meta("picker"):
		return m.get_meta("picker")
	var p := CarPicker.new()
	p._build(c, m)
	m.set_meta("picker", p)
	return p


static func owner_of(n: Node, root: Node) -> String:
	while n != null and n != root:
		var name := String(n.name)
		for o: Array in OWNERS:
			if name.begins_with(o[0]):
				return o[1]
		n = n.get_parent()
	return ""


func _build(c: Car, m: CarModel) -> void:
	car = c
	model = m
	var offered := m.actuators.controls()
	var shapes := _baked_shapes(c.definition)
	var to_car := c.global_transform.affine_inverse()
	# The wheels hang from the car's visual root rather than the model's scene.
	var root := m.get_parent()
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		# Neither the ground quads nor the solid shadow casters are car parts.
		# A pick body would keep blocking clicks even when the cockpit hides them.
		if mi is CarContactShadow or mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			continue
		var id := owner_of(mi, root)
		if id == "wing" and "aero" in offered:
			id = "aero"
		if id != "" and not id in offered:
			id = ""
		var glass := id == "" and String(mi.name).begins_with("glass")
		var body := StaticBody3D.new()
		body.name = "Pick"
		body.collision_layer = GLASS_LAYER if glass else LAYER
		body.collision_mask = 0
		body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		# The menu's turntable car doesn't process, and a disabled body leaves the world.
		body.process_mode = Node.PROCESS_MODE_ALWAYS
		body.set_meta("control", id)
		body.set_meta("picker", self)
		var shape := CollisionShape3D.new()
		shape.shape = _shape(mi.mesh, shapes)
		body.add_child(shape)
		mi.add_child(body)
		var box := (to_car * mi.global_transform) * mi.get_aabb()
		_bounds = box if _bounds.size == Vector3.ZERO else _bounds.merge(box)
		if id != "":
			if not meshes.has(id):
				meshes[id] = []
			if not CarModel._named(String(mi.name), NO_GLOW):
				meshes[id].append(mi)
			for anchor: String in ANCHORS.get(id, []):
				if String(mi.name) == anchor:
					if not _anchors.has(id):
						_anchors[id] = []
					_anchors[id].append(mi)
	# Only faces the renderer draws: a back face is invisible, so it mustn't take a click.
	_query.hit_back_faces = false


## Parts can change while the garage picker is already attached.
static func refresh_mesh(previous: MeshInstance3D, node: MeshInstance3D, def: CarDefinition) -> void:
	var body := previous.get_node_or_null("Pick") as StaticBody3D
	if body != null:
		if previous != node:
			body.reparent(node, false)
		var shape := body.get_child(0) as CollisionShape3D
		shape.shape = _shape(node.mesh, _baked_shapes(def))


static func _baked_shapes(def: CarDefinition) -> Dictionary:
	var bake := def.baked_geometry() if def != null else null
	return bake.get_meta("pick_shapes", {}) if bake != null else {}


static func _shape(mesh: Mesh, shapes: Dictionary) -> Shape3D:
	var key := mesh.get_instance_id()
	if not _shapes.has(key):
		# iOS exports the exact triangles of each imported mesh. Runtime
		# meshes without a resource path still build their own pick shape.
		var baked: Shape3D = mesh.get_meta("pick_shape") if mesh.has_meta("pick_shape") else shapes.get(mesh.resource_path)
		_shapes[key] = baked if baked != null else _trimesh(mesh)
	return _shapes[key]


## create_trimesh_shape() also builds and keeps a TriangleMesh acceleration
## tree on the render mesh. Picking only queries Jolt's tree. Expand the
## desktop cars' indexed triangles once, with the same vertex snapping as
## Godot 4.8's TriangleMesh.create (checked against Mesh.get_faces in the boot test).
static func _trimesh(mesh: Mesh) -> ConcavePolygonShape3D:
	var imported := mesh as ArrayMesh
	if imported == null or not OS.has_feature("pc"):
		return mesh.create_trimesh_shape()
	var faces := PackedVector3Array()
	for surface in imported.get_surface_count():
		if imported.surface_get_primitive_type(surface) != Mesh.PRIMITIVE_TRIANGLES:
			return mesh.create_trimesh_shape()
		var arrays := imported.surface_get_arrays(surface)
		if arrays.is_empty() or arrays[Mesh.ARRAY_VERTEX] == null or arrays[Mesh.ARRAY_INDEX] == null:
			return mesh.create_trimesh_shape()
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in vertices.size():
			vertices[i] = vertices[i].snappedf(0.0001)
		var offset := faces.size()
		faces.resize(offset + indices.size())
		for i in indices.size():
			faces[offset + i] = vertices[indices[i]]
	if faces.is_empty():
		return null
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	return shape


func controls() -> Array:
	var out := []
	for id in model.actuators.controls():
		if meshes.has(id):
			out.append(id)
	return out


## The pick under a screen point with where it landed: {"picker", "control", "mesh",
## "local"} (the point in the mesh's own frame, so it rides on a moving part),
## or {} on a miss. The control is "" for a part of the car that has none.
func pick_hit(camera: Camera3D, at: Vector2, others: Array = []) -> Dictionary:
	var hit := _ray(camera.project_ray_origin(at), camera.project_ray_normal(at) * REACH, others)
	if hit.is_empty():
		return {}
	var mesh := (hit["collider"] as Node).get_parent() as Node3D
	return {
		"picker": hit["collider"].get_meta("picker"),
		"control": String(hit["collider"].get_meta("control", "")),
		"mesh": mesh,
		"local": mesh.to_local(hit["position"]),
	}


## Whether nothing of this car stands between the camera and a control's label
## point; a hit just short of it, on the part itself, counts as clear.
func clear_view(camera: Camera3D, id: String, point: Vector3) -> bool:
	var from := camera.global_position
	var hit := _ray(from, (point - from) * 1.02)
	return hit.is_empty() or hit["collider"].get_meta("control", "") == id or from.distance_to(hit["position"]) > from.distance_to(point) - 0.05


func _ray(from: Vector3, along: Vector3, others: Array = []) -> Dictionary:
	if not is_instance_valid(car) or not car.is_inside_tree():
		return {}
	var inside := _bounds.grow(-0.05).has_point(car.global_transform.affine_inverse() * from)
	_query.collision_mask = LAYER if inside else LAYER | GLASS_LAYER
	_query.from = from
	_query.to = from + along
	var space := car.get_world_3d().direct_space_state
	var hit := space.intersect_ray(_query)
	# All pick bodies share the same layers. Only build missing ones along
	# the ray up to its first hit, then let the nearest triangle win.
	var end: Vector3 = hit.get("position", _query.to)
	var added := false
	for c: Car in others:
		if c == car or not c.is_visible_in_tree() or c.model() == null or c.model().has_meta("picker"):
			continue
		var nearest := Geometry3D.get_closest_point_to_segment(c.global_position, from, end)
		# Include raised wings and fully open doors outside the collision hull.
		if nearest.distance_squared_to(c.global_position) <= 4.0 * 4.0:
			for_car(c)
			added = true
	if added:
		hit = space.intersect_ray(_query)
	if hit.is_empty():
		return {}
	var source: CarPicker = hit["collider"].get_meta("picker")
	return hit if source == self or (source.car in others and source.car.is_visible_in_tree()) else {}


## The point a control's label points at, on the side facing the camera.
func anchor(id: String, camera: Camera3D) -> Vector3:
	var list: Array = _anchors.get(id, meshes.get(id, []))
	var best := Vector3.ZERO
	var best_d := INF
	for mi: MeshInstance3D in list:
		var p := mi.global_transform * mi.get_aabb().get_center()
		var d := p.distance_squared_to(camera.global_position)
		if d < best_d:
			best_d = d
			best = p
	return best


## Where a control's parts are on screen now, opened or not.
func part_rect(id: String, camera: Camera3D) -> Rect2:
	var corners := PackedVector3Array()
	for mi: MeshInstance3D in meshes.get(id, []):
		for i in 8:
			corners.append(mi.global_transform * mi.get_aabb().get_endpoint(i))
	return _outline(corners, camera)


## The car's outline on screen, for placing labels above and below it.
func screen_rect(camera: Camera3D) -> Rect2:
	var corners := PackedVector3Array()
	for i in 8:
		corners.append(car.global_transform * _bounds.get_endpoint(i))
	return _outline(corners, camera)


static func _outline(corners: PackedVector3Array, camera: Camera3D) -> Rect2:
	var r := Rect2()
	var first := true
	for p in corners:
		if camera.is_position_behind(p):
			continue
		var s := camera.unproject_position(p)
		r = Rect2(s, Vector2.ZERO) if first else r.expand(s)
		first = false
	return r
