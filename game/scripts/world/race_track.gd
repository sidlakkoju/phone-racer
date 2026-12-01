class_name RaceTrack
extends Node3D

const CONTROL_POINTS := [
	Vector2(-200, 0), Vector2(150, 0), Vector2(230, -15), Vector2(260, -70),
	Vector2(255, -130), Vector2(215, -165), Vector2(150, -170), Vector2(120, -200),
	Vector2(135, -235), Vector2(110, -270), Vector2(40, -280), Vector2(-20, -255),
	Vector2(-60, -200), Vector2(-120, -190), Vector2(-170, -230), Vector2(-215, -240),
	Vector2(-245, -210), Vector2(-235, -170), Vector2(-200, -150), Vector2(-180, -110),
	Vector2(-230, -60), Vector2(-258, -24), Vector2(-250, -2),
]
const SAMPLE_SPACING := 2.0
const HALF_WIDTH := 6.5
const CURB_WIDTH := 1.4
const VERGE_WIDTH := 45.0
const CURB_CURVATURE := 1.0 / 90.0
const ROAD_GRIP := 1.0
const CURB_GRIP := 0.92
const GRASS_GRIP := 0.62
const START_SHIFT := 150.0
const CURB_EXTEND := 6
const ELEVATION_SEED := 7
const TERRAIN_STRIDE := 2
const ROAD_STRIP := 1.0
const FLIP_COLLISION := true

@export var origin_offset := Vector3(0, 0, 520)

var points := PackedVector3Array()
var tangents := PackedVector3Array()
var curvature := PackedFloat32Array()
var curbed := PackedByteArray()
var length := 0.0
var bounds := Rect2()
var bank := PackedFloat64Array()
var elevated := true
var native: NativeTrack


func _ready() -> void:
	_sample()
	native = NativeTrack.new()
	var cps := PackedVector2Array()
	for c: Vector2 in CONTROL_POINTS:
		cps.append(c)
	var count: int = native.build_elevated(cps, origin_offset, ELEVATION_SEED) if elevated else native.build(cps, origin_offset)
	if count != points.size():
		push_error("native track sampling differs from RaceTrack")
	bank.resize(points.size())
	bank.fill(0.0)
	if elevated:
		var heights := native.heights()
		bank = native.bank()
		for i in points.size():
			points[i].y = heights[i]
		_build_terrain()
	_build_meshes()


func surface_height(x: float, z: float) -> float:
	return native.height_at(x, z) if native != null else 0.0


func start_transform() -> Transform3D:
	var i := points.size() - 15
	var p := points[i]
	var basis := Basis.looking_at(tangents[i], Vector3.UP)
	return Transform3D(basis, p + Vector3(0, 0.7, 0))


func nearest(p: Vector3, hint: int) -> int:
	var n := points.size()
	var best := hint if hint >= 0 and hint < n else 0
	var best_d := _flat_dist2(points[best], p)
	if hint < 0 or best_d > 900.0:
		for i in range(0, n, 4):
			var d := _flat_dist2(points[i], p)
			if d < best_d:
				best_d = d
				best = i
	var improved := true
	while improved:
		improved = false
		for step in [-1, 1]:
			var j := wrapi(best + step, 0, n)
			var d := _flat_dist2(points[j], p)
			if d < best_d:
				best_d = d
				best = j
				improved = true
	return best


func lateral_offset(p: Vector3, index: int) -> float:
	var side := tangents[index].cross(Vector3.UP).normalized()
	return (p - points[index]).dot(side)


enum Surface { ROAD, CURB, GRASS }


func surface_kind(p: Vector3, index: int) -> Surface:
	var off := absf(lateral_offset(p, index))
	if off <= HALF_WIDTH:
		return Surface.ROAD
	if off <= HALF_WIDTH + CURB_WIDTH and curbed[index] == 1:
		return Surface.CURB
	if bounds.has_point(Vector2(p.x, p.z)):
		return Surface.GRASS
	return Surface.ROAD


func surface_grip(p: Vector3, index: int) -> float:
	var off := absf(lateral_offset(p, index))
	if off <= HALF_WIDTH:
		return ROAD_GRIP
	if off <= HALF_WIDTH + CURB_WIDTH and curbed[index] == 1:
		return CURB_GRIP
	if bounds.has_point(Vector2(p.x, p.z)):
		return GRASS_GRIP
	return ROAD_GRIP


func progress(index: int) -> float:
	return float(index) / float(points.size())


static func _flat_dist2(a: Vector3, b: Vector3) -> float:
	return (a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z)


func _sample() -> void:
	var cps: Array[Vector3] = []
	for c: Vector2 in CONTROL_POINTS:
		cps.append(Vector3(c.x, 0, c.y) + origin_offset)
	var dense := PackedVector3Array()
	var n := cps.size()
	for i in n:
		var p0 := cps[wrapi(i - 1, 0, n)]
		var p1 := cps[i]
		var p2 := cps[wrapi(i + 1, 0, n)]
		var p3 := cps[wrapi(i + 2, 0, n)]
		var steps := maxi(8, int(p1.distance_to(p2) / 0.5))
		for s in steps:
			dense.append(_catmull_rom(p0, p1, p2, p3, float(s) / steps))
	points.clear()
	points.append(dense[0])
	var acc := 0.0
	for i in range(1, dense.size()):
		acc += dense[i].distance_to(dense[i - 1])
		if acc >= SAMPLE_SPACING:
			points.append(dense[i])
			acc = 0.0
	var shift := 0
	var run := 0.0
	while run < START_SHIFT and shift < points.size() - 1:
		run += points[shift].distance_to(points[shift + 1])
		shift += 1
	var rotated := points.slice(shift)
	rotated.append_array(points.slice(0, shift))
	points = rotated
	var count := points.size()
	tangents.resize(count)
	curvature.resize(count)
	length = 0.0
	for i in count:
		var prev := points[wrapi(i - 1, 0, count)]
		var next := points[wrapi(i + 1, 0, count)]
		tangents[i] = (next - prev).normalized()
		length += points[i].distance_to(next)
	bounds = Rect2(Vector2(points[0].x, points[0].z), Vector2.ZERO)
	for p in points:
		bounds = bounds.expand(Vector2(p.x, p.z))
	bounds = bounds.grow(VERGE_WIDTH)
	for i in count:
		var a := tangents[wrapi(i - 2, 0, count)]
		var b := tangents[wrapi(i + 2, 0, count)]
		curvature[i] = a.signed_angle_to(b, Vector3.UP) / (SAMPLE_SPACING * 4.0)
	curbed.resize(count)
	for i in count:
		var near := 0
		for k in range(-CURB_EXTEND, CURB_EXTEND + 1):
			if absf(curvature[wrapi(i + k, 0, count)]) > CURB_CURVATURE:
				near = 1
				break
		curbed[i] = near


static func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _build_meshes() -> void:
	if not elevated:
		var grass := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = bounds.size
		plane.material = _mat(Color(0.25, 0.42, 0.2), 0.95)
		grass.mesh = plane
		grass.position = Vector3(bounds.get_center().x, 0.004, bounds.get_center().y)
		grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(grass)
	_add_ribbon(-HALF_WIDTH, HALF_WIDTH, 0.012, _mat(Color(0.17, 0.17, 0.19), 0.85), func(_i): return true)
	var line := _mat(Color(0.92, 0.92, 0.92), 0.6)
	_add_ribbon(-HALF_WIDTH + 0.35, -HALF_WIDTH + 0.6, 0.016, line, func(_i): return true)
	_add_ribbon(HALF_WIDTH - 0.6, HALF_WIDTH - 0.35, 0.016, line, func(_i): return true)
	var red := _mat(Color(0.82, 0.14, 0.12), 0.6)
	var white := _mat(Color(0.94, 0.94, 0.94), 0.6)
	for side in [-1.0, 1.0]:
		var inner: float = HALF_WIDTH if side > 0 else -HALF_WIDTH - CURB_WIDTH
		var outer: float = HALF_WIDTH + CURB_WIDTH if side > 0 else -HALF_WIDTH
		_add_ribbon(inner, outer, 0.016, red, func(i): return curbed[i] == 1 and (i / 2) % 2 == 0)
		_add_ribbon(inner, outer, 0.016, white, func(i): return curbed[i] == 1 and (i / 2) % 2 == 1)
	var checker := _mat(Color(0.95, 0.95, 0.95), 0.6)
	var start := points[0]
	var side := tangents[0].cross(Vector3.UP).normalized()
	var stripe := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(HALF_WIDTH * 2.0, 0.01, 1.2)
	box.material = checker
	stripe.mesh = box
	stripe.transform = Transform3D(Basis.looking_at(tangents[0], Vector3.UP), start + Vector3(0, 0.02, 0))
	add_child(stripe)
	var gantry_mat := _mat(Color(0.2, 0.22, 0.26), 0.5)
	for s in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var post_mesh := BoxMesh.new()
		post_mesh.size = Vector3(0.4, 5.0, 0.4)
		post_mesh.material = gantry_mat
		post.mesh = post_mesh
		post.position = start + side * (HALF_WIDTH + 2.5) * s + Vector3(0, 2.5, 0)
		add_child(post)
	var beam := MeshInstance3D.new()
	var beam_mesh := BoxMesh.new()
	beam_mesh.size = Vector3((HALF_WIDTH + 2.5) * 2.0, 0.6, 0.4)
	beam_mesh.material = gantry_mat
	beam.mesh = beam_mesh
	beam.transform = Transform3D(Basis.looking_at(tangents[0], Vector3.UP), start + Vector3(0, 5.0, 0))
	add_child(beam)


func _build_terrain() -> void:
	var data := native.terrain_mesh(TERRAIN_STRIDE)
	if data.size() < 4:
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data[0]
	arrays[Mesh.ARRAY_NORMAL] = data[1]
	arrays[Mesh.ARRAY_TEX_UV] = data[2]
	arrays[Mesh.ARRAY_INDEX] = data[3]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _mat(Color(0.25, 0.42, 0.2), 0.95))
	var terrain := MeshInstance3D.new()
	terrain.name = "Terrain"
	terrain.mesh = mesh
	terrain.position = Vector3(0, -0.02, 0)
	terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(terrain)
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = Car.GROUND_LAYER
	body.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(native.collision_faces(FLIP_COLLISION))
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	add_child(body)


func _mat(color: Color, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _add_ribbon(from_offset: float, to_offset: float, height: float, material: Material, include: Callable) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	var count := points.size()
	var strips := maxi(ceili((to_offset - from_offset) / ROAD_STRIP - 0.001), 1)
	var flat := PackedVector2Array()
	flat.resize(count * (strips + 1))
	for i in count:
		var si := tangents[i].cross(Vector3.UP).normalized()
		for m in strips + 1:
			var p := points[i] + si * lerpf(from_offset, to_offset, float(m) / strips)
			flat[i * (strips + 1) + m] = Vector2(p.x, p.z)
	var ys := native.heights_at(flat) if elevated else PackedFloat64Array()
	var row := func(i: int, m: int) -> Vector3:
		var k := i * (strips + 1) + m
		var y := (ys[k] if elevated else 0.0) + height
		return Vector3(flat[k].x, y, flat[k].y)
	var any := false
	for i in count:
		if not include.call(i):
			continue
		var j := wrapi(i + 1, 0, count)
		st.set_normal(Vector3.UP)
		for m in strips:
			var a: Vector3 = row.call(i, m)
			var b: Vector3 = row.call(i, m + 1)
			var c: Vector3 = row.call(j, m)
			var d: Vector3 = row.call(j, m + 1)
			st.add_vertex(a)
			st.add_vertex(b)
			st.add_vertex(c)
			st.add_vertex(b)
			st.add_vertex(d)
			st.add_vertex(c)
		any = true
	if not any:
		return
	var mesh := MeshInstance3D.new()
	mesh.mesh = st.commit()
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
