extends RefCounted

# The web build's car shadow (Graphics.WEB_SHADOWS "car_shadow_stand_in"). The
# model's own meshes made a poor shadow there: its glass and its underbody and
# sill skirts are kept out of the shadow on purpose (CarModel._setup_visibility),
# which left lit holes where the glasshouse is and a lit line under the sill,
# and spokes, fins and vents made a ragged edge. Instead a closed, solid stand-in
# of the body and a plain cylinder per wheel cast the shadow, and none of the
# model's meshes do. The body's stand-in is a row of convex pieces made from all
# the body's vertices, glass and skirts included: SLICES of them lengthways, each
# split at the belt line, so it follows the waist between the wheel arches and
# the glasshouse's tumblehome closely enough not to shade the body's own panels.
# It rides with the body, so it rolls and pitches with it, and the cylinders
# follow each wheel's suspension and steering. In the cockpit the model casts its
# own shadow again, so the cabin isn't darkened by a stand-in around the camera.
# The rear wing isn't part of it: a thin solid plate, it casts its own shadow,
# which moves as the active aero raises it and leaves the deck under it lit.
# The classic car is built from closed boxes and casts a solid shadow already.

const WHEEL_SIDES := 16
## Parts that keep casting their own shadow and stay out of the stand-in.
const OWN_SHADOW := ["wing_"]
## Lengthways pieces; each is split again at the belt line.
const SLICES := 8
## How far neighbouring pieces reach into each other, in metres, so they close.
const OVERLAP := 0.06
## How far each piece sits inside the body across and from the top, in metres,
## so panels lying on a piece's face don't shade themselves in a speckle.
const INSET := Vector2(0.04, 0.04)
## At most about this many of the body's vertices are sorted into pieces (an
## even share of a dense model's is plenty for a shadow, and quicker to build).
const SAMPLES := 30000
## Each piece keeps the corners that reach furthest in this many directions,
## so the stand-in stays a few thousand triangles.
const DIRECTIONS := 64

static var _meshes := {}

var _parts: Array[GeometryInstance3D] = []
var _model_casters: Array[GeometryInstance3D] = []
var _model_modes: Array[int] = []


static func enabled() -> bool:
	return Graphics.settings.get("car_shadow_stand_in", false)


## Adds the stand-in to a built model; false if its body has no vertices.
func setup(model: CarModel, def: CarDefinition, wheels: Array) -> bool:
	var key := "%s|%s|%s" % [def.model_scene().resource_path, def.trim, def.model_offset]
	if not _meshes.has(key):
		var bake := def.baked_geometry()
		_meshes[key] = bake.get_meta("shadow") if bake != null else body_mesh(body_points(model))
	var mesh: ArrayMesh = _meshes[key]
	if mesh == null:
		return false
	var casters: Array[GeometryInstance3D] = []
	for n in model.scene.find_children("*", "GeometryInstance3D", true, false):
		if not _own_shadow(n, model):
			casters.append(n)
	for w in wheels:
		for n in (w.steered as Node3D).find_children("*", "GeometryInstance3D", true, false):
			casters.append(n)
	var material: Material = model.paint_material if model.paint_material != null else StandardMaterial3D.new()
	var body := MeshInstance3D.new()
	body.name = "ShadowHull"
	body.mesh = mesh
	body.material_override = material
	model.add_child(body)
	_parts.append(body)
	for w in wheels:
		var tyre := MeshInstance3D.new()
		tyre.name = "ShadowWheel"
		var c := CylinderMesh.new()
		c.top_radius = w.radius
		c.bottom_radius = w.radius
		c.height = w.width
		c.radial_segments = WHEEL_SIDES
		c.rings = 1
		tyre.mesh = c
		tyre.material_override = material
		tyre.rotation.z = PI / 2
		(w.steered as Node3D).add_child(tyre)
		_parts.append(tyre)
	_model_casters = casters
	for g in casters:
		_model_modes.append(g.cast_shadow)
	set_interior(false)
	return true


## In the cockpit the model casts its own shadow and the stand-in doesn't.
func set_interior(on: bool) -> void:
	for p in _parts:
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if on else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		p.visible = not on
	for i in _model_casters.size():
		var g := _model_casters[i]
		if is_instance_valid(g):
			if on:
				g.cast_shadow = _model_modes[i] as GeometryInstance3D.ShadowCastingSetting
			else:
				_model_modes[i] = g.cast_shadow
				g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Every vertex of the model's visible body meshes (its wheels are elsewhere by
## now), in the model's frame.
static func body_points(model: CarModel) -> PackedVector3Array:
	var out := PackedVector3Array()
	for n in model.scene.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or String(mi.name).begins_with("thruster_") or _own_shadow(mi, model):
			continue
		var xf := Transform3D.IDENTITY
		var shown := true
		var at: Node = mi
		while at != model and at is Node3D:
			shown = shown and (at as Node3D).visible
			xf = (at as Node3D).transform * xf
			at = at.get_parent()
		if not shown:
			continue
		for s in mi.mesh.get_surface_count():
			out.append_array(xf * (mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array))
	return out


## Whether a node is one of the OWN_SHADOW parts or inside one.
static func _own_shadow(node: Node, model: CarModel) -> bool:
	var at := node
	while at != null and at != model:
		for prefix: String in OWN_SHADOW:
			if String(at.name).begins_with(prefix):
				return true
		at = at.get_parent()
	return false


## The stand-in for a body's points: its convex pieces in one mesh, or null.
static func body_mesh(points: PackedVector3Array) -> ArrayMesh:
	if points.size() < 4:
		return null
	var box := AABB(points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	var belt := clampf(CarHull.BELT_HEIGHT, box.position.y + 0.1, box.end.y - 0.1)
	var step := box.size.z / SLICES
	var buckets: Array[PackedVector3Array] = []
	buckets.resize(SLICES * 2)
	var stride := maxi(1, ceili(points.size() / float(SAMPLES)))
	for i in range(0, points.size(), stride):
		var p := points[i]
		var t := (p.z - box.position.z) / step
		var first := clampi(floori(t - OVERLAP / step), 0, SLICES - 1)
		var last := clampi(floori(t + OVERLAP / step), 0, SLICES - 1)
		for k in range(first, last + 1):
			if p.y <= belt + OVERLAP:
				buckets[k * 2].append(p)
			if p.y >= belt - OVERLAP:
				buckets[k * 2 + 1].append(p)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	for bucket in buckets:
		var piece := _inset(_hull_points(bucket))
		for f in convex_hull(piece):
			var a := piece[f.x]
			var b := piece[f.y]
			var c := piece[f.z]
			st.set_normal((b - a).cross(c - a).normalized())
			# Godot draws clockwise triangles as front faces.
			st.add_vertex(a)
			st.add_vertex(c)
			st.add_vertex(b)
			any = true
	return st.commit() if any else null


## The corners of the points' convex hull (found in the engine, as there can be
## tens of thousands of points), down to the ones furthest out in DIRECTIONS.
static func _hull_points(points: PackedVector3Array) -> PackedVector3Array:
	if points.size() < 4:
		return PackedVector3Array()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var cloud := ArrayMesh.new()
	cloud.add_surface_from_arrays(Mesh.PRIMITIVE_POINTS, arrays)
	var shape := cloud.create_convex_shape(true, false)
	if shape == null:
		return PackedVector3Array()
	var corners := shape.points
	if corners.size() <= DIRECTIONS:
		return corners
	var picked := {}
	var golden := PI * (3.0 - sqrt(5.0))
	for i in DIRECTIONS:
		var y := 1.0 - 2.0 * (float(i) + 0.5) / float(DIRECTIONS)
		var r := sqrt(maxf(0.0, 1.0 - y * y))
		var d := Vector3(cos(golden * i) * r, y, sin(golden * i) * r)
		var best := 0
		var best_dot := -INF
		for k in corners.size():
			var v := corners[k].dot(d)
			if v > best_dot:
				best_dot = v
				best = k
		picked[best] = true
	var out := PackedVector3Array()
	for k: int in picked:
		out.append(corners[k])
	return out


## The points drawn INSET in from the sides and the top of their bounds.
static func _inset(points: PackedVector3Array) -> PackedVector3Array:
	if points.is_empty():
		return points
	var box := AABB(points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	var mid := box.get_center().x
	var across := 1.0 - 2.0 * INSET.x / maxf(box.size.x, 4.0 * INSET.x)
	var up := 1.0 - INSET.y / maxf(box.size.y, 2.0 * INSET.y)
	var out := PackedVector3Array()
	for p in points:
		out.append(Vector3(mid + (p.x - mid) * across, box.position.y + (p.y - box.position.y) * up, p.z))
	return out


## The faces of the points' convex hull, each wound counter-clockwise seen from
## outside (incremental hull; the points are the hull's ~100 support points).
static func convex_hull(points: PackedVector3Array) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var n := points.size()
	if n < 4:
		return out
	var size := 0.0
	for p in points:
		size = maxf(size, p.length())
	var eps := maxf(size, 1.0) * 1e-6
	# A first tetrahedron from the extreme points.
	var i0 := 0
	var i1 := 0
	for i in n:
		if points[i].x < points[i0].x:
			i0 = i
		if points[i].x > points[i1].x:
			i1 = i
	var i2 := -1
	var best := eps
	for i in n:
		var d := (points[i1] - points[i0]).cross(points[i] - points[i0]).length()
		if d > best:
			best = d
			i2 = i
	if i2 < 0:
		return out
	var normal := (points[i1] - points[i0]).cross(points[i2] - points[i0])
	var i3 := -1
	best = eps
	for i in n:
		var d := absf(normal.dot(points[i] - points[i0]))
		if d > best:
			best = d
			i3 = i
	if i3 < 0:
		return out
	var faces: Array[Vector3i] = []
	var tet := [i0, i1, i2, i3]
	for k in 4:
		var f := Vector3i(tet[k], tet[(k + 1) % 4], tet[(k + 2) % 4])
		var a := points[f.x]
		if (points[f.y] - a).cross(points[f.z] - a).dot(points[tet[(k + 3) % 4]] - a) > 0.0:
			f = Vector3i(f.x, f.z, f.y)
		faces.append(f)
	for i in n:
		if i in [i0, i1, i2, i3]:
			continue
		var p := points[i]
		var kept: Array[Vector3i] = []
		var edges := {}
		for f in faces:
			var a := points[f.x]
			var fn := (points[f.y] - a).cross(points[f.z] - a)
			if fn.dot(p - a) > eps * fn.length():
				edges[Vector2i(f.x, f.y)] = true
				edges[Vector2i(f.y, f.z)] = true
				edges[Vector2i(f.z, f.x)] = true
			else:
				kept.append(f)
		if edges.is_empty():
			continue
		for e: Vector2i in edges:
			if not edges.has(Vector2i(e.y, e.x)):
				kept.append(Vector3i(e.x, e.y, i))
		faces = kept
	return faces
