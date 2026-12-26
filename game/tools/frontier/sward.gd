extends Node3D
## Grass, seed heads and wild flowers on the open ground round the camera: ribbons close by,
## then cards. One draw each and nothing to do per frame (see sward.gdshader). In a split
## screen every pane's camera gets its own. Hidden while all of them are too far inside the
## circuit to see any.

## Metres between the points where the ground's height and cover are kept.
const STEP := 8.0
const REACH := 130.0
## No tall grass this close to pavement.
const MOWN := 9.0
## As far as the cards reach, and a little for a fast car.
const LOOK := 130.0

var _materials: Array[ShaderMaterial] = []
var _home := Rect2()


func build(f: Frontier, landscape: Rect2) -> void:
	name = "Sward"
	_home = Frontier.tended(landscape).grow(-LOOK)
	var watch := Timer.new()
	watch.wait_time = 0.4
	watch.autostart = true
	watch.timeout.connect(_look)
	add_child(watch)
	var area := Playground.RUNWAY_RECT.merge(landscape).grow(REACH)
	var lie := ImageTexture.create_from_image(_lie(f, area, landscape))
	var noise := load(TrackSurfaces.LITE_DIR + "/noise.webp")
	for near: bool in [true, false]:
		var m := ShaderMaterial.new()
		m.shader = Graphics.shader("res://tools/frontier/sward.gdshader", false, "BLADES" if near else "")
		m.set_shader_parameter("noise_map", noise)
		m.set_shader_parameter("tufts", load("res://env/hd/textures/grass_albedo.png"))
		m.set_shader_parameter("lie", lie)
		m.set_shader_parameter("lie_area", Vector4(area.position.x, area.position.y, 1.0 / area.size.x, 1.0 / area.size.y))
		_materials.append(m)
		if near:
			_grid(_ribbons(m), m, 36, 1.25, 22.0)
		else:
			_grid(_cards(m), m, 44, 3.4, 74.0)


func _look() -> void:
	var eyes := View3D.eyes.duplicate()
	if eyes.is_empty():
		eyes.append(get_viewport().get_camera_3d())
	visible = eyes.any(func(eye: Camera3D) -> bool:
		return eye != null and not _home.has_point(Vector2(eye.global_position.x, eye.global_position.z)))


func set_rain(wet: bool) -> void:
	for m in _materials:
		m.set_shader_parameter("rainfall", float(wet))


## Height and cover. The land is flat inside the playable world, and grass ends at the
## circuit's own meadow, on sand and where it gets steep.
func _lie(f: Frontier, area: Rect2, landscape: Rect2) -> Image:
	var size := Vector2i((area.size / STEP).ceil())
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGBH)
	var paved: Array[Rect2] = [Playground.RUNWAY_RECT, Playground.TAXIWAY_RECT, Playground.PAD_RECT]
	var track := f.get_parent() as RaceTrack
	var home := Frontier.tended(landscape)
	var probes := PackedVector2Array()
	var texels: Array[Vector2i] = []
	for j in size.y:
		for i in size.x:
			var p := area.position + (Vector2(i, j) + Vector2.ONE * 0.5) * area.size / Vector2(size)
			var cover := clampf(_gap(home, p) / 40.0, 0.0, 1.0)
			for r in paved:
				cover = minf(cover, clampf((_gap(r, p) - MOWN + 8.0) / 8.0, 0.0, 1.0))
			if cover <= 0.0:
				continue
			var d := f.native.distance(p.x, p.y)
			if d <= 0.0:
				image.set_pixel(i, j, Color(track.surface_height(p.x, p.y) if landscape.has_point(p) else 0.0, cover, 0))
			elif d < REACH:
				texels.append(Vector2i(i, j))
				probes.append_array([p, p + Vector2(4, 0), p + Vector2(0, 4)])
	var h := f.native.heights(probes)
	var water := NativeFrontier.water_level()
	for k in texels.size():
		var p := probes[k * 3]
		var y := h[k * 3]
		var b := f.native.biomes(p.x, p.y)
		var d := f.native.distance(p.x, p.y)
		var steep := maxf(absf(h[k * 3 + 1] - y), absf(h[k * 3 + 2] - y)) / 4.0
		var cover := 1.0 - smoothstep(0.35, 0.6, steep)
		cover *= smoothstep(3.4, 4.7, y - water)
		cover *= 1.0 - b[Frontier.Biome.COAST] * smoothstep(0.0, 34.0, d)
		cover *= 1.0 - b[Frontier.Biome.CANYON] * smoothstep(4.0, 44.0, d) * 0.8
		cover *= 1.0 - b[Frontier.Biome.FOREST] * smoothstep(62.0, 84.0, d) * 0.7
		image.set_pixel(texels[k].x, texels[k].y, Color(y, cover, b[Frontier.Biome.COAST] * smoothstep(0.0, 14.0, d)))
	return image


static func _gap(r: Rect2, p: Vector2) -> float:
	var q := (r.position - p).max(p - r.end)
	return maxf(q.x, q.y)


## `side` by `side` patches, one every `step` metres.
func _grid(mesh: ArrayMesh, material: ShaderMaterial, side: int, step: float, reach: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = Frontier.SEED + side
	material.set_shader_parameter("span", side * step)
	material.set_shader_parameter("fade_end", reach)
	var batch := FrontierScatter.batch_of(mesh, side * side)
	for i in side * side:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
		batch.set_instance_custom_data(i, Color((i % side + rng.randf()) / side, (i / side + rng.randf()) / side, rng.randf()))
	batch.custom_aabb = AABB(Vector3(-9000, -100, -9000), Vector3(18000, 400, 18000))
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(node)


## COLOR is the part (0 blade, 0.25 seed stem, 0.6 flower stem, 1 petals) and three random
## numbers, shared by a plant. The root is the vertex and its height the length.
func _ribbons(material: ShaderMaterial) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4021
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	var n := 0
	for i in 62:
		var root := Vector3(rng.randf_range(-0.75, 0.75), rng.randf_range(0.16, 0.42), rng.randf_range(-0.75, 0.75))
		var luck := rng.randf()
		var turn := rng.randf() * TAU
		for k in 4:
			var dir := Vector2.from_angle(turn + k * 2.4) * rng.randf_range(0.3, 1.0)
			n = _strip(st, n, VergeGrass.BLADE, root * Vector3(1, rng.randf_range(0.7, 1.15), 1), dir, Color(0.0, luck, rng.randf(), rng.randf()))
	for i in 9:
		var root := Vector3(rng.randf_range(-0.75, 0.75), rng.randf_range(0.5, 0.82), rng.randf_range(-0.75, 0.75))
		var traits := Color(0.25, rng.randf(), rng.randf(), rng.randf())
		n = _strip(st, n, [Vector2(-1, 0), Vector2(1, 0), Vector2(-1, 0.68), Vector2(1, 0.68), Vector2(-1, 0.84), Vector2(1, 0.84), Vector2(0, 1)],
			root, Vector2.from_angle(rng.randf() * TAU), traits)
	for i in 5:
		var root := Vector3(rng.randf_range(-0.75, 0.75), rng.randf_range(0.34, 0.6), rng.randf_range(-0.75, 0.75))
		var traits := Color(0.6, rng.randf(), rng.randf(), rng.randf())
		n = _strip(st, n, [Vector2(-1, 0), Vector2(1, 0), Vector2(0, 1)], root, Vector2.RIGHT, traits)
		traits.r = 1.0
		st.set_color(traits)
		st.set_uv(Vector2(0, 1))
		for k in 7:
			st.set_uv2(Vector2.ZERO if k == 6 else Vector2.from_angle(k * TAU / 6.0))
			st.add_vertex(root)
		for k in 6:
			for j: int in [6, k, (k + 1) % 6]:
				st.add_index(n + j)
		n += 7
	return st.commit()


func _strip(st: SurfaceTool, first: int, layout: Array, root: Vector3, dir: Vector2, traits: Color) -> int:
	st.set_color(traits)
	st.set_uv2(dir)
	for p: Vector2 in layout:
		st.set_uv(p)
		st.add_vertex(root)
	for j in layout.size() - 2:
		st.add_index(first + j)
		st.add_index(first + j + 1)
		st.add_index(first + j + 2)
	return first + layout.size()


func _cards(material: ShaderMaterial) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5113
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	for i in 84:
		var root := Vector3(rng.randf_range(-2.1, 2.1), rng.randf_range(0.2, 0.5), rng.randf_range(-2.1, 2.1))
		var half := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.16, 0.3)
		var u := rng.randi_range(0, 3) * 0.25
		st.set_color(Color(0.0, rng.randf(), rng.randf(), rng.randf()))
		for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			st.set_uv(Vector2(u + 0.25 * corner.x, corner.y))
			st.set_uv2(half * (2.0 * corner.x - 1.0))
			st.add_vertex(root)
		for j: int in [0, 1, 2, 0, 2, 3]:
			st.add_index(4 * i + j)
	return st.commit()
