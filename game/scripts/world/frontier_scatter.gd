class_name FrontierScatter
extends RefCounted
## Trees and boulders on the Frontier's land, just beyond the edge a car can reach. Seeded, and
## static: one MultiMesh for each occupied tile and nothing to do per frame. The desktop's
## upper tiers grow the front rows from the circuit's 3D trees (tools/frontier/woods.gd).

const TILE := 400.0
## Phones and the web pay more for a draw call than for the trees behind the camera.
const LITE_TILE := 2500.0
const CELL := 64.0
## How far out from the drivable ground trees are planted. The land's shader paints woods beyond.
const REACH := 900.0
const MAX_TREES := 15000
const LITE_TREES := 5200
const MAX_ROCKS := 2600
const LITE_ROCKS := 420
## Low scrub on the open ground, where a car can brush through it.
const MAX_SCRUB := 2600
const LITE_SCRUB := 700
## Trees and boulders keep this far beyond the edge.
const CLEAR := 2.0
const TREELINE := 260.0
## Trees up to this far beyond the edge are close enough to look at.
const NEAR := 90.0

## A tree, bush or boulder. `kind` is a tree's chance of being a conifer or a rock's share
## of red. `vigour` is 0 for a sapling or a stunted tree on a ridge, 1 in a sheltered wood.
class Plant:
	var at: Vector3
	var kind: float
	var vigour: float
	var bush: bool

var frontier: Frontier
var near: Array[Plant] = []
var trees: Array[Plant] = []
var rocks: Array[Plant] = []
var scrub: Array[Plant] = []
var _paved: Array[Rect2] = [Playground.RUNWAY_RECT, Playground.TAXIWAY_RECT, Playground.PAD_RECT]
var _groves := FastNoiseLite.new()
var _copses := FastNoiseLite.new()
var _light := false
var _cards: ShaderMaterial
var _basic: Node3D
var _detailed: RefCounted
var _rain_sun := Vector3.ZERO


func build(f: Frontier, landscape: Rect2, pacer: BuildPacer = null) -> void:
	frontier = f
	_light = Graphics.mobile() or Graphics.web()
	var rng := RandomNumberGenerator.new()
	rng.seed = Frontier.SEED
	_paved.append(landscape)
	_groves.seed = Frontier.SEED
	_groves.frequency = 0.006
	_groves.fractal_octaves = 3
	_copses.seed = Frontier.SEED + 1
	_copses.frequency = 0.021
	_copses.fractal_octaves = 2
	var area := Playground.RUNWAY_RECT.merge(landscape).grow(REACH)
	for cz in ceili(area.size.y / CELL):
		for cx in ceili(area.size.x / CELL):
			if pacer != null and pacer.due():
				await pacer.frame()
			var corner := area.position + Vector2(cx, cz) * CELL
			var mid := corner + Vector2.ONE * CELL * 0.5
			var d := f.native.distance(mid.x, mid.y)
			if d < REACH:
				_cell(corner, d, rng)
	print_verbose("frontier: %d near trees, %d more, %d rocks, %d scrub" % [near.size(), trees.size(), rocks.size(), scrub.size()])
	# The trees up close always get their share.
	var most := LITE_TREES if _light else MAX_TREES
	_cap(near, most * 3 / 4)
	_cap(trees, most - near.size())
	_cap(rocks, LITE_ROCKS if _light else MAX_ROCKS)
	_cap(scrub, LITE_SCRUB if _light else MAX_SCRUB)
	if Graphics.realistic():
		_grow()
	else:
		await _basics(pacer)


func apply_graphics() -> void:
	var detailed := Graphics.realistic()
	if detailed and _detailed == null:
		_grow()
	elif not detailed and _basic == null:
		_basics()
	if _basic != null:
		_basic.visible = not detailed
	if _detailed != null:
		_detailed.layer.visible = detailed


## The trees sway and darken in the rain, like the circuit's (see TrackFurniture).
func set_lighting(preset: SkyPreset) -> void:
	_rain_sun = preset.sun_direction() if preset.key == "rain" else Vector3.ZERO
	if _cards != null:
		_cards.set_shader_parameter("rain_sun", _rain_sun)
	if _detailed != null:
		_detailed.set_rain(_rain_sun)


func _grow() -> void:
	_detailed = load("res://tools/frontier/woods.gd").new()
	_detailed.grow(self, _paved[-1])
	_detailed.set_rain(_rain_sun)


func _basics(pacer: BuildPacer = null) -> void:
	_basic = Node3D.new()
	_basic.name = "Scatter"
	frontier.add_child(_basic)
	var rng := RandomNumberGenerator.new()
	rng.seed = Frontier.SEED
	await _trees(near + trees + scrub, rng, pacer)
	var material := ShaderMaterial.new()
	material.shader = load("res://scripts/world/frontier_rock.gdshader")
	material.set_shader_parameter("rock_ar", TrackSurfaces.texture("rock_ar"))
	await boulders(rocks, _boulder(8, 4, material), rng, _basic, _light, pacer)


## Candidates for one square of land.
func _cell(corner: Vector2, d: float, rng: RandomNumberGenerator) -> void:
	var f := frontier
	var mid := corner + Vector2.ONE * CELL * 0.5
	var b := f.native.biomes(mid.x, mid.y)
	var reach := f.native.edge_at(mid.x, mid.y)
	if d < reach + CELL and b[Frontier.Biome.COAST] < 0.5:
		_open_ground(corner, b, rng)
	if d < reach - CELL:
		return
	# The front rows hide what is behind them, so the woods thin out with distance.
	var out := maxf(d - reach, 0.0)
	var edge := out < NEAR
	var deep := 1.0 - smoothstep(130.0, 520.0, out) * (0.9 if _light else 0.8)
	var wild := b[Frontier.Biome.FOREST] * deep
	var open := (b[Frontier.Biome.MOUNTAIN] + b[Frontier.Biome.LAKE] * 0.8) * lerpf(1.0, 0.45, smoothstep(150.0, 800.0, out)) \
		+ b[Frontier.Biome.CANYON] * 0.12 + b[Frontier.Biome.SEA_CLIFF] * 0.12
	var spacing := lerpf(11.0, 8.0, b[Frontier.Biome.FOREST]) if _light else 8.0
	if edge and not _light:
		spacing = lerpf(7.0, 5.2, b[Frontier.Biome.FOREST])
	var points := PackedVector2Array()
	var bushes := PackedVector2Array()
	var stones := PackedVector2Array()
	var side := floori(CELL / spacing)
	var step := CELL / side
	var max_chance := wild + open
	for k in side * side:
		# Keep the three draws in order. Shelter is in [0, 1], so only a roll
		# between wild and wild + open needs the two noise samples.
		var x := rng.randf()
		var z := rng.randf()
		var roll := rng.randf()
		if roll >= max_chance:
			continue
		var p := corner + (Vector2(k % side, k / side) + Vector2(x, z)) * step
		if (roll < wild or roll < wild + open * _shelter(p)) and _outside(p):
			points.append(p)
			# Undergrowth closes the gaps between the front trunks.
			if edge and rng.randf() < (0.4 if wild > 0.4 else 0.25):
				var q := p + Vector2.from_angle(rng.randf() * TAU) * 3.5
				if _outside(q):
					bushes.append(q)
	var stony := b[Frontier.Biome.MOUNTAIN] * 5.0 + b[Frontier.Biome.CANYON] * 4.0 + b[Frontier.Biome.SEA_CLIFF] * 1.5 + b[Frontier.Biome.LAKE]
	for k in floori(stony * (1.0 - smoothstep(150.0, 600.0, out)) + rng.randf()):
		stones.append(corner + Vector2(rng.randf(), rng.randf()) * CELL)
	# Along the foot of a bluff, for _place to choose from.
	if edge and not _light:
		for k in floori((b[Frontier.Biome.MOUNTAIN] + b[Frontier.Biome.CANYON] + b[Frontier.Biome.FOREST] * 0.4) * 34.0):
			stones.append(corner + Vector2(rng.randf(), rng.randf()) * CELL)
	_place(points, b, rng, near if edge else trees)
	_place(bushes, b, rng, near, true)
	_place_rocks(stones, b[Frontier.Biome.CANYON], floori(stony), rng)


## 0 in the open to 1 in the middle of a copse. Trees seed near other trees.
func _shelter(p: Vector2) -> float:
	return smoothstep(-0.16, 0.2, _groves.get_noise_2dv(p)) * smoothstep(-0.06, 0.16, _copses.get_noise_2dv(p))


## Thickets of low scrub, with clear ground between. No trunks: a car can be anywhere here.
func _open_ground(corner: Vector2, b: PackedFloat32Array, rng: RandomNumberGenerator) -> void:
	var f := frontier
	for k in (2 if _light else 4):
		var p := corner + Vector2(rng.randf(), rng.randf()) * CELL
		if _copses.get_noise_2dv(p * 0.7) < rng.randf_range(0.0, 0.3):
			continue
		var found := PackedVector2Array()
		for i in rng.randi_range(2, 5 if _light else 9):
			var q := p + Vector2.from_angle(rng.randf() * TAU) * rng.randf() * 7.0
			var d := f.native.distance(q.x, q.y)
			if d < f.native.edge_at(q.x, q.y) and _paved.all(func(r: Rect2) -> bool: return not r.grow(9.0).has_point(q)):
				found.append(q)
		_place(found, b, rng, scrub, true)


func _outside(p: Vector2) -> bool:
	return frontier.native.distance(p.x, p.y) > frontier.native.edge_at(p.x, p.y) + CLEAR


## Keeps the plants on ground that suits them.
func _place(points: PackedVector2Array, b: PackedFloat32Array, rng: RandomNumberGenerator, found: Array[Plant], bush := false) -> void:
	if points.is_empty():
		return
	const LOOK := 26.0
	var probes := PackedVector2Array()
	for p in points:
		probes.append(p)
		probes.append(p + Vector2(4, 0))
		probes.append(p + Vector2(0, 4))
	var h := frontier.native.heights(probes)
	# Reuse the buffer for ridge heights only where a plant could take root.
	probes.resize(4)
	var water := NativeFrontier.water_level()
	var woods := b[Frontier.Biome.FOREST]
	for i in points.size():
		var k := i * 3
		var y := h[k]
		var steep := maxf(absf(h[k + 1] - y), absf(h[k + 2] - y)) / 4.0
		# Roots hold on slopes up to about 40 degrees.
		if y < water + 3.0 or steep > lerpf(0.66, 0.85, woods) * rng.randf_range(0.85, 1.05):
			continue
		if rng.randf() < smoothstep(TREELINE * 0.4, TREELINE, y):
			continue
		# How far this stands above the land round it: wind keeps ridges bare and their trees small.
		var p := points[i]
		probes[0] = p + Vector2(LOOK, 0)
		probes[1] = p - Vector2(LOOK, 0)
		probes[2] = p + Vector2(0, LOOK)
		probes[3] = p - Vector2(0, LOOK)
		var around := frontier.native.heights(probes)
		var ridge := smoothstep(0.5, 6.5, y - (around[0] + around[1] + around[2] + around[3]) * 0.25)
		if rng.randf() < ridge * lerpf(0.92, 0.55, woods):
			continue
		var v := Plant.new()
		v.at = Vector3(p.x, y, p.y)
		v.bush = bush or b[Frontier.Biome.CANYON] + b[Frontier.Biome.SEA_CLIFF] > 0.6
		v.kind = clampf(b[Frontier.Biome.MOUNTAIN] + woods * 0.45 + y / 160.0, 0.1, 0.95)
		v.vigour = rng.randf() if bush else clampf(lerpf(_shelter(p), 0.85, woods) * (1.0 - 0.75 * ridge) * (1.0 - 0.6 * y / TREELINE) * rng.randf_range(0.45, 1.25), 0.0, 1.0)
		found.append(v)


## `strewn` stones may lie anywhere. The rest are fallen blocks, which stop where a face
## meets level ground.
func _place_rocks(points: PackedVector2Array, red: float, strewn: int, rng: RandomNumberGenerator) -> void:
	var probes := PackedVector2Array()
	for p in points:
		probes.append_array([p, p + Vector2(9, 0), p - Vector2(9, 0), p + Vector2(0, 9), p - Vector2(0, 9)])
	var h := frontier.native.heights(probes)
	for i in points.size():
		var y := h[i * 5]
		var above := maxf(maxf(h[i * 5 + 1], h[i * 5 + 2]), maxf(h[i * 5 + 3], h[i * 5 + 4])) - y
		var below := y - minf(minf(h[i * 5 + 1], h[i * 5 + 2]), minf(h[i * 5 + 3], h[i * 5 + 4]))
		var fallen := above > 3.0 and below < 2.5
		if y < NativeFrontier.water_level() - 1.0 or above > 9.0 and below > 5.0 or not (fallen or i < strewn) or not _outside(points[i]):
			continue
		var v := Plant.new()
		v.at = Vector3(points[i].x, y, points[i].y)
		v.kind = red
		v.vigour = 1.0 if fallen else 0.4
		rocks.append(v)


## Drops evenly down to `most`.
static func _cap(items: Array[Plant], most: int) -> void:
	if items.size() <= most:
		return
	var every := float(items.size()) / most
	for i in most:
		items[i] = items[floori(i * every)]
	items.resize(most)


static func tiles_of(items: Array[Plant], size := TILE) -> Dictionary:
	var out := {}
	for v in items:
		var key := Vector2i((Vector2(v.at.x, v.at.z) / size).floor())
		if not out.has(key):
			out[key] = []
		out[key].append(v)
	return out


static func batch_of(mesh: Mesh, count: int) -> MultiMesh:
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_custom_data = true
	m.mesh = mesh
	m.instance_count = count
	return m


static func _show(parent: Node3D, title: String, batch: MultiMesh, light: bool) -> void:
	var node := MultiMeshInstance3D.new()
	node.name = title
	node.multimesh = batch
	if light:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)


## Height in metres. A bush on open ground stays under a car's bonnet.
func tall(v: Plant, rng: RandomNumberGenerator) -> float:
	if v.bush:
		var free := frontier.native.distance(v.at.x, v.at.z) < frontier.native.edge_at(v.at.x, v.at.z)
		return lerpf(0.5, 1.1, v.vigour) if free else lerpf(1.2, 4.2, v.vigour)
	return lerpf(4.0, 21.0, v.vigour) * rng.randf_range(0.85, 1.15)


func _trees(all: Array[Plant], rng: RandomNumberGenerator, pacer: BuildPacer) -> void:
	_cards = ShaderMaterial.new()
	_cards.shader = load("res://scripts/world/woodland.gdshader")
	_cards.set_shader_parameter("canopy", load(Woodland.ATLAS))
	_cards.set_shader_parameter("rain_sun", _rain_sun)
	var quad := card(_cards)
	var tiles := tiles_of(all, LITE_TILE if _light else TILE)
	for key: Vector2i in tiles:
		if pacer != null and pacer.due():
			await pacer.frame()
		var batch := batch_of(quad, tiles[key].size())
		for i in batch.instance_count:
			var v: Plant = tiles[key][i]
			var bush := v.bush
			var species := rng.randi_range(8, 11) if not bush and rng.randf() < v.kind else (rng.randi_range(4, 7) if rng.randf() < 0.3 else rng.randi_range(0, 3))
			var h := tall(v, rng) * (1.2 if species >= 4 and not bush else 1.0)
			var w := h * float(Woodland.ASPECT[species]) * rng.randf_range(0.9, 1.2) * (1.5 if bush else 1.0)
			var at := v.at - Vector3.UP * (h * 0.36 if bush else h * 0.05)
			batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(w, h, w)), at))
			var cell := Vector2(species * 0.25, 0.0) if species < 4 else Vector2((species - 4) * 0.125, 0.5)
			batch.set_instance_custom_data(i, Color(cell.x, cell.y, rng.randf(), rng.randf()))
		_show(_basic, "Trees", batch, _light)


## The upright quad the tree shaders turn towards the eye about its foot.
static func card(material: Material) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.material = material
	quad.custom_aabb = AABB(Vector3(-0.6, 0, -0.6), Vector3(1.2, 1.0, 1.2))
	return quad


static func boulders(all: Array[Plant], mesh: Mesh, rng: RandomNumberGenerator, parent: Node3D, light: bool, pacer: BuildPacer = null) -> void:
	var tiles := tiles_of(all, LITE_TILE if light else TILE)
	for key: Vector2i in tiles:
		if pacer != null and pacer.due():
			await pacer.frame()
		var batch := batch_of(mesh, tiles[key].size())
		for i in batch.instance_count:
			var v: Plant = tiles[key][i]
			var size := 0.4 + 3.6 * v.vigour * pow(rng.randf(), 3.0)
			var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.4, 0.4))
			basis = basis.scaled_local(Vector3(rng.randf_range(0.8, 1.5), rng.randf_range(0.55, 0.95), rng.randf_range(0.8, 1.3)) * size)
			batch.set_instance_transform(i, Transform3D(basis, v.at + Vector3.UP * size * 0.05))
			var stone := Color(0.125, 0.12, 0.112).lerp(Color(0.21, 0.115, 0.07), v.kind)
			batch.set_instance_custom_data(i, stone * rng.randf_range(0.75, 1.2))
		_show(parent, "Rocks", batch, light)


## A lumpy sphere about a metre in radius: 80 flat facets on phones, smooth on the desktop.
static func _boulder(around: int, rings: int, material: Material) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = Frontier.SEED
	noise.frequency = 0.7
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = around
	sphere.rings = rings
	var arrays := sphere.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	var smooth := around > 12
	st.set_smooth_group(0 if smooth else -1)
	for i: int in arrays[Mesh.ARRAY_INDEX]:
		var v := points[i]
		# Flat faces cut across the lumps, like broken stone.
		v *= 0.95 + 0.55 * noise.get_noise_3dv(v) + (0.12 * noise.get_noise_3dv(v * 4.0) if smooth else 0.0)
		v.y = minf(v.y, 0.78)
		st.set_uv(Vector2(v.x + v.z * 0.6, v.y * 0.9 + v.z * 0.5) * (0.4 if smooth else 0.22))
		st.add_vertex(v)
	st.generate_normals()
	if smooth:
		st.generate_tangents()
	st.index()
	return st.commit()
