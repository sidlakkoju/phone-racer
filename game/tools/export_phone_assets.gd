extends SceneTree

const LIFT := 0.05
const TERRAIN_TEX := 2048
const TERRAIN_SIZE := 1120.0
const TERRAIN_CENTRE := Vector2(0.0, 380.0)
const GRID_NEAR := 6.0
const GRID_MID := 12.0
const FAR_REACH := 2400.0
const FAR_STEP := 200.0
const STRIP_COLUMNS := [0.0, 1.4, 3.0, 5.0, 8.0, 11.0, 14.5]
const STRIP_SAME := 20
const SINK_REACH := 15.0
const SINK := 1.0
const ROAD_TEX := 1024
const ROAD_TILE := 12.8
const ASPHALT_SIZE := 3.2
const CURB_STEP := 1.5
const CURB_A := [0.0, 0.3, 0.86, 1.0]
const FIELD_CELL := 0.5
const PAD_TILE := 20.0
const GRASS_TILE := 12.0
const JPEG_QUALITY := 0.85
const MAX_TEX := 2048
const LOD_PICK := {
	"pit_building": 1,
	"grandstand": 1,
	"start_gantry": 0,
	"pit_wall": 1,
	"floodlight": 1,
	"marshal_post": 1,
	"flag_pole": 1,
}
const STAND_IN_CLASSES := ["barrier", "tyres", "armco"]
const SKIP_MATERIALS := ["env_fence"]

var out_dir := ""
var _hinges := {}
var _textures := {}
var _materials := {}
var _means := {}
var _noise: Image
var _noise_size := Vector2i.ONE


class Batch:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()

	func tris() -> int:
		return idx.size() / 3

	func add_vertex(p: Vector3, uv: Vector2, n := Vector3.ZERO) -> int:
		verts.append(p)
		uvs.append(uv)
		normals.append(n)
		return verts.size() - 1

	func tri(a: int, b: int, c: int) -> void:
		idx.append_array([a, b, c])

	func quad(a: int, b: int, c: int, d: int) -> void:
		idx.append_array([a, b, c, a, c, d])

	func add_arrays(arrays: Array, xf: Transform3D) -> void:
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nrm = arrays[Mesh.ARRAY_NORMAL]
		var uv = arrays[Mesh.ARRAY_TEX_UV]
		var ind = arrays[Mesh.ARRAY_INDEX]
		var nb := xf.basis.inverse().transposed()
		var base := verts.size()
		for i in v.size():
			verts.append(xf * v[i])
			normals.append((nb * nrm[i]).normalized() if nrm != null else Vector3.ZERO)
			uvs.append(uv[i] if uv != null else Vector2.ZERO)
		var flip := xf.basis.determinant() < 0.0
		if ind == null:
			ind = PackedInt32Array(range(v.size()))
		for t in range(0, ind.size(), 3):
			if flip:
				idx.append_array([base + ind[t], base + ind[t + 2], base + ind[t + 1]])
			else:
				idx.append_array([base + ind[t], base + ind[t + 1], base + ind[t + 2]])

	func fill_normals() -> void:
		var acc := PackedVector3Array()
		acc.resize(verts.size())
		var need := false
		for i in normals.size():
			if normals[i] == Vector3.ZERO:
				need = true
				break
		if not need:
			return
		for t in range(0, idx.size(), 3):
			var a := verts[idx[t]]
			var fn := (verts[idx[t + 2]] - a).cross(verts[idx[t + 1]] - a)
			for j in 3:
				acc[idx[t + j]] += fn
		for i in normals.size():
			if normals[i] == Vector3.ZERO:
				normals[i] = acc[i].normalized() if acc[i].length_squared() > 0.0 else Vector3.UP

	func to_mesh(material: Material) -> ArrayMesh:
		fill_normals()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, material)
		return mesh


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	for arg in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if arg.begins_with("OUT="):
			out_dir = arg.substr(4)
	if out_dir == "":
		push_error("export_phone_assets: set OUT=<dir>")
		quit(2)
		return
	out_dir = out_dir.simplify_path()
	if not out_dir.is_absolute_path():
		out_dir = OS.get_environment("PWD").path_join(out_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	_noise = _image(TrackSurfaces.LITE_DIR + "/noise.webp")
	_noise_size = _noise.get_size()
	var track := RaceTrack.new()
	track.name = "RaceTrack"
	get_root().add_child(track)
	var tracks := []
	for e: Dictionary in TrackCatalog.TRACKS:
		var id: String = e["id"]
		var root := _build_circuit(track) if id == "circuit" else _build_playground()
		var tris := _count_tris(root)
		var path := out_dir.path_join("track_%s.glb" % id)
		var err := _write_glb(root, path)
		root.free()
		if err != OK:
			push_error("export_phone_assets: writing %s failed (%d)" % [path, err])
			quit(1)
			return
		print("export_phone_assets: %s %d triangles, %.1f MB" % [path.get_file(), tris, FileAccess.get_file_as_bytes(path).size() / 1048576.0])
		var s := TrackCatalog.start(id, track)
		tracks.append({
			"id": id,
			"name": e["name"],
			"detail": TrackCatalog.detail(id, track),
			"modes": e["modes"],
			"model": "track_%s.usdz" % id,
			"start": [snappedf(s.x, 0.01), snappedf(s.y, 0.01), snappedf(s.z, 0.01)],
			"available": true,
		})
		if id == "circuit":
			tracks[-1]["grid"] = _grid_layout(track)
		elif id == "playground":
			tracks[-1]["grid"] = _start_layout(Playground.spawn_transform())
			tracks[-1]["runway"] = _start_layout(Playground.runway_start())
	var catalog := {
		"version": 1,
		"cars": _cars(),
		"tracks": tracks,
		"lighting": _lighting_names(),
		"graphics": _graphics_names(),
		"ai_levels": FrontEnd.AI_LEVELS,
	}
	var f := FileAccess.open(out_dir.path_join("catalog.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(catalog, "  ", false))
	f.close()
	print("export_phone_assets: catalog.json, done in %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	track.queue_free()
	quit(0)


func _cars() -> Array:
	var cars := []
	for i in CarCatalog.LINEUP:
		var def := CarCatalog.get_car(i)
		var info := CarStats.describe(def, true)
		var paints := []
		for p in def.paints.size():
			var c: Color = def.paints[p]
			paints.append({"name": def.paint_name(p), "rgb": [snappedf(c.r, 0.001), snappedf(c.g, 0.001), snappedf(c.b, 0.001)]})
		cars.append({
			"id": def.id,
			"name": def.name_shown(),
			"detail": info["detail"],
			"stats": info["stats"],
			"paints": paints,
			"model": "car_%s.usdz" % def.id,
			"source": _car_source(def),
			"hinges": _hinges.get(def.id, []),
			"available": CarCatalog.available(i),
		})
	return cars


func _car_source(def: CarDefinition) -> String:
	return _export_built_car(def)


func _export_built_car(def: CarDefinition) -> String:
	var tuning: CarTuning = def.factory_tuning.duplicate()
	var car := Car.new()
	car.definition = def
	car.tuning = tuning
	car.body_color = def.paint(0)
	# SceneKit supplies the floor shadow. Build the same display car as the showroom.
	car.contact_shadow = false
	get_root().add_child(car)
	for m: BaseMaterial3D in car._paint_materials:
		m.resource_name = "paint"
	if car._model != null and car._model.paint_material != null:
		car._model.paint_material.resource_name = "paint"
	# USDZ retains the hinge nodes but drops glTF extras. Record travel
	# relative to the exported pose (linked aero starts at high load).
	var hinges := []
	if car.model() != null:
		for part: Dictionary in car.model().actuators._parts:
			if part.group not in ["wing", "flap", "aero"] or not part.has("angles"):
				continue
			var axis: Vector3 = part.axis
			var low: float = part.angles.low - part.angles.high if part.group == "aero" else 0.0
			var high: float = 0.0 if part.group == "aero" else part.angles.high
			hinges.append({"name": part.node.name, "group": part.group, "low": low, "high": high,
					"axis": [axis.x, -axis.z, axis.y], "start": part.pitch_start})
	_hinges[def.id] = hinges
	var visuals := car.find_child("Visuals", false, false) as Node3D
	var root := Node3D.new()
	root.name = "car_%s" % def.id
	car.remove_child(visuals)
	var body := visuals
	body.position = Vector3(0, -tuning.ground_offset(), 0)
	root.add_child(body)
	for w: Car.Wheel in car.wheels:
		var pivot := body.get_child(car.wheels.find(w)) as Node3D
		pivot.position = w.mount - Vector3(0, tuning.rest_length - tuning.static_compression(w.front), 0)
	var path := ProjectSettings.globalize_path(out_dir.path_join("car_%s.glb" % def.id)) if out_dir.begins_with("res://") or out_dir.begins_with("user://") else out_dir.path_join("car_%s.glb" % def.id)
	_drop_hidden(root)
	_bake_tints(root)
	var err := _write_glb(root, path, "PNG")
	root.free()
	car.free()
	return path if err == OK else ""


func _drop_hidden(node: Node) -> void:
	for child in node.get_children():
		var n3 := child as Node3D
		# glTF has no shadows-only flag, so these meshes would cover the real body and wheels.
		var geometry := child as GeometryInstance3D
		var shadow_only := geometry != null and geometry.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		if (n3 != null and not n3.visible) or shadow_only:
			node.remove_child(child)
			child.free()
		else:
			_drop_hidden(child)


func _start_layout(start: Transform3D) -> Dictionary:
	var p := Vector3(start.origin.x, 0, start.origin.z)
	var f := -start.basis.z
	var eye := p - f * 9 + start.basis.x * 5 + Vector3.UP * 2.4
	var look := p + f * 4 + Vector3.UP
	return {"slots": [[p.x, p.y, p.z, f.x, f.z]], "eye": [eye.x, eye.y, eye.z], "look": [look.x, look.y, look.z], "fov": 36.0}


func _grid_layout(track: RaceTrack) -> Dictionary:
	var slots := []
	for k in 12:
		var slot := Showroom.grid_slot(track, k)
		var p: Vector3 = slot[0]
		var f: Vector3 = slot[1]
		slots.append([snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001), snappedf(f.x, 0.0001), snappedf(f.z, 0.0001)])
	var view := Showroom.grid_view(track)
	var eye: Vector3 = view[0]
	var look: Vector3 = view[1]
	return {
		"slots": slots,
		"eye": [snappedf(eye.x, 0.001), snappedf(eye.y, 0.001), snappedf(eye.z, 0.001)],
		"look": [snappedf(look.x, 0.001), snappedf(look.y, 0.001), snappedf(look.z, 0.001)],
		"fov": 42.0,
	}


func _bake_tints(root: Node) -> void:
	var baked := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s) as StandardMaterial3D
			if m == null or m.albedo_texture == null or m.albedo_color.is_equal_approx(Color.WHITE):
				continue
			if not baked.has(m):
				baked[m] = _tinted(m)
			mi.set_surface_override_material(s, baked[m])


func _tinted(m: StandardMaterial3D) -> StandardMaterial3D:
	var img := m.albedo_texture.get_image()
	if img == null:
		return m
	img = img.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	var tint := m.albedo_color
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			img.set_pixel(x, y, Color(c.r * tint.r, c.g * tint.g, c.b * tint.b, c.a * tint.a))
	var out := m.duplicate() as StandardMaterial3D
	out.albedo_texture = ImageTexture.create_from_image(img)
	out.albedo_color = Color.WHITE
	return out


func _lighting_names() -> Array:
	var out := []
	for i in Lighting.count():
		out.append(Lighting.preset_title(i))
	return out


func _graphics_names() -> Array:
	var out := []
	for t: String in Graphics.TIERS:
		out.append(t.capitalize())
	return out


func _write_glb(root: Node3D, path: String, image_format := "JPEG") -> Error:
	var doc := GLTFDocument.new()
	doc.image_format = image_format
	doc.lossy_quality = JPEG_QUALITY
	var state := GLTFState.new()
	var err := doc.append_from_scene(root, state)
	if err != OK:
		return err
	return doc.write_to_filesystem(state, path)


func _count_tris(root: Node) -> int:
	var n := 0
	for c in root.get_children():
		var mi := c as MeshInstance3D
		if mi != null and mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				n += mi.mesh.surface_get_array_index_len(s) / 3
	return n


func _add(root: Node3D, name: String, batch: Batch, material: Material) -> void:
	if batch.idx.is_empty():
		return
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = batch.to_mesh(material)
	root.add_child(mi)
	mi.owner = root


func _image(path: String) -> Image:
	var tex := load(path) as Texture2D
	var img: Image = tex.get_image() if tex != null else null
	if img == null or img.is_empty():
		img = Image.load_from_file(ProjectSettings.globalize_path(path))
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	return img


func _texture(key: String, img: Image) -> Texture2D:
	if _textures.has(key):
		return _textures[key]
	var im := img.duplicate() as Image
	im.convert(Image.FORMAT_RGB8)
	if im.get_width() > MAX_TEX or im.get_height() > MAX_TEX:
		var k := float(MAX_TEX) / maxf(im.get_width(), im.get_height())
		im.resize(maxi(1, int(im.get_width() * k)), maxi(1, int(im.get_height() * k)), Image.INTERPOLATE_LANCZOS)
	var tex := PortableCompressedTexture2D.new()
	tex.keep_compressed_buffer = true
	tex.create_from_image(im, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
	tex.resource_name = key
	_textures[key] = tex
	return tex


func _material(key: String, albedo: Color, tex: Texture2D = null, roughness := 0.85, double_sided := false) -> StandardMaterial3D:
	if _materials.has(key):
		return _materials[key]
	var m := StandardMaterial3D.new()
	m.resource_name = key
	m.albedo_color = albedo
	m.albedo_texture = tex
	m.roughness = roughness
	m.metallic = 0.0
	if double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_materials[key] = m
	return m


func _mean(key: String) -> Color:
	if _means.has(key):
		return _means[key]
	var img := _image_for_surface(key)
	img.resize(64, 64, Image.INTERPOLATE_BILINEAR)
	var acc := Color(0, 0, 0, 0)
	for y in 64:
		for x in 64:
			acc += img.get_pixel(x, y).srgb_to_linear()
	acc /= 4096.0
	_means[key] = acc
	return acc


func _image_for_surface(key: String) -> Image:
	var hd := "%s/%s.png" % [TrackSurfaces.HD_DIR, key]
	if ResourceLoader.exists(hd):
		return _image(hd)
	return _image("%s/%s.webp" % [TrackSurfaces.LITE_DIR, key])


static func _lin(r: float, g: float, b: float) -> Color:
	return Color(r, g, b).srgb_to_linear()


func _noise_at(u: float, v: float) -> Color:
	var fx := fposmod(u * _noise_size.x - 0.5, _noise_size.x)
	var fy := fposmod(v * _noise_size.y - 0.5, _noise_size.y)
	var x0 := int(fx)
	var y0 := int(fy)
	var tx := fx - x0
	var ty := fy - y0
	var x1 := (x0 + 1) % _noise_size.x
	var y1 := (y0 + 1) % _noise_size.y
	var a := _noise.get_pixel(x0, y0).lerp(_noise.get_pixel(x1, y0), tx)
	var b := _noise.get_pixel(x0, y1).lerp(_noise.get_pixel(x1, y1), tx)
	return a.lerp(b, ty)


func _noise_near(u: float, v: float) -> Color:
	return _noise.get_pixel(posmod(int(floorf(u * _noise_size.x)), _noise_size.x), posmod(int(floorf(v * _noise_size.y)), _noise_size.y))


func _build_circuit(track: RaceTrack) -> Node3D:
	var root := Node3D.new()
	root.name = "track_circuit"
	var field := track.native.surface_field(FIELD_CELL)
	var road_tex := _texture("road", _bake_road(true))
	var pit_tex := _texture("pit", _bake_road(false))
	var road_mat := _material("road", Color.WHITE, road_tex, 0.8)
	var pit_mat := _material("pit_lane", Color.WHITE, pit_tex, 0.8)
	_add(root, "Road", _road(track), road_mat)
	_add(root, "PitLane", _pit_lane(track), pit_mat)
	var marks := _markings(track)
	_add(root, "LinesWhite", marks[0], _material("paint_white", Color(0.86, 0.86, 0.84), null, 0.6))
	_add(root, "LinesBlack", marks[1], _material("paint_black", Color(0.03, 0.03, 0.03), null, 0.6))
	_add(root, "Curbs", _curbs(track), _material("curb", Color.WHITE, _texture("curb", _bake_curb()), 0.7))
	var terrain_tex := _texture("terrain", _bake_terrain(track, field))
	var terrain_mat := _material("terrain", Color.WHITE, terrain_tex, 0.95, true)
	_add(root, "Terrain", _terrain(track, field), terrain_mat)
	_add(root, "Verges", _verges(track, field), terrain_mat)
	_add(root, "TerrainFar", _far_ring(track), _material("grass_far", Color.WHITE, _texture("grass_tile", _bake_grass_tile()), 0.95))
	_furniture(track, root)
	return root


func _road_frame(track: RaceTrack, s_at: PackedFloat32Array, s: float) -> Array:
	var n := track.points.size()
	var t := fposmod(s, s_at[n])
	var lo := 0
	var hi := n
	while hi - lo > 1:
		var mid := (lo + hi) >> 1
		if s_at[mid] <= t:
			lo = mid
		else:
			hi = mid
	var f := clampf((t - s_at[lo]) / maxf(s_at[lo + 1] - s_at[lo], 0.001), 0.0, 1.0)
	var p := track.points[lo].lerp(track.points[(lo + 1) % n], f)
	var tan := track.tangents[lo].lerp(track.tangents[(lo + 1) % n], f).normalized()
	return [p, tan.cross(Vector3.UP).normalized(), float(lo) + f]


func _flat_points(track: RaceTrack, flat: PackedVector2Array) -> PackedFloat64Array:
	return track.native.heights_at(flat)


func _road(track: RaceTrack) -> Batch:
	var b := Batch.new()
	var n := track.points.size()
	var s_at := track.surfaces.s_at
	var hw := RaceTrack.HALF_WIDTH
	var cols := 5
	var flat := PackedVector2Array()
	for r in n + 1:
		var i := r % n
		var side := track.tangents[i].cross(Vector3.UP).normalized()
		for c in cols:
			var d := lerpf(-hw, hw, float(c) / (cols - 1))
			var p := track.points[i] + side * d
			flat.append(Vector2(p.x, p.z))
	var ys := _flat_points(track, flat)
	for r in n + 1:
		for c in cols:
			var k := r * cols + c
			b.add_vertex(Vector3(flat[k].x, ys[k] + TrackSurfaces.ROAD_LIFT + LIFT, flat[k].y), Vector2(float(c) / (cols - 1), s_at[r] / ROAD_TILE))
	for r in n:
		for c in cols - 1:
			var a := r * cols + c
			b.tri(a, a + cols, a + 1)
			b.tri(a + 1, a + cols, a + cols + 1)
	return b


func _pit_lane(track: RaceTrack) -> Batch:
	var b := Batch.new()
	var pad := track.native.paddock()
	if pad.size() < 10:
		return b
	var s_at := track.surfaces.s_at
	var side := pad[0]
	var entry := pad[1]
	var exit := pad[4]
	var rows := int(ceil((exit - entry) / 2.0)) + 1
	var cols := 6
	var flat := PackedVector2Array()
	for r in rows:
		var s := minf(entry + r * 2.0, exit)
		var fr := _road_frame(track, s_at, s)
		var rise := clampf(minf((s - entry) / (pad[2] - entry), (exit - s) / (exit - pad[3])), 0.0, 1.0)
		var outer := RaceTrack.HALF_WIDTH + (pad[7] - RaceTrack.HALF_WIDTH) * rise
		var inner := RaceTrack.HALF_WIDTH - 0.05
		if track.surfaces.pit.size() >= 8:
			var band := track.surfaces.pit_band(s)
			outer = maxf(band.y, band.x)
			inner = band.x - 0.05 if band.x <= RaceTrack.HALF_WIDTH + 0.01 else band.x
		for c in cols:
			var lat := lerpf(inner, outer, float(c) / (cols - 1))
			var q: Vector3 = fr[0] + fr[1] * lat * side
			flat.append(Vector2(q.x, q.z))
	var ys := _flat_points(track, flat)
	for k in flat.size():
		b.add_vertex(Vector3(flat[k].x, ys[k] + TrackSurfaces.ROAD_LIFT * 0.5 + LIFT * 0.8, flat[k].y), flat[k] / ROAD_TILE)
	for r in rows - 1:
		for c in cols - 1:
			var a := r * cols + c
			if side > 0.0:
				b.tri(a, a + cols, a + 1)
				b.tri(a + 1, a + cols, a + cols + 1)
			else:
				b.tri(a, a + 1, a + cols)
				b.tri(a + 1, a + cols + 1, a + cols)
	return b


func _road_quad(track: RaceTrack, s_at: PackedFloat32Array, b: Batch, s0: float, s1: float, d0: float, d1: float) -> void:
	var flat := PackedVector2Array()
	for corner in [[s0, d0], [s1, d0], [s1, d1], [s0, d1]]:
		var fr := _road_frame(track, s_at, corner[0])
		var q: Vector3 = fr[0] + fr[1] * float(corner[1])
		flat.append(Vector2(q.x, q.z))
	var ys := _flat_points(track, flat)
	var ids := []
	for k in 4:
		ids.append(b.add_vertex(Vector3(flat[k].x, ys[k] + TrackSurfaces.ROAD_LIFT + LIFT + 0.015, flat[k].y), Vector2.ZERO, Vector3.UP))
	b.tri(ids[0], ids[1], ids[3])
	b.tri(ids[1], ids[2], ids[3])


func _markings(track: RaceTrack) -> Array:
	var white := Batch.new()
	var black := Batch.new()
	var s_at := track.surfaces.s_at
	var length := s_at[track.points.size()]
	var hw := RaceTrack.HALF_WIDTH - 0.05
	var cells := int(round(hw * 2.0 / 0.5))
	for row in 2:
		for c in cells:
			var d0 := -hw + c * (hw * 2.0 / cells)
			var d1 := d0 + hw * 2.0 / cells
			var target := white if (row + c) % 2 == 0 else black
			_road_quad(track, s_at, target, -0.5 + row * 0.5, row * 0.5, d0, d1)
	for k in 12:
		var c := 8.0 + k * 7.5
		var lat := -2.8 if k % 2 == 0 else 2.8
		var s_box := length - c
		_road_quad(track, s_at, white, s_box + 2.6, s_box + 2.75, lat - 1.25, lat + 1.25)
		_road_quad(track, s_at, white, s_box + 1.6, s_box + 2.75, lat - 1.25, lat - 1.1)
		_road_quad(track, s_at, white, s_box + 1.6, s_box + 2.75, lat + 1.1, lat + 1.25)
	return [white, black]


func _curbs(track: RaceTrack) -> Batch:
	var b := Batch.new()
	var s_at := track.surfaces.s_at
	var cols := CURB_A.size() + 1
	for run: Array in track.surfaces._curb_runs():
		var s0: float = track.surfaces.s_at_fi(float(run[0]) - 0.5)
		var run_len: float = track.surfaces.s_at_fi(float(run[1]) - 0.5) - s0
		var steps := maxi(int(run_len / CURB_STEP), 2)
		for side_sign: float in [-1.0, 1.0]:
			var flat := PackedVector2Array()
			var along := PackedFloat32Array()
			for st in steps + 1:
				var s := s0 + run_len * st / steps
				var fr := _road_frame(track, s_at, s)
				along.append(s)
				for c in cols:
					var a: float = CURB_A[mini(c, CURB_A.size() - 1)]
					var q: Vector3 = fr[0] + fr[1] * (RaceTrack.HALF_WIDTH + a * RaceTrack.CURB_WIDTH) * side_sign
					flat.append(Vector2(q.x, q.z))
			var ys := _flat_points(track, flat)
			var base := b.verts.size()
			for st in steps + 1:
				var taper := smoothstep(0.0, run_len / maxf(roundf(run_len / TrackSurfaces.CURB_BLOCK), 1.0), minf(along[st] - s0, s0 + run_len - along[st]))
				for c in cols:
					var a: float = CURB_A[mini(c, CURB_A.size() - 1)]
					var h := TrackSurfaces.CURB_HEIGHT * smoothstep(0.0, 0.3, a) * (1.0 - 0.55 * smoothstep(0.86, 1.0, a)) * taper
					if c == cols - 1:
						h = -TrackSurfaces.CURB_SKIRT - LIFT
					var k := st * cols + c
					b.add_vertex(Vector3(flat[k].x, ys[k] + TrackSurfaces.ROAD_LIFT + LIFT + h, flat[k].y), Vector2(a, along[st] / 2.0))
			for st in steps:
				for c in cols - 1:
					var a0 := base + st * cols + c
					var d0 := a0 + cols
					if side_sign > 0.0:
						b.tri(a0, d0, a0 + 1)
						b.tri(a0 + 1, d0, d0 + 1)
					else:
						b.tri(a0, a0 + 1, d0)
						b.tri(a0 + 1, d0 + 1, d0)
	return b


func _bake_road(lines: bool) -> Image:
	var size := ROAD_TEX if lines else ROAD_TEX / 2
	var asphalt := _image_for_surface("asphalt_ar")
	var width_m := RaceTrack.HALF_WIDTH * 2.0 if lines else ROAD_TILE
	var ax := maxi(8, int(round(size * ASPHALT_SIZE / width_m)))
	var ay := maxi(8, int(round(size * ASPHALT_SIZE / ROAD_TILE)))
	asphalt.resize(ax, ay, Image.INTERPOLATE_LANCZOS)
	var tint := _lin(0.86, 0.86, 0.9) * 1.25
	var white := _lin(0.86, 0.86, 0.84)
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var hw := RaceTrack.HALF_WIDTH
	for y in size:
		for x in size:
			var c := asphalt.get_pixel(x % ax, y % ay).srgb_to_linear()
			var col := Color(c.r * tint.r, c.g * tint.g, c.b * tint.b)
			if lines:
				var d := absf((x + 0.5) / size * hw * 2.0 - hw)
				var edge := smoothstep(hw - 0.32, hw - 0.28, d) * (1.0 - smoothstep(hw - 0.07, hw - 0.03, d))
				col = col.lerp(white, edge * 0.95)
			img.set_pixel(x, y, col.linear_to_srgb())
	return img


func _bake_curb() -> Image:
	var w := 64
	var h := 256
	var asphalt := _image_for_surface("asphalt_ar")
	asphalt.resize(64, 128, Image.INTERPOLATE_LANCZOS)
	var red := Color(0.42, 0.028, 0.022)
	var white := Color(0.72, 0.72, 0.69)
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in h:
		var v := (y + 0.5) / h
		var paint := white if v < 0.5 else red
		var f := fposmod(v * 2.0, 1.0)
		var edge := smoothstep(0.0, 0.04, f) * (1.0 - smoothstep(0.96, 1.0, f))
		for x in w:
			var g := asphalt.get_pixel(x, y % 128).srgb_to_linear()
			var c := paint * (0.9 + 0.2 * g.r)
			c = c.lerp(Color(0.03, 0.03, 0.032), (1.0 - edge) * 0.5)
			img.set_pixel(x, y, Color(c.r, c.g, c.b).linear_to_srgb())
	return img


func _bake_grass_tile() -> Image:
	var size := 256
	var meadow := _image_for_surface("meadow_ar")
	meadow.resize(size, size, Image.INTERPOLATE_LANCZOS)
	var tint := _lin(0.57, 0.62, 0.45)
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in size:
		for x in size:
			var c := meadow.get_pixel(x, y).srgb_to_linear()
			img.set_pixel(x, y, Color(c.r * tint.r * 0.9, c.g * tint.g * 0.9, c.b * tint.b * 0.9).linear_to_srgb())
	return img


func _terrain_origin() -> Vector2:
	return TERRAIN_CENTRE - Vector2.ONE * TERRAIN_SIZE * 0.5


func _terrain_uv(x: float, z: float) -> Vector2:
	var o := _terrain_origin()
	return Vector2(clampf((x - o.x) / TERRAIN_SIZE, 0.0, 1.0), clampf((z - o.y) / TERRAIN_SIZE, 0.0, 1.0))


func _field_at(field: Array, x: float, z: float) -> Vector4:
	var origin: Vector4 = field[0]
	var dims: Vector2i = field[1]
	var data: PackedFloat32Array = field[2]
	var i := int(round((x - origin.x) / origin.z))
	var j := int(round((z - origin.y) / origin.z))
	if i < 0 or j < 0 or i >= dims.x or j >= dims.y:
		return Vector4(1000.0, 0.0, 0.0, 0.0)
	var k := (j * dims.x + i) * 4
	return Vector4(data[k], data[k + 1], data[k + 2], data[k + 3])


func _axis(lo: float, hi: float, near_lo: float, near_hi: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var x := lo
	while x < hi:
		out.append(x)
		var step := GRID_NEAR if x >= near_lo - GRID_MID and x < near_hi else GRID_MID
		x = minf(x + step, hi)
	out.append(hi)
	return out


func _terrain(track: RaceTrack, field: Array) -> Batch:
	var b := Batch.new()
	var o := _terrain_origin()
	var r := track.bounds
	var xs := _axis(o.x, o.x + TERRAIN_SIZE, r.position.x, r.end.x)
	var zs := _axis(o.y, o.y + TERRAIN_SIZE, r.position.y, r.end.y)
	var flat := PackedVector2Array()
	for z in zs:
		for x in xs:
			flat.append(Vector2(x, z))
	var ys := _flat_points(track, flat)
	for k in flat.size():
		var f := _field_at(field, flat[k].x, flat[k].y)
		var sink := SINK if absf(f.x) < SINK_REACH else 0.0
		b.add_vertex(Vector3(flat[k].x, ys[k] - sink, flat[k].y), _terrain_uv(flat[k].x, flat[k].y))
	var nx := xs.size()
	for j in zs.size() - 1:
		for i in nx - 1:
			var a := j * nx + i
			b.tri(a, a + 1, a + nx)
			b.tri(a + 1, a + nx + 1, a + nx)
	return b


func _verges(track: RaceTrack, field: Array) -> Batch:
	var b := Batch.new()
	var n := track.points.size()
	var cols := STRIP_COLUMNS.size()
	for side_sign: float in [-1.0, 1.0]:
		var flat := PackedVector2Array()
		var reach := PackedInt32Array()
		for i in n + 1:
			var p := track.points[i % n]
			var side := track.tangents[i % n].cross(Vector3.UP).normalized() * side_sign
			var last := 0
			for c in cols:
				var d: float = RaceTrack.HALF_WIDTH + STRIP_COLUMNS[c]
				var q := p + side * d
				flat.append(Vector2(q.x, q.z))
				var f := _field_at(field, q.x, q.z)
				var di := absi(int(round(f.y)) - (i % n))
				di = mini(di, n - di)
				if c == last and (c == 0 or (di <= STRIP_SAME and absf(f.x) < 1000.0)):
					last = c + 1
			reach.append(last)
		var ys := _flat_points(track, flat)
		var base := b.verts.size()
		for k in flat.size():
			b.add_vertex(Vector3(flat[k].x, ys[k], flat[k].y), _terrain_uv(flat[k].x, flat[k].y))
		for i in n:
			var lim := mini(reach[i], reach[i + 1])
			for c in lim - 1:
				var a := base + i * cols + c
				var d := a + cols
				if side_sign > 0.0:
					b.tri(a, d, a + 1)
					b.tri(a + 1, d, d + 1)
				else:
					b.tri(a, a + 1, d)
					b.tri(a + 1, d + 1, d)
	return b


func _far_ring(track: RaceTrack) -> Batch:
	var b := Batch.new()
	var o := _terrain_origin()
	var xs := PackedFloat32Array()
	var zs := PackedFloat32Array()
	for axis in 2:
		var lo: float = o.x if axis == 0 else o.y
		var hi := lo + TERRAIN_SIZE
		var c: float = TERRAIN_CENTRE.x if axis == 0 else TERRAIN_CENTRE.y
		var list := PackedFloat32Array()
		var v := c - FAR_REACH
		while v < lo:
			list.append(v)
			v += FAR_STEP
		var inner := 8
		for k in inner + 1:
			list.append(lerpf(lo, hi, float(k) / inner))
		v = hi + FAR_STEP
		while v < c + FAR_REACH:
			list.append(v)
			v += FAR_STEP
		list.append(c + FAR_REACH)
		if axis == 0:
			xs = list
		else:
			zs = list
	var flat := PackedVector2Array()
	for z in zs:
		for x in xs:
			flat.append(Vector2(x, z))
	var ys := _flat_points(track, flat)
	for k in flat.size():
		b.add_vertex(Vector3(flat[k].x, ys[k] - 0.05, flat[k].y), flat[k] / GRASS_TILE)
	var nx := xs.size()
	for j in zs.size() - 1:
		for i in nx - 1:
			var cx := (xs[i] + xs[i + 1]) * 0.5
			var cz := (zs[j] + zs[j + 1]) * 0.5
			if cx > o.x and cx < o.x + TERRAIN_SIZE and cz > o.y and cz < o.y + TERRAIN_SIZE:
				continue
			var a := j * nx + i
			b.tri(a, a + 1, a + nx)
			b.tri(a + 1, a + nx + 1, a + nx)
	return b


func _bake_terrain(track: RaceTrack, field: Array) -> Image:
	var size := TERRAIN_TEX
	var o := _terrain_origin()
	var mpp := TERRAIN_SIZE / size
	var hs := 512
	var hstep := TERRAIN_SIZE / hs
	var flat := PackedVector2Array()
	flat.resize(hs * hs)
	for j in hs:
		for i in hs:
			flat[j * hs + i] = Vector2(o.x + (i + 0.5) * hstep, o.y + (j + 0.5) * hstep)
	var hgt := _flat_points(track, flat)
	var slope := PackedFloat32Array()
	slope.resize(hs * hs)
	for j in hs:
		for i in hs:
			var dx := (hgt[j * hs + mini(i + 1, hs - 1)] - hgt[j * hs + maxi(i - 1, 0)]) / (2.0 * hstep)
			var dz := (hgt[mini(j + 1, hs - 1) * hs + i] - hgt[maxi(j - 1, 0) * hs + i]) / (2.0 * hstep)
			slope[j * hs + i] = 1.0 - 1.0 / sqrt(1.0 + dx * dx + dz * dz)
	var lawn := _mean("lawn_ar") * _lin(0.56, 0.62, 0.46)
	var meadow := _mean("meadow_ar") * _lin(0.57, 0.62, 0.45)
	var dry := _mean("dry_ar") * Color(0.85, 0.82, 0.7)
	var dirt := _mean("dirt_ar")
	var rock := _mean("rock_ar") * Color(0.95, 0.93, 0.9)
	var gravel := _mean("gravel_ar") * Color(1.0, 0.94, 0.86)
	var tarmac := _mean("patch_ar") * 0.9
	var asphalt := _mean("asphalt_ar") * _lin(0.86, 0.86, 0.9) * 1.25
	var turf := _lin(0.15, 0.25, 0.15)
	var turf_dirt := _lin(0.2, 0.19, 0.16)
	var runoff_a := _lin(0.56, 0.56, 0.54)
	var runoff_b := _lin(0.4, 0.2, 0.18)
	var hue_a := Color(0.92, 1.0, 0.9)
	var hue_b := Color(1.08, 1.02, 0.82)
	var mead_a := Color(0.9, 1.0, 0.92)
	var mead_b := Color(1.12, 1.03, 0.8)
	var hw := RaceTrack.HALF_WIDTH
	var curb_out := hw + RaceTrack.CURB_WIDTH
	var data := PackedByteArray()
	data.resize(size * size * 3)
	var kerbs: PackedByteArray = track.surfaces.kerbs if track.surfaces.kerbs.size() == track.curbed.size() else track.curbed
	for py in size:
		var z := o.y + (py + 0.5) * mpp
		var hj := clampi(int((py + 0.5) * hs / size), 0, hs - 1)
		for px in size:
			var x := o.x + (px + 0.5) * mpp
			var f := _field_at(field, x, z)
			var ad := absf(f.x)
			var nb := _noise_at(x * 0.0021, z * 0.0021)
			var n_lo := nb.r
			var n_mid := nb.g
			var n_hi := _noise_near(x * 0.05, z * 0.05).a
			var near := 1.0 - smoothstep(26.0 + 10.0 * n_mid, 34.0 + 12.0 * n_mid, ad)
			var col := Color(0, 0, 0)
			if near > 0.001:
				var band := fposmod((x * 0.8 + z * 0.6) / 10.0, 1.0)
				var mow := 1.0 + 0.06 * (1.0 if band < 0.5 else -1.0)
				col += lawn * hue_a.lerp(hue_b, n_lo) * (0.86 + 0.26 * n_mid) * mow * near
			if near < 0.999:
				col += meadow * mead_a.lerp(mead_b, n_lo) * (0.72 + 0.45 * n_mid) * (0.9 + 0.2 * n_hi) * (1.0 - near)
			var dw := smoothstep(0.66, 0.9, n_lo * 0.7 + n_mid * 0.45) * (1.0 - 0.75 * near) * 0.35
			if dw > 0.001:
				col = col.lerp(dry, dw)
			var sl := slope[hj * hs + clampi(int((px + 0.5) * hs / size), 0, hs - 1)]
			var rk := smoothstep(0.2, 0.34, sl + (n_mid - 0.5) * 0.18)
			var dt := smoothstep(0.8, 0.9, n_lo * 0.5 + nb.b * 0.15 + n_mid * 0.45) * (1.0 - near) * 0.45 + smoothstep(0.16, 0.26, sl + (n_hi - 0.5) * 0.1) * (1.0 - rk) * 0.6
			if dt > 0.001:
				col = col.lerp(dirt, clampf(dt * 1.6 - 0.3, 0.0, 1.0))
			if rk > 0.001:
				col = col.lerp(rock, clampf(rk * 1.5 - 0.25, 0.0, 1.0))
			if ad < 1000.0:
				var idx := clampi(int(round(f.y)), 0, kerbs.size() - 1)
				if kerbs[idx] == 1 and ad > curb_out - 0.05 and ad < curb_out + 1.5 and f.w < 0.5:
					col = turf.lerp(turf_dirt, 0.3)
				var gv := smoothstep(0.3, 0.7, f.z + (n_hi - 0.5) * 0.45)
				if gv > 0.001:
					col = col.lerp(gravel * (0.4 + 0.14 * n_mid), clampf(gv * 1.4 - 0.2, 0.0, 1.0))
				if f.w > 0.5 and f.w < 2.0:
					var u := (x * 0.6 + z * 0.8) / 1.4
					var paint := runoff_a if int(floorf(u)) % 2 == 0 else runoff_b
					col = tarmac.lerp(paint.lerp(tarmac * 1.4, 0.3), 0.75)
				if ad < hw:
					col = asphalt
			var c := col.linear_to_srgb()
			var k := (py * size + px) * 3
			data[k] = clampi(int(c.r * 255.0 + 0.5), 0, 255)
			data[k + 1] = clampi(int(c.g * 255.0 + 0.5), 0, 255)
			data[k + 2] = clampi(int(c.b * 255.0 + 0.5), 0, 255)
	return Image.create_from_data(size, size, false, Image.FORMAT_RGB8, data)


func _furniture(track: RaceTrack, root: Node3D) -> void:
	var furniture := track.furniture
	if furniture == null:
		return
	var batches := {}
	var mats := {}
	var count := {}
	for it: Array in furniture.items:
		var asset: String = it[0]
		var cls: String = it[1]
		var xf: Transform3D = it[2]
		var family: String = it[3]
		if cls in STAND_IN_CLASSES:
			var fam: String = FurnitureCatalog.COLLISION_FAMILY.get(family, family)
			var key := "barrier_" + fam
			if family == "tyre_wall_painted":
				key = "barrier_tyre_painted_%d" % (count.get(family, 0) % 2)
			count[family] = count.get(family, 0) + 1
			if not batches.has(key):
				batches[key] = Batch.new()
				var colour: Color = FurnitureCatalog.STAND_IN.get(fam, Color(0.6, 0.6, 0.6))
				if key == "barrier_tyre_painted_0":
					colour = Color(0.85, 0.12, 0.1)
				elif key == "barrier_tyre_painted_1":
					colour = Color(0.9, 0.9, 0.88)
				mats[key] = _material(key, colour, null, 0.6 if fam.begins_with("armco") else 0.85)
			for box: Array in FurnitureCatalog.boxes(fam):
				_box(batches[key], xf, box[0], box[1])
			continue
		var level: int = LOD_PICK.get(asset, LOD_PICK.get(family, 1))
		var mesh := FurnitureCatalog.lod(asset, level)
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			var src := mesh.surface_get_material(s)
			var mname := src.resource_name if src != null else ""
			if mname in SKIP_MATERIALS:
				continue
			var key := _furniture_key(mname)
			if not batches.has(key):
				batches[key] = Batch.new()
				mats[key] = _furniture_material(key, src)
			(batches[key] as Batch).add_arrays(mesh.surface_get_arrays(s), xf)
		if asset == "flag_pole":
			var cloth: Mesh = FurnitureCatalog.asset(asset).get("flag_cloth")
			if cloth != null:
				# SceneKit has no per-pole shader uniform. Bake the game's print into the UVs.
				var rect := TrackFurniture.flag_rect(count.get(asset, 0))
				count[asset] = count.get(asset, 0) + 1
				for s in cloth.get_surface_count():
					if not batches.has("flags"):
						batches["flags"] = Batch.new()
						mats["flags"] = _furniture_material("flags", cloth.surface_get_material(s))
					var arrays := cloth.surface_get_arrays(s)
					var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
					for i in uv.size():
						uv[i] = Vector2(rect.x, rect.y) + uv[i].clampf(0.002, 0.998) * Vector2(rect.z, rect.w)
					arrays[Mesh.ARRAY_TEX_UV] = uv
					(batches["flags"] as Batch).add_arrays(arrays, xf)
	var keys := batches.keys()
	keys.sort()
	for key: String in keys:
		_add(root, key.to_pascal_case(), batches[key], mats[key])


func _furniture_key(mname: String) -> String:
	match mname:
		"env_buildings":
			return "buildings"
		"env_signage":
			return "signage"
		"env_emissive", "lamp_lens":
			return "lamps"
		"env_barriers":
			return "barrier_props"
	return "props"


func _furniture_material(key: String, src: Material) -> StandardMaterial3D:
	var std := src as StandardMaterial3D
	var tex: Texture2D = null
	var colour := Color(0.7, 0.7, 0.7)
	var double := false
	if std != null:
		colour = std.albedo_color
		double = std.cull_mode == BaseMaterial3D.CULL_DISABLED
		if std.albedo_texture != null and std.albedo_texture.resource_path != "":
			tex = _texture(std.albedo_texture.resource_path.get_file().get_basename(), _image(std.albedo_texture.resource_path))
	return _material(key, colour, tex, std.roughness if std != null else 0.8, double)


func _box(b: Batch, xf: Transform3D, pos: Vector3, size: Vector3) -> void:
	var m := xf * Transform3D(Basis(), pos)
	var faces := [
		[Vector3(0, 0, 1), [Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 1, 1), Vector3(0, 1, 1)]],
		[Vector3(0, 0, -1), [Vector3(1, 0, 0), Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0)]],
		[Vector3(1, 0, 0), [Vector3(1, 0, 1), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(1, 1, 1)]],
		[Vector3(-1, 0, 0), [Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 1), Vector3(0, 1, 0)]],
		[Vector3(0, 1, 0), [Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, 0), Vector3(0, 1, 0)]],
	]
	var nb := m.basis.inverse().transposed()
	for face: Array in faces:
		var nrm: Vector3 = (nb * (face[0] as Vector3)).normalized()
		var ids := []
		for c: Vector3 in face[1]:
			ids.append(b.add_vertex(m * (c * size), Vector2(c.x, c.y), nrm))
		b.tri(ids[0], ids[2], ids[1])
		b.tri(ids[0], ids[3], ids[2])


func _build_playground() -> Node3D:
	var root := Node3D.new()
	root.name = "track_playground"
	var c := Vector2(Playground.CENTER.x, Playground.CENTER.z)
	var half := Playground.PAD_SIZE * 0.5 + Vector2(12.0, 12.0)
	var pad := Batch.new()
	_grid_quad(pad, Rect2(c - half, half * 2.0), 0.0, PAD_TILE, PAD_TILE)
	_add(root, "RoadPad", pad, _material("pad", Color.WHITE, _texture("pad", _bake_pad()), 0.92))
	var run_half := Playground.RUNWAY_WIDTH * 0.5 + Playground.RUNWAY_SHOULDER
	var run_z := c.y + Playground.RUNWAY_Z
	var run_x := Playground.RUNWAY_LENGTH * 0.5 + 70.0
	var asphalt := Batch.new()
	_grid_quad(asphalt, Rect2(c.x - run_x, run_z - run_half, run_x * 2.0, run_half * 2.0), 0.01, 50.0, 0.0)
	var taxi_top := run_z + run_half
	var taxi_bottom := c.y - half.y
	_grid_quad(asphalt, Rect2(c.x + Playground.TAXIWAY_X - Playground.TAXIWAY_WIDTH * 0.5, taxi_top, Playground.TAXIWAY_WIDTH, taxi_bottom - taxi_top), 0.005, 0.0, 0.0)
	_add(root, "Runway", asphalt, _material("runway", Color(0.16, 0.165, 0.17), null, 0.9))
	var paint := Batch.new()
	var edge := Playground.RUNWAY_WIDTH * 0.5 - 1.0
	for side: float in [-1.0, 1.0]:
		_flat_rect(paint, Rect2(c.x - Playground.RUNWAY_LENGTH * 0.5, run_z + side * edge - 0.45, Playground.RUNWAY_LENGTH, 0.9), 0.02)
	var x := -Playground.RUNWAY_LENGTH * 0.5 + 120.0
	while x < Playground.RUNWAY_LENGTH * 0.5 - 120.0:
		_flat_rect(paint, Rect2(c.x + x, run_z - 0.45, 36.0, 0.9), 0.02)
		x += 60.0
	for end: float in [-1.0, 1.0]:
		var at: float = c.x + end * (Playground.RUNWAY_LENGTH * 0.5 - 12.0) - (30.0 if end > 0.0 else 0.0)
		for k in 8:
			var z: float = run_z - edge + 3.0 + k * (edge * 2.0 - 6.0) / 7.0
			_flat_rect(paint, Rect2(at, z - 0.9, 30.0, 1.8), 0.02)
	_add(root, "RunwayPaint", paint, _material("runway_paint", Color(0.92, 0.92, 0.9), null, 0.6, true))
	var grass := Batch.new()
	_grid_quad(grass, Rect2(c.x - run_x - 300.0, run_z - 500.0, (run_x + 300.0) * 2.0, c.y + half.y + 400.0 - (run_z - 500.0)), -0.03, 200.0, GRASS_TILE)
	_add(root, "Grass", grass, _material("grass_far", Color.WHITE, _texture("grass_tile", _bake_grass_tile()), 0.95))
	for entry: Array in Playground.LAYOUT:
		_playground_piece(root, String(entry[0]), entry[1], float(entry[2]))
	return root


func _playground_piece(root: Node3D, model: String, offset: Vector3, yaw_deg: float) -> void:
	var path := "%s/%s.glb" % [Playground.MODEL_DIR, model]
	if not ResourceLoader.exists(path):
		push_warning("export_phone_assets: %s is missing" % path)
		return
	var piece := (load(path) as PackedScene).instantiate() as Node3D
	get_root().add_child(piece)
	piece.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), Playground.CENTER + offset)
	var k := 0
	for node in piece.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var n := String(mi.name).to_lower()
		if mi.mesh == null or not mi.is_visible_in_tree() or n.contains("_col_") or n.contains("_spot_"):
			continue
		var out := MeshInstance3D.new()
		out.name = "%s_%d" % [model.to_pascal_case(), k]
		out.mesh = mi.mesh
		for s in mi.mesh.get_surface_count():
			var m := mi.get_surface_override_material(s)
			if m != null:
				out.set_surface_override_material(s, m)
		root.add_child(out)
		out.owner = root
		out.transform = mi.global_transform
		k += 1
	piece.queue_free()


func _grid_quad(b: Batch, r: Rect2, y: float, step_x: float, tile: float) -> void:
	var nx := maxi(1, int(ceil(r.size.x / step_x))) if step_x > 0.0 else 1
	var base := b.verts.size()
	for i in nx + 1:
		var px := r.position.x + r.size.x * i / nx
		for pz: float in [r.position.y, r.end.y]:
			var uv := Vector2(px, pz) / tile if tile > 0.0 else Vector2.ZERO
			b.add_vertex(Vector3(px, y, pz), uv, Vector3.UP)
	for i in nx:
		var a := base + i * 2
		b.tri(a, a + 2, a + 1)
		b.tri(a + 1, a + 2, a + 3)


func _flat_rect(b: Batch, r: Rect2, y: float) -> void:
	_grid_quad(b, r, y, 0.0, 0.0)


func _bake_pad() -> Image:
	var size := 512
	var base := _lin(0.30, 0.31, 0.33)
	var line := _lin(0.86, 0.87, 0.89)
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var mpp := PAD_TILE / size
	for y in size:
		for x in size:
			var p := Vector2((x + 0.5) * mpp, (y + 0.5) * mpp)
			var gx := absf(fposmod(p.x / 2.0 - 0.5, 1.0) - 0.5) * 2.0
			var gy := absf(fposmod(p.y / 2.0 - 0.5, 1.0) - 0.5) * 2.0
			var minor := 0.18 if minf(gx, gy) < 0.03 else 0.0
			var mx := minf(p.x, PAD_TILE - p.x)
			var my := minf(p.y, PAD_TILE - p.y)
			var major := 0.55 if minf(mx, my) < 0.09 else 0.0
			var c := base.lerp(line, maxf(minor, major))
			var speckle := fposmod(sin(floorf(p.x * 4.0) * 12.9898 + floorf(p.y * 4.0) * 78.233) * 43758.5453, 1.0)
			c *= 0.96 + speckle * 0.06
			img.set_pixel(x, y, Color(c.r, c.g, c.b).linear_to_srgb())
	return img
