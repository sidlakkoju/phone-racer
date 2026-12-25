class_name VergeGrass
extends Node3D
## A short strip of instanced clumps either side of the road. One static
## instance covers the space between two track samples, about one metre across.
## Batches are culled by the renderer. No streaming or per-frame CPU work.

# The first two pairs of strips line up with the kerb and the 1.5 m
# of synthetic turf (terrain.gdshader).
const STRIPS := [0.0, 0.7, RaceTrack.CURB_WIDTH, 2.15, 2.95, 3.95, 4.95, 5.95]
const SHORT_STRIPS := [0.0, RaceTrack.CURB_WIDTH, 2.95, 4.45]
const SHORT_RANGE := 14.0
const SHORT_TUFTS := 60
const BATCH := 12
const TUFTS := 64
const MARGIN := 0.09
const RANGE := 26.0
const MEADOW_RANGE := 64.0
const BLADE_RANGE := 19.0

var blades: Node3D
var blade_patch: ArrayMesh
var blade_material: ShaderMaterial

var material := ShaderMaterial.new()
var _tuft_patch: ArrayMesh
var tuft_range := RANGE
var _strips := STRIPS


func build(s: TrackSurfaces, field: Image, origin: Vector4, pacer: BuildPacer = null) -> void:
	name = "VergeGrass"
	if Graphics.web() or Graphics.mobile():
		_strips = SHORT_STRIPS
		tuft_range = SHORT_RANGE
	elif RenderingServer.get_current_rendering_method() == "forward_plus" and DisplayServer.get_name() != "headless":
		# Prepare both levels on Forward+ so a tier change can reveal the
		# blades without reading back transforms from the rendering thread.
		blades = Node3D.new()
		blades.name = "Blades"
		add_child(blades)
		blade_material = ShaderMaterial.new()
		blade_material.set_shader_parameter("noise_map", s.terrain_material.get_shader_parameter("noise_map"))
		blade_material.set_shader_parameter("fade_end", BLADE_RANGE)
		blade_patch = _blade_patch()
	apply_graphics()
	material.set_shader_parameter("noise_map", s.terrain_material.get_shader_parameter("noise_map"))
	material.set_shader_parameter("blades", load("res://env/hd/textures/grass_albedo.png"))
	_tuft_patch = _patch()
	var t := s.track
	var n := t.points.size()
	for side: int in [-1, 1]:
		var tiles: Array[Transform3D] = []
		var warps: Array[Color] = []
		var planted := PackedInt32Array()
		planted.resize(n)
		var prev := _row(s, 0, side, field, origin)
		for i in n:
			if pacer != null and i % 32 == 0 and pacer.due():
				await pacer.frame()
			var next := _row(s, (i + 1) % n, side, field, origin)
			for k in _strips.size() - 1:
				var a := prev[k]
				var b := next[k]
				var c := prev[k + 1]
				var d := next[k + 1]
				if a == Vector3.INF or b == Vector3.INF or c == Vector3.INF or d == Vector3.INF:
					continue
				var basis := Basis(b - a, Vector3.UP, c - a)
				# Tight hairpins can fold a strip back on itself.
				if absf(basis.determinant()) < 0.65:
					continue
				# Bilinear correction for the fourth corner of this patch.
				var warp := basis.inverse() * (d - b - (c - a))
				if warp.length_squared() > 0.2:
					continue
				planted[i] |= 1 << k
				tiles.append(Transform3D(basis, a))
				# The fractional seed leaves four integer bits for the edge
				# mask, even with half-precision instance data.
				var seed_offset := (hash(Vector3i(i, side, k)) & 127) / 128.0
				warps.append(Color(warp.x, warp.y, warp.z, seed_offset))
			prev = next
		await _place_batches(_tuft_patch, tiles, warps, planted, pacer)


# Fade only along missing neighbours. Check the whole loop before batching
# so a culling boundary or the start line doesn't cut a seam in the verge.
func _place_batches(patch: Mesh, tiles: Array[Transform3D], warps: Array[Color], planted: PackedInt32Array, pacer: BuildPacer = null) -> void:
	var first := 0
	var idx := 0
	var n := planted.size()
	for i in n:
		for k in _strips.size() - 1:
			var bit := 1 << k
			if (planted[i] & bit) == 0:
				continue
			var edges := 0
			if (planted[i - 1] & bit) == 0:
				edges |= 1
			if (planted[(i + 1) % n] & bit) == 0:
				edges |= 2
			if (planted[i] & (bit >> 1)) == 0:
				edges |= 4
			if (planted[i] & (bit << 1)) == 0:
				edges |= 8
			warps[idx].a += edges
			idx += 1
		if (i + 1) % BATCH == 0 or i == n - 1:
			if idx > first:
				_batch(patch, tiles.slice(first, idx), warps.slice(first, idx))
				first = idx
			if pacer != null and pacer.due():
				await pacer.frame()


func apply_graphics() -> void:
	visible = Graphics.tier != "low"
	if _strips == SHORT_STRIPS:
		material.set_shader_parameter("fade_end", SHORT_RANGE)
		material.shader = Graphics.shader("res://scripts/world/verge_grass.gdshader", not Graphics.flood, "WIND_IN_GRASS SHORT_GRASS NO_FLOOD_CARS")
		return
	var detailed := Graphics.realistic()
	if blades:
		blades.visible = detailed
		if detailed:
			blade_material.shader = Graphics.shader("res://scripts/world/verge_grass.gdshader", not Graphics.flood, "WIND_IN_GRASS GRASS_BLADES")
	var detail := "WIND_IN_GRASS" if detailed else ""
	var reach := MEADOW_RANGE if detailed else RANGE
	if reach != tuft_range:
		tuft_range = reach
		for child in get_children():
			if child is MultiMeshInstance3D:
				child.visibility_range_end = reach + child.multimesh.custom_aabb.size.length() * 0.5
	material.set_shader_parameter("fade_end", tuft_range)
	material.shader = Graphics.shader("res://scripts/world/verge_grass.gdshader", not Graphics.flood, detail)


func set_rain(wet: bool) -> void:
	material.set_shader_parameter("rainfall", float(wet))
	if blade_material:
		blade_material.set_shader_parameter("rainfall", float(wet))


func _row(s: TrackSurfaces, i: int, side: int, field: Image, origin: Vector4) -> PackedVector3Array:
	var t := s.track
	var row := PackedVector3Array()
	row.resize(_strips.size())
	row.fill(Vector3.INF)
	if t.on_deck(i):
		return row
	var across := t.tangents[i].cross(Vector3.UP).normalized() * side
	# As in terrain.gdshader, synthetic turf is omitted next to paved runoff.
	var first := 0
	if s.kerbs[i]:
		var paved := absf(s.data_image.get_pixel(i, 2).b) > RaceTrack.HALF_WIDTH + 0.3
		first = _strips.find(RaceTrack.CURB_WIDTH if paved else 2.95)
	for k in range(first, _strips.size()):
		var lateral: float = RaceTrack.HALF_WIDTH + MARGIN + _strips[k]
		if t.native.surface_kind_at(side * lateral, i) != RaceTrack.Surface.GRASS:
			continue
		if RefillPad.covers(t.lay_by, i, side, lateral, t.points.size()):
			continue
		var p := t.points[i] + across * lateral
		# On folded layouts, another stretch can own this land. The field
		# contains the fractional index of the road the terrain shader uses.
		var uv := Vector2i(roundi((p.x - origin.x) / origin.z), roundi((p.z - origin.y) / origin.z))
		var gap := absf(field.get_pixelv(uv).g - i)
		if minf(gap, t.points.size() - gap) > 1.5:
			continue
		p.y = t.surface_height(p.x, p.z)
		row[k] = p
	return row


## Grade-following patches supplied by TrackStructures after the road verge.
func plant_bank(tiles: Array[Transform3D], warps: Array[Color]) -> void:
	_batch(_tuft_patch, tiles, warps)


func _batch(patch: Mesh, tiles: Array[Transform3D], warps: Array[Color]) -> void:
	_instances(self, patch, tiles, warps, tuft_range)
	if blades:
		_instances(blades, blade_patch, tiles, warps, BLADE_RANGE)


func _instances(parent: Node3D, patch: Mesh, tiles: Array[Transform3D], warps: Array[Color], reach: float) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = patch
	mm.instance_count = tiles.size()
	# Track preparation may run on a worker. Supply the bounds directly
	# to avoid a synchronous read from the render thread for every batch.
	var bounds := AABB(tiles[0].origin, Vector3.ZERO)
	for i in tiles.size():
		var tile := tiles[i]
		mm.set_instance_transform(i, tile)
		mm.set_instance_custom_data(i, warps[i])
		bounds = bounds.expand(tile.origin).expand(tile * Vector3(1, 0, 1))
	mm.custom_aabb = bounds.grow(3.0)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.visibility_range_end = reach + mm.custom_aabb.size.length() * 0.5
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _patch() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 175
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	var short := _strips == SHORT_STRIPS
	for i in (SHORT_TUFTS if short else TUFTS):
		var x := rng.randf()
		var z := rng.randf()
		var h := rng.randf_range(0.125, 0.22)
		var half_span := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.11, 0.165)
		half_span.x /= RaceTrack.SAMPLE_SPACING
		# Use whole panels for the short grass. Compatibility can derive
		# the edge mask from UV alone, ignoring instance colour.
		var u := rng.randi_range(0, 3) * 0.25 if short else rng.randf_range(0.0, 0.75)
		for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			st.set_uv(Vector2(u + 0.25 * corner.x, 1.0 - corner.y))
			if not short:
				st.set_color(Color(corner.x, 0.0, 0.0))
			st.set_uv2(half_span * (2.0 * corner.x - 1.0))
			st.add_vertex(Vector3(x, h * corner.y, z))
		for j: int in [0, 1, 2, 0, 2, 3]:
			st.add_index(4 * i + j)
	return st.commit()


# A blade, a broad leaf with a pinched base, or a grass stem with
# alternating spikelets. Layout is in blade widths across and fraction of
# length up. All vertices share a root so the per-instance wrap is seamless.
const BLADE := [Vector2(-1, 0), Vector2(1, 0), Vector2(-0.62, 0.56), Vector2(0.62, 0.56), Vector2(0, 1)]
const LEAF := [Vector2(-0.1, 0), Vector2(0.1, 0), Vector2(-0.43, 0.41), Vector2(0.43, 0.41),
		Vector2(-1, 0.72), Vector2(1, 0.72), Vector2(0, 1)]
const BLOOM := [Vector2(0, 0.915), Vector2(-0.8, 0.95), Vector2(0.74, 0.95),
		Vector2(-1, 0.97), Vector2(0.95, 0.98), Vector2(0, 1.015)]
const STEM := [Vector2(-0.32, 0), Vector2(0.32, 0), Vector2(-0.23, 0.63), Vector2(0.23, 0.63), Vector2(0, 1)]


func _ribbon(st: SurfaceTool, start: int, layout: Array, root: Vector3, direction: Vector2, traits: Color) -> int:
	st.set_color(traits)
	st.set_uv2(direction)
	for point: Vector2 in layout:
		st.set_uv(point)
		st.add_vertex(root)
	for j in layout.size() - 2:
		st.add_index(start + j)
		st.add_index(start + j + 1 + (j & 1))
		st.add_index(start + j + 2 - (j & 1))
	return start + layout.size()


# The red channel stores grass lean (0..0.84), clover (0.88), broad leaves
# (0.93) or ryegrass (1). All species share the existing instanced draw.
func _blade_patch() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8735
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(blade_material)
	var start := 0
	# Last twelve grass crowns carry pale seed heads above their main fan.
	for i in 99:
		var root := Vector3(rng.randf(), rng.randf_range(0.143, 0.226), rng.randf())
		var angle := rng.randf() * TAU
		var colour := rng.randf()
		var count := rng.randi_range(4, 6)
		var broad := i < 9
		for k in count:
			var direction := Vector2.from_angle(angle + k * 2.4 + rng.randf_range(-0.3, 0.3))
			var lean := k / float(count)
			var blade := root
			blade.y *= rng.randf_range(0.81, 1.20) * (1.15 - 0.39 * lean)
			var traits := Color(0.93 if broad else lean, rng.randf(), colour, rng.randf())
			start = _ribbon(st, start, LEAF if broad else BLADE, blade, direction, traits)
		if i >= 87:
			var traits := Color(1.0, rng.randf(), colour, rng.randf())
			var direction := Vector2.from_angle(angle)
			root.y *= 1.58
			start = _ribbon(st, start, STEM, root, direction, traits)
			for k in 8:
				var y := 0.63 + k * 0.04
				var reach := (1.0 - k * 0.05) * (1.0 if k % 2 == 0 else -1.0)
				var head := [Vector2(0, y), Vector2(reach, y + 0.045),
						Vector2(0, y + 0.055), Vector2(reach * 1.3, y + 0.09)]
				start = _ribbon(st, start, head, root, direction, traits)
	# White clover opens in small drifts. Three petal fans meet on the
	# stem, each turned a third of the way around the flower.
	for i in 2:
		var root := Vector3(rng.randf(), 0, rng.randf())
		var colour := rng.randf()
		for j in 3:
			root.y = rng.randf_range(0.171, 0.249)
			var traits := Color(0.88, rng.randf(), colour, rng.randf())
			var angle := rng.randf() * TAU
			start = _ribbon(st, start, STEM, root, Vector2.from_angle(angle), traits)
			for k in 3:
				var axis := Vector2.from_angle(angle + k * TAU / 3.0)
				start = _ribbon(st, start, BLOOM, root, axis, traits)
	return st.commit()
