extends RefCounted
## Static ray geometry for one circuit. A surface is uploaded once, with all
## of its world-space placements. Keep view-dependent LODs, shadow duplicates
## and transparent sheets out of the acceleration structure.

enum { DIFFUSE, FOLIAGE, GROUND, METAL, LIGHT }

const ASPHALT := Color(0.052, 0.053, 0.055)
const GRASS := Color(0.081, 0.119, 0.045)
const CONCRETE := Color(0.29, 0.28, 0.26)
const STEEL := Color(0.32, 0.35, 0.37)
const RUBBER := Color(0.013, 0.012, 0.012)
const RED := Color(0.28, 0.011, 0.012)
const WHITE := Color(0.57, 0.56, 0.51)
const CROWN := Color(0.048, 0.11, 0.038)
const MAX_TREES := 3900

var trace_leaves := false


func collect(drive: DriveScene, emit: Callable) -> void:
	var track := drive.track
	_ground(track, emit)
	if track.furniture != null:
		_furniture(track.furniture, emit)
		_trees(track.furniture, emit)
	if track.structures != null:
		_crossings(track.structures, emit)


func _ground(track: RaceTrack, emit: Callable) -> void:
	var terrain := track.get_node_or_null("Terrain")
	if terrain != null:
		# Skip distant tiles beyond the trace range. Preserve the original
		# tessellation near the road to avoid false blockers on banked turns.
		var area := track.bounds.grow(96.0)
		for tile: MeshInstance3D in terrain.get_children():
			var box := tile.mesh.get_aabb()
			if area.intersects(Rect2(box.position.x, box.position.z, box.size.x, box.size.z)):
				_surface(tile, GRASS, emit)
	else:
		for child in track.get_children():
			if child is MeshInstance3D and child.mesh is PlaneMesh:
				_surface(child, GRASS, emit)
	var ground := track.surfaces
	if ground == null:
		return
	for key in ["Road", "PitLane"]:
		var node := ground.get_node_or_null(key) as MeshInstance3D
		if node != null:
			_surface(node, ASPHALT, emit)
	if ground.has_node("Curbs"):
		_kerbs(ground, emit)


func _surface(node: MeshInstance3D, color: Color, emit: Callable) -> void:
	var poses: Array[Transform3D] = [node.global_transform]
	for s in node.mesh.get_surface_count():
		var a := node.mesh.surface_get_arrays(s)
		emit.call(a[Mesh.ARRAY_VERTEX], a[Mesh.ARRAY_INDEX], color, GROUND, poses)


## Sample one cross-section per painted block instead of tracing the full
## ribbed mesh. Use the same native height and layer lookups as the road.
func _kerbs(ground: TrackSurfaces, emit: Callable) -> void:
	var columns := PackedFloat64Array()
	var n := TrackSurfaces.CURB_COLUMNS
	for k: int in [0, roundi(n * 0.3), roundi(n * 0.9), n, n]:
		var across := float(k) / TrackSurfaces.CURB_COLUMNS
		var offset := RaceTrack.HALF_WIDTH + across * RaceTrack.CURB_WIDTH
		columns.append_array([across, offset, ground._kerb_profile[k]])
	var vertices := PackedVector3Array()
	var halves := [PackedInt32Array(), PackedInt32Array()]
	for run: Array in ground._curb_runs():
		var start := ground.s_at_fi(run[0] - 0.5)
		var length := ground.s_at_fi(run[1] - 0.5) - start
		var blocks := maxi(1, roundi(length / TrackSurfaces.CURB_BLOCK))
		var centres := PackedVector3Array()
		var sides := PackedVector3Array()
		var rows := PackedFloat64Array()
		for k in blocks + 1:
			var s := length * k / blocks
			var fi := ground.fi_at_s(start + s)
			var frame := ground.frame_at_fi(fi)
			centres.append(frame[0])
			sides.append(frame[1])
			rows.append_array([s, fi, 0.0 if k == 0 or k == blocks else 1.0])
		for side in [-1, 1]:
			var strip := ground.track.native.curb_strip(centres, sides, rows, columns,
					side * length, TrackSurfaces.ROAD_LIFT, TrackSurfaces.CURB_SKIRT, vertices.size())
			vertices.append_array(strip[0])
			var indices: PackedInt32Array = strip[4]
			var stride := indices.size() / blocks
			for k in blocks:
				halves[k % 2].append_array(indices.slice(k * stride, (k + 1) * stride))
	var poses: Array[Transform3D] = [ground.global_transform]
	for i in 2:
		if not halves[i].is_empty():
			emit.call(vertices, halves[i], WHITE if i == 0 else RED, GROUND, poses)


func _furniture(f: TrackFurniture, emit: Callable) -> void:
	var groups := {}
	var world := f.global_transform
	for list: Array in [f.items, f.board_items]:
		for item: Array in list:
			var asset: String = item[0]
			if not groups.has(asset):
				var transforms: Array[Transform3D] = []
				groups[asset] = transforms
			groups[asset].append(world * item[2])
	for asset: String in groups:
		# The far tyre stack still has individual round tyres. Use the middle
		# mesh for rail profiles, catch fence posts and the venue architecture.
		var far := asset.begins_with("tyre_wall") or FurnitureCatalog.kind(asset) == "paddock"
		var mesh := FurnitureCatalog.lod(asset, 2 if far else 1)
		if mesh != null:
			_asset(mesh, groups[asset], emit)


func _asset(mesh: Mesh, poses: Array[Transform3D], emit: Callable) -> void:
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		var key := mat.resource_name if mat != null else ""
		if key in ["env_fence", "env_contact", "env_glass", "env_glass_rail", "env_glass_room",
				"env_transporter_glass", "env_frond", "env_grass"]:
			continue
		var arrays := mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if key in ["env_buildings", "env_barriers", "env_signage"] and not idx.is_empty():
			_atlas(key, v, idx, arrays[Mesh.ARRAY_TEX_UV], poses, emit)
		elif key in ["lamp_lens", "env_emissive"]:
			emit.call(v, idx, Color(0.91, 0.95, 1.0), LIGHT, poses)
		else:
			emit.call(v, idx, CONCRETE, DIFFUSE, poses)


## Region boundaries come from art/env/scripts/atlas_layout.py. Preserve the
## different responses of rubber, steel, paint and concrete without reading
## back entire 4K albedo maps or tracing through transparent materials.
func _atlas(atlas: String, vertices: PackedVector3Array, idx: PackedInt32Array,
		uv: PackedVector2Array, poses: Array[Transform3D], emit: Callable) -> void:
	var groups := {}
	var belt := AABB()
	var offset := INF
	for i in range(0, idx.size(), 3):
		var p := (uv[idx[i]] + uv[idx[i + 1]] + uv[idx[i + 2]]) / 3.0
		if atlas == "env_barriers" and p.y >= 0.5625 and p.y < 0.75:
			if offset == INF:
				belt = AABB(vertices[idx[i]], Vector3.ZERO)
			for j in 3:
				var k := idx[i + j]
				belt = belt.expand(vertices[k])
				offset = minf(offset, uv[k].x)
			continue
		var color := _swatch(atlas, p)
		if not groups.has(color):
			groups[color] = PackedInt32Array()
		groups[color].append(idx[i])
		groups[color].append(idx[i + 1])
		groups[color].append(idx[i + 2])
	for color: Color in groups:
		emit.call(vertices, groups[color], color, METAL if color == STEEL else DIFFUSE, poses)
	if offset != INF:
		_belt(belt, offset, poses, emit)


## The LOD2 tyre wall has a flat safety belt. Each face spans two different
## paint colours. Split the front and top on the actual atlas boundaries.
func _belt(box: AABB, offset: float, poses: Array[Transform3D], emit: Callable) -> void:
	var vertices := PackedVector3Array()
	var halves := [PackedInt32Array(), PackedInt32Array()]
	# Quantized UVs at the seam can be slightly negative.
	var start := snappedf(offset * 4.0, 0.001)
	for k in range(floori(start), ceili(start + 4.0)):
		var x0 := box.position.x + maxf(0.0, k - start) * box.size.x * 0.25
		var x1 := box.position.x + minf(4.0, k + 1.0 - start) * box.size.x * 0.25
		var n := vertices.size()
		for x: float in [x0, x1]:
			vertices.append_array([Vector3(x, box.position.y, box.end.z),
					Vector3(x, box.end.y, box.end.z), Vector3(x, box.end.y, box.position.z)])
		halves[k % 2].append_array([n, n + 1, n + 3, n + 3, n + 1, n + 4,
				n + 1, n + 2, n + 4, n + 4, n + 2, n + 5])
	for i in 2:
		emit.call(vertices, halves[i], RED if i == 0 else WHITE, DIFFUSE, poses)


func _swatch(atlas: String, p: Vector2) -> Color:
	var row := int(p.y * 32.0)
	if atlas == "env_barriers":
		if row < 7:
			return STEEL
		if row >= 24:
			return CONCRETE
		return RUBBER
	if atlas == "env_signage":
		if row >= 24:
			return WHITE
		return Color(0.042, 0.059, 0.082)
	match row:
		8, 9, 10, 11, 18, 21, 26, 27:
			return Color(0.068, 0.074, 0.09)
		16, 17:
			if p.x > 0.5 and p.x < 0.532:
				return RED
			return STEEL
		20:
			return WHITE
		22, 23:
			return Color(0.058, 0.10, 0.22)
	return CONCRETE


func _crossings(structures: TrackStructures, emit: Callable) -> void:
	# Baked bends have their own local origins. Include the middle LOD
	# just once, regardless of the camera position during the build.
	for node in structures.find_children("*", "GeometryInstance3D", true, false):
		if not node.has_meta("gfx_lod") or node.get_meta("gfx_lod")[0] != TrackStructures.LOD_RANGE[0]:
			continue
		var poses: Array[Transform3D] = []
		if node is MeshInstance3D:
			poses.append(node.global_transform)
			_asset(node.mesh, poses, emit)
		elif node is MultiMeshInstance3D:
			var batch: MultiMesh = node.multimesh
			for k in batch.instance_count:
				poses.append(node.global_transform * batch.get_instance_transform(k))
			if not poses.is_empty():
				_asset(batch.mesh, poses, emit)


func _trees(f: TrackFurniture, emit: Callable) -> void:
	var layer := f.get_node_or_null("Groves")
	if layer == null:
		return
	var groups := {}
	var count := 0
	for node: MultiMeshInstance3D in layer.get_children():
		# Only the large, planted trees cast shadows. Skip ground cover
		# and distant camera-facing quads, which have no opaque volume.
		if node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		var batch := node.multimesh
		count += batch.instance_count
		if not groups.has(batch.mesh):
			groups[batch.mesh] = []
		groups[batch.mesh].append(node)
	# Thin uniformly only on very large user-drawn circuits.
	var phase := 0
	for mesh: Mesh in groups:
		var poses: Array[Transform3D] = []
		for node: MultiMeshInstance3D in groups[mesh]:
			var batch := node.multimesh
			var world := node.global_transform
			for i in batch.instance_count:
				phase += mini(MAX_TREES, count)
				if phase >= count:
					phase -= count
					poses.append(world * batch.get_instance_transform(i))
		if not poses.is_empty():
			_crown(mesh, poses, emit)


## Bark and sprays are marked with vertex alpha in groves.gd. Keep the
## actual thick limbs, then fit clusters of foliage to the branch tips.
## An opaque copy of each spray quad would block every gap between twigs.
func _crown(mesh: Mesh, poses: Array[Transform3D], emit: Callable) -> void:
	var a := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var colors: PackedColorArray = a[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var limbs := PackedInt32Array()
	var leaves := PackedInt32Array()
	var clusters := {}
	var evergreen := false
	for i in range(0, idx.size(), 3):
		var j := idx[i]
		var p := v[j]
		var q := v[idx[i + 1]]
		var r := v[idx[i + 2]]
		if colors[j].a < 0.25:
			if (q - p).cross(r - p).length_squared() > 0.000001:
				limbs.append_array(idx.slice(i, i + 3))
			continue
		# Exclude the central silhouette cards in the fir (second atlas row).
		var row := (uv[j].y + uv[idx[i + 1]].y + uv[idx[i + 2]].y) / 3.0
		if row >= 0.25 and row < 0.5:
			continue
		evergreen = evergreen or row >= 0.75
		if trace_leaves:
			leaves.append_array(idx.slice(i, i + 3))
			continue
		var c := (p + q + r) / 3.0
		var cell := Vector2i(floori(c.y * 6.0), floori(atan2(c.x, c.z) * 3.0 / PI))
		var box: AABB = clusters.get(cell, AABB(c, Vector3.ZERO))
		clusters[cell] = box.expand(p).expand(q).expand(r)
	if not limbs.is_empty():
		emit.call(v, limbs, Color(0.065, 0.048, 0.034), DIFFUSE, poses)
	if trace_leaves:
		if not leaves.is_empty():
			emit.call(v, leaves, Color.WHITE, FOLIAGE, poses, uv)
		return
	var vertices := PackedVector3Array()
	var faces := PackedInt32Array()
	for box: AABB in clusters.values():
		var c := box.get_center()
		var r := box.size * 0.42
		var base := vertices.size()
		vertices.append_array([c + Vector3.UP * r.y, c - Vector3.UP * r.y,
				c + Vector3.RIGHT * r.x, c + Vector3.BACK * r.z,
				c - Vector3.RIGHT * r.x, c - Vector3.BACK * r.z])
		for k in 4:
			var u := base + 2 + k
			var w := base + 2 + (k + 1) % 4
			faces.append_array([base, u, w, base + 1, w, u])
	if not faces.is_empty():
		var foliage := Color(0.023, 0.058, 0.038) if evergreen else CROWN
		emit.call(vertices, faces, foliage, FOLIAGE, poses)
