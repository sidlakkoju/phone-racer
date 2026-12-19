extends SceneTree
## Validate placement before instancing. The headless renderer does not retain
## MultiMesh transforms, so inspect the batches sent to it instead of reading back.

class GrassProbe extends VergeGrass:
	var track: RaceTrack
	var count := 0
	var misplaced := 0
	var floating := 0

	func _batch(_mesh: Mesh, tiles: Array[Transform3D], warps: Array[Color]) -> void:
		for i in tiles.size():
			var w := warps[i]
			var centre := tiles[i] * (Vector3(0.5, 0.0, 0.5) + 0.25 * Vector3(w.r, w.g, w.b))
			if track.surface_kind(centre, track.nearest(centre, -1)) != RaceTrack.Surface.GRASS:
				misplaced += 1
			# Roots sit 55 mm below the surface height and the terrain 20 mm.
			if centre.y > track.surface_height(centre.x, centre.z) + 0.035:
				floating += 1
			count += 1


class MaskProbe extends VergeGrass:
	var masks := PackedFloat32Array()

	func _batch(_mesh: Mesh, _tiles: Array[Transform3D], warps: Array[Color]) -> void:
		for w in warps:
			masks.append(w.a)


func _check_edges() -> bool:
	# Two strips around a loop, with one hole in the outer strip. The
	# hole exposes its three neighbours but the batch cut exposes none.
	var grass := MaskProbe.new()
	var rows := PackedInt32Array()
	rows.resize(VergeGrass.BATCH + 1)
	rows.fill(3)
	rows[2] = 1
	var tiles: Array[Transform3D] = []
	var warps: Array[Color] = []
	tiles.resize(rows.size() * 2 - 1)
	warps.resize(tiles.size())
	warps.fill(Color(0, 0, 0, 0.5))
	await grass._place_batches(null, tiles, warps, rows)
	var expected := PackedFloat32Array([4.5, 8.5, 4.5, 10.5, 12.5, 4.5, 9.5])
	for i in range(4, rows.size()):
		expected.append(4.5)
		expected.append(8.5)
	var ok := grass.masks == expected
	grass.free()
	return ok


func _check_taper(s: TrackSurfaces) -> bool:
	var blended := false
	for i in s.kerbs.size():
		var a := s.data_image.get_pixel(i, 1)
		var b := s.data_image.get_pixel((i + 1) % s.kerbs.size(), 1)
		# Paint stays pinned to the physical kerb. The turf and grass
		# weights must change gradually, including across the lap seam.
		if a.r != float(s.kerbs[i]) or absf(a.g - b.g) > 0.34 or absf(a.b - b.b) > 0.2:
			return false
		if a.b > 0.5 and a.b < 1.0:
			blended = true
	return blended


# The shader expands a blade around one common position. Splitting that
# origin would tear it apart after the per-patch wrap in the vertex shader.
func _check_blades(grass: VergeGrass) -> bool:
	var patch := grass._blade_patch()
	if patch.get_surface_count() != 1:
		return false
	var mesh := patch.surface_get_arrays(0)
	var positions: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var traits: PackedColorArray = mesh[Mesh.ARRAY_COLOR]
	# The new species must fit in the previous single patch's mesh budget.
	if indices.is_empty() or indices.size() > 1965 * 3 or positions.size() > 3275:
		return false
	var stems := {}
	var kinds := 0
	for i in positions.size():
		# Seedlets and petals share their stem's origin, height and traits.
		# Their local fan directions can differ as the bloom opens.
		var key := [positions[i], traits[i]]
		if uv[i].y == 0.0:
			stems[key] = true
		elif not stems.has(key):
			return false
		var r := traits[i].r
		kinds |= 8 if r > 0.97 else (4 if r > 0.9 else (2 if r > 0.86 else 1))
	if kinds != 15:
		return false
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		if positions[a] != positions[b] or positions[b] != positions[c]:
			return false
		if positions[a].y <= 0.0 or is_zero_approx((uv[b] - uv[a]).cross(uv[c] - uv[a])):
			return false
	return true


func _check_portable(track: RaceTrack, field: Image, origin: Vector4) -> bool:
	var saved := OS.get_environment("GFX_MOBILE")
	OS.set_environment("GFX_MOBILE", "1")
	var grass := GrassProbe.new()
	grass.track = track
	var surfaces := track.surfaces
	surfaces.grass = grass
	await grass.build(surfaces, field, origin)
	var mesh := grass._patch().surface_get_arrays(0)
	var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
	var ok := grass.count > 0 and grass.floating == 0 and grass.misplaced == 0
	ok = ok and indices.size() == VergeGrass.SHORT_TUFTS * 6 and grass.blades == null
	ok = ok and grass.material.get_shader_parameter("fade_end") == VergeGrass.SHORT_RANGE
	for sky: String in ["rain", "golden", "rain", "night", "sunny"]:
		surfaces.set_lighting(load("res://env/sky/%s.tres" % sky))
		var wet := float(sky == "rain")
		ok = ok and surfaces.terrain_material.get_shader_parameter("rainfall") == wet
		ok = ok and grass.material.get_shader_parameter("rainfall") == wet
	print("Portable verge: %d patches, %d misplaced, %d floating, rain transitions: %s" % [grass.count, grass.misplaced, grass.floating, ok])
	surfaces.grass = null
	grass.free()
	OS.set_environment("GFX_MOBILE", saved)
	return ok


func _initialize() -> void:
	var track := RaceTrack.new()
	track.track_id = "circuit"
	track.prepare()
	var f := track.native.surface_coords(TrackSurfaces.FIELD_CELL)
	var size: Vector2i = f[1]
	var data: PackedFloat32Array = f[2]
	var field := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGF, data.to_byte_array())
	var grass := GrassProbe.new()
	grass.track = track
	await grass.build(track.surfaces, field, f[0])
	var edges := await _check_edges()
	var taper := _check_taper(track.surfaces)
	print("Exposed edges: %s, turf taper: %s" % [edges, taper])
	var blades := _check_blades(grass)
	print("Intact grass blades: %s" % blades)
	var ok := edges and taper and blades and grass.count > 0 and grass.misplaced == 0 and grass.floating == 0
	print("Verge grass: %d patches, %d misplaced, %d floating" % [grass.count, grass.misplaced, grass.floating])
	grass.free()
	var portable := await _check_portable(track, field, f[0])
	track.free()
	quit(0 if ok and portable else 1)
