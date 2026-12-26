class_name FrontierShore
extends Node3D
## Scanned rock where the land meets the water: boulders along the banks, blocks fallen from
## the cliffs, and the stacks standing in the sea, with surf round their feet.
## Everyone gets the same rocks in the same places, and a car can hit them. The desktop's
## upper tiers draw the full scans in tools/frontier/rocks. See art/env/scripts/shore_rocks.py.

const LITE_DIR := "res://env/shore"
const FULL_DIR := "res://tools/frontier/rocks"
const CELL := 48.0
const REACH_OUT := 560.0
const TILE := 96.0
const LITE_TILE := 600.0
## Metres from the middle of a sea rock's wash map to its edge, before scaling.
const REACH := {"stack_a": 1.373, "stack_b": 0.954, "stack_c": 1.188}
const TEXTURE := {"stack_b": "stack_a", "stack_c": "stack_a"}

class Rock:
	var kind: String
	var pose: Transform3D
	var luck: float

var rocks: Array[Rock] = []
var _frontier: Frontier
var _detailed := false
var _materials: Array[ShaderMaterial] = []
var _haze := 0.4
var _layer: Node3D
var _luck := RandomNumberGenerator.new()


func build(f: Frontier, area: Rect2, pacer: BuildPacer = null) -> void:
	name = "Shore"
	_frontier = f
	var span := area.grow(REACH_OUT)
	for j in ceili(span.size.y / CELL):
		for i in ceili(span.size.x / CELL):
			if pacer != null and pacer.due():
				await pacer.frame()
			var corner := span.position + Vector2(i, j) * CELL
			var mid := corner + Vector2.ONE * CELL * 0.5
			var d := f.native.distance(mid.x, mid.y)
			if d < 0.0 or d > REACH_OUT:
				continue
			var b := f.native.biomes(mid.x, mid.y)
			if b[Frontier.Biome.SEA_CLIFF] + b[Frontier.Biome.LAKE] > 0.4 and d < 260.0:
				_bank(corner, b)
	for j in ceili(span.size.y / 120.0):
		for i in ceili(span.size.x / 120.0):
			if pacer != null and pacer.due():
				await pacer.frame()
			_luck.seed = hash(Vector2i(j, i)) + Frontier.SEED
			_offshore(span.position + (Vector2(i, j) + Vector2(_luck.randf(), _luck.randf())) * 120.0)
	print_verbose("frontier: %d shore rocks" % rocks.size())
	await _solid(pacer)
	await _draw(pacer)


func apply_graphics() -> void:
	if Graphics.realistic() != _detailed:
		_draw(null)


func set_haze(haze: float) -> void:
	_haze = haze
	for m in _materials:
		m.set_shader_parameter("haze", haze)


## One square of the water's edge.
func _bank(corner: Vector2, b: PackedFloat32Array) -> void:
	# Seeded by place, so phones with their coarser land still get the same rocks.
	_luck.seed = hash(Vector2i(corner)) + Frontier.SEED
	const SIDE := 7
	var step := CELL / SIDE
	var points := PackedVector2Array()
	for k in SIDE * SIDE:
		var p := corner + (Vector2(k % SIDE, k / SIDE) + Vector2(_luck.randf(), _luck.randf())) * step
		points.append_array([p, p + Vector2(4, 0), p + Vector2(0, 4), p - Vector2(4, 0), p - Vector2(0, 4)])
	var h := _frontier.native.heights(points)
	var sea: float = b[Frontier.Biome.SEA_CLIFF]
	for i in SIDE * SIDE:
		var k := i * 5
		var above := h[k] - NativeFrontier.water_level()
		var slope := Vector2(h[k + 1] - h[k + 3], h[k + 2] - h[k + 4]) / 8.0
		_luck.seed = hash(Vector2i(points[k] * 8.0)) + Frontier.SEED
		var chance := _luck.randf()
		# Down to the lowest ground under it, so that nothing hangs in the air.
		var low := minf(h[k], (h[k + 1] + h[k + 2] + h[k + 3] + h[k + 4]) * 0.25)
		var at := Vector3(points[k].x, low, points[k].y)
		# Ribs of bare rock stand out of the headlands.
		if above > 2.0 and slope.length() > 0.5 and chance < 0.075 * sea:
			_add("stack_a" if chance < 0.04 * sea else "stack_c", at, _luck.randf_range(3.0, 7.5), slope * 0.3)
			continue
		if above < -3.4 or above > 4.2 or slope.length() > 0.9:
			continue
		if slope.length() > 0.42:
			# Blocks lie where they fell from a cliff.
			if above < 1.5 and chance < 0.5 * sea:
				_add("stack_a" if chance < 0.2 else "block", at, _luck.randf_range(1.6, 4.2) if chance < 0.2 else _luck.randf_range(1.0, 2.6), slope * 0.4)
		elif above > -0.9 and above < 1.3 and chance < lerpf(0.16, 0.42, sea):
			var kind := "shore_a" if chance < lerpf(0.08, 0.2, sea) else "shore_b"
			# Their long side follows the waterline.
			var turn := atan2(slope.x, slope.y) + (PI * 0.5 if kind == "shore_a" else 0.0) + _luck.randf_range(-0.35, 0.35) + (PI if _luck.randf() < 0.5 else 0.0)
			_add(kind, at - Vector3.UP * 0.3, _luck.randf_range(0.85, 1.35), slope, turn)
		elif chance < lerpf(0.06, 0.2, sea) * (1.0 - smoothstep(1.0, 4.2, above) * 0.8):
			_add("block", at, _luck.randf_range(0.35, 1.0) * (1.6 if above < 0.0 else 1.0), slope)
		elif chance > 0.55 and above > -0.4 and above < 3.4:
			_add("block", at, _luck.randf_range(0.1, 0.28), slope)


## A stack, with what has broken off it alongside.
func _offshore(p: Vector2) -> void:
	var d := _frontier.native.distance(p.x, p.y)
	if d < 100.0 or d > REACH_OUT - 60.0 or _luck.randf() > 0.2:
		return
	if _frontier.native.biomes(p.x, p.y)[Frontier.Biome.SEA_CLIFF] < 0.6:
		return
	var probes := PackedVector2Array([p])
	for k in 8:
		probes.append(p + Vector2.from_angle(k * TAU / 8.0) * 34.0)
	for h in _frontier.native.heights(probes):
		if h > NativeFrontier.water_level() - 4.0:
			return
	var luck := _luck.randf()
	var kind := "stack_b" if luck < 0.45 else ("stack_a" if luck < 0.72 else "stack_c")
	var size := _luck.randf_range(12.0, 24.0)
	_afloat(kind, p, size)
	var along := _luck.randf() * TAU
	var from := size * 1.25
	for k in _luck.randi_range(0, 3):
		var small := size * _luck.randf_range(0.12, 0.5)
		from += small * 1.1
		_afloat(["stack_a", "stack_b", "stack_c"][_luck.randi() % 3], p + Vector2.from_angle(along + _luck.randf_range(-0.35, 0.35)) * from, small)
		from += small * _luck.randf_range(1.1, 2.0)


func _afloat(kind: String, p: Vector2, size: float) -> void:
	var r := Rock.new()
	r.kind = kind
	r.luck = _luck.randf()
	var shape := Vector3(size * _luck.randf_range(0.85, 1.2), size * _luck.randf_range(1.0, 1.35), size)
	r.pose = Transform3D(Basis(Vector3.UP, _luck.randf() * TAU).scaled_local(shape), Vector3(p.x, NativeFrontier.water_level(), p.y))
	rocks.append(r)


func _add(kind: String, at: Vector3, size: float, slope: Vector2, turn := _luck.randf() * TAU) -> void:
	var r := Rock.new()
	r.kind = kind
	r.luck = _luck.randf()
	var up := Vector3(-slope.x, 1.0, -slope.y).normalized()
	var lie := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, turn)
	if kind == "block" or kind.begins_with("stack"):
		# Any way up, and sunk into the stones round it.
		lie = lie * Basis(Vector3.RIGHT, _luck.randf_range(-0.5, 0.5)) * Basis(Vector3.BACK, _luck.randf_range(-0.4, 0.4))
		at.y -= size * (0.22 if kind == "block" else 0.1)
	r.pose = Transform3D(lie.scaled_local(Vector3.ONE * size), at)
	rocks.append(r)


static func _mesh(dir: String, kind: String) -> Mesh:
	var scene: Node = load("%s/%s.glb" % [dir, kind]).instantiate()
	var found: Mesh = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
	scene.free()
	return found


func _tiles(kind: String, size: float) -> Dictionary:
	var out := {}
	for r in rocks:
		if r.kind == kind:
			var key := Vector2i((Vector2(r.pose.origin.x, r.pose.origin.z) / size).floor())
			if not out.has(key):
				out[key] = []
			out[key].append(r)
	return out


## Only as far out as a car can get before it is fetched.
func _solid(pacer: BuildPacer) -> void:
	var faces := {}
	var tiles := {}
	for r in rocks:
		var p := r.pose.origin
		if _frontier.native.distance(p.x, p.z) > _frontier.native.edge_at(p.x, p.z) + 30.0:
			continue
		if not faces.has(r.kind):
			faces[r.kind] = _mesh(LITE_DIR, r.kind + "_solid").get_faces()
		var key := Vector2i((Vector2(p.x, p.z) / 1024.0).floor())
		if not tiles.has(key):
			tiles[key] = PackedVector3Array()
		tiles[key].append_array(r.pose * (faces[r.kind] as PackedVector3Array))
	for key: Vector2i in tiles:
		_frontier._body("FrontierRocks %d %d" % [key.x, key.y], tiles[key], Car.WALL_LAYER, pacer != null)
		if pacer != null and pacer.due():
			await pacer.frame()


func _draw(pacer: BuildPacer) -> void:
	if _layer != null:
		_layer.queue_free()
	_materials.clear()
	_layer = Node3D.new()
	add_child(_layer)
	_detailed = Graphics.realistic()
	var light := Graphics.mobile() or Graphics.web()
	var dir := FULL_DIR if _detailed else LITE_DIR
	var noise := load(TrackSurfaces.LITE_DIR + "/noise.webp")
	for kind: String in ["stack_a", "stack_b", "stack_c", "shore_a", "shore_b", "block"]:
		var stone := ShaderMaterial.new()
		stone.shader = Graphics.shader("res://scripts/world/frontier_stone.gdshader", false, "FRONTIER_HD" if _detailed else "")
		stone.set_shader_parameter("noise_map", noise)
		stone.set_shader_parameter("rock_ar", load("%s/%s_ar.webp" % [dir, TEXTURE.get(kind, kind)]))
		if _detailed:
			stone.set_shader_parameter("rock_nr", load("%s/%s_nr.webp" % [dir, TEXTURE.get(kind, kind)]))
		var mesh := _mesh(dir, kind)
		var tiles := _tiles(kind, LITE_TILE if light else TILE)
		for key: Vector2i in tiles:
			var node := _batch(mesh, tiles[key], stone)
			var afloat: bool = REACH.has(kind)
			if light or afloat:
				node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if not afloat:
				node.visibility_range_end = 700.0 + (LITE_TILE if light else 0.0)
		if REACH.has(kind):
			_surf(kind, noise)
		if pacer != null and pacer.due():
			await pacer.frame()


func _batch(mesh: Mesh, group: Array, material: ShaderMaterial) -> MultiMeshInstance3D:
	if material not in _materials:
		_materials.append(material)
		material.set_shader_parameter("haze", _haze)
	var batch := FrontierScatter.batch_of(mesh, group.size())
	for i in group.size():
		var r: Rock = group[i]
		batch.set_instance_transform(i, r.pose)
		batch.set_instance_custom_data(i, Color(r.luck, r.pose.basis.y.length(), 0.0, 0.0))
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = material
	_layer.add_child(node)
	return node


## Foam washing in and out round everything that stands in the sea.
func _surf(kind: String, noise: Texture2D) -> void:
	var foam := ShaderMaterial.new()
	foam.shader = Graphics.shader("res://scripts/world/frontier_wash.gdshader")
	foam.set_shader_parameter("noise_map", noise)
	foam.set_shader_parameter("wash", load("%s/%s_wash.webp" % [LITE_DIR, kind]))
	foam.set_shader_parameter("reach", REACH[kind])
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE * 2.0 * REACH[kind]
	var group: Array = rocks.filter(func(r: Rock) -> bool:
		return r.kind == kind and is_equal_approx(r.pose.origin.y, NativeFrontier.water_level()))
	if group.is_empty():
		return
	var node := _batch(quad, group, foam)
	node.position.y = 0.05
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
