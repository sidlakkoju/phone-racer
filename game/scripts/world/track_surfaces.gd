class_name TrackSurfaces
extends Node3D

const HD_DIR := "res://env/hd/surfaces"
const LITE_DIR := "res://env/surfaces"
const ROAD_LIFT := 0.012
const CURB_STEP := 0.125
const CURB_COLUMNS := 10
const CURB_HEIGHT := 0.028
const CURB_RIDGE := 0.006
const CURB_TAPER := 2.5
const CURB_SKIRT := 0.08
const FIELD_CELL := 0.5
const PIT_STEP := 1.0
const PIT_COLUMNS := 24
const MATERIALS := ["asphalt", "patch", "lawn", "meadow", "dry", "dirt", "rock", "gravel", "turf"]

var track: RaceTrack
var road_material := ShaderMaterial.new()
var curb_material := ShaderMaterial.new()
var terrain_material := ShaderMaterial.new()
var data_image: Image
var data_texture: ImageTexture
var s_at := PackedFloat32Array()
var marks: TyreMarks


func _init() -> void:
	road_material.shader = load("res://scripts/world/road.gdshader")
	curb_material.shader = load("res://scripts/world/curb.gdshader")
	terrain_material.shader = load("res://scripts/world/terrain.gdshader")
	var noise := load(LITE_DIR + "/noise.webp")
	for m: ShaderMaterial in [road_material, curb_material, terrain_material]:
		m.set_shader_parameter("noise_map", noise)
		for key: String in MATERIALS:
			m.set_shader_parameter(key + "_ar", texture(key + "_ar"))
			m.set_shader_parameter(key + "_nh", texture(key + "_nh"))


static func texture(key: String) -> Texture2D:
	var hd := "%s/%s.png" % [HD_DIR, key]
	if ResourceLoader.exists(hd):
		return load(hd)
	return load("%s/%s.webp" % [LITE_DIR, key])


static func has_hd() -> bool:
	return ResourceLoader.exists("%s/asphalt_ar.png" % HD_DIR)


func build() -> void:
	var n := track.points.size()
	s_at.resize(n + 1)
	s_at[0] = 0.0
	for i in n:
		s_at[i + 1] = s_at[i] + Vector2(track.points[i].x, track.points[i].z).distance_to(Vector2(track.points[(i + 1) % n].x, track.points[(i + 1) % n].z))
	_build_data()
	_build_field()
	for m: ShaderMaterial in [road_material, curb_material, terrain_material]:
		m.set_shader_parameter("track_data", data_texture)
		m.set_shader_parameter("point_count", float(n))
		m.set_shader_parameter("track_length", s_at[n])
		m.set_shader_parameter("half_width", RaceTrack.HALF_WIDTH)
		m.set_shader_parameter("curb_width", RaceTrack.CURB_WIDTH)
	road_material.set_shader_parameter("grid_first", 8.0)
	road_material.set_shader_parameter("grid_step", 7.5)
	road_material.set_shader_parameter("grid_side", 2.8)
	road_material.set_shader_parameter("grid_slots", 12.0)
	_build_road()
	_build_pit_lane()
	_build_curbs()
	marks = TyreMarks.new()
	marks.name = "TyreMarks"
	marks.track = track
	add_child(marks)


func set_line(line: RacingLine) -> void:
	if line == null or line.line_d.size() != track.points.size():
		return
	var n := track.points.size()
	var v := line.line_v
	for i in n:
		var c := data_image.get_pixel(i, 0)
		c.r = line.line_d[i]
		var brake := 0.0
		var traction := 0.0
		if v.size() == n:
			var ds := maxf(s_at[i + 1] - s_at[i], 0.1)
			var a := (v[(i + 1) % n] * v[(i + 1) % n] - v[i] * v[i]) / (2.0 * ds)
			brake = clampf(-a / 9.8 - 0.4, 0.0, 1.0)
			traction = clampf(a / 9.8 - 0.15, 0.0, 1.0) * clampf(1.0 - v[i] / 45.0, 0.0, 1.0)
		c.b = brake
		c.a = traction
		data_image.set_pixel(i, 0, c)
	_smooth_row(0, 2, 6)
	_smooth_row(0, 3, 4)
	data_texture.update(data_image)


func _smooth_row(row: int, channel: int, radius: int) -> void:
	var n := data_image.get_width()
	var src := PackedFloat32Array()
	src.resize(n)
	for i in n:
		src[i] = data_image.get_pixel(i, row)[channel]
	for i in n:
		var acc := 0.0
		var peak := 0.0
		for k in range(-radius, radius + 1):
			var v := src[posmod(i + k, n)]
			acc += v
			peak = maxf(peak, v)
		var c := data_image.get_pixel(i, row)
		c[channel] = maxf(acc / (2 * radius + 1), peak * 0.6)
		data_image.set_pixel(i, row, c)


func _build_data() -> void:
	var n := track.points.size()
	data_image = Image.create(n, 2, false, Image.FORMAT_RGBAF)
	var zones := track.native.zones()
	for i in n:
		var k := absf(track.curvature[i])
		var corner := clampf((k - 1.0 / 300.0) * 60.0, 0.0, 1.0)
		data_image.set_pixel(i, 0, Color(0.0, 0.0, 0.0, 0.0))
		data_image.set_pixel(i, 1, Color(float(track.curbed[i]), float(zones[i * 2]), float(zones[i * 2 + 1]) - 1.0, signf(track.curvature[i]) * corner))
	data_texture = ImageTexture.create_from_image(data_image)


func _build_field() -> void:
	var f := track.native.surface_field(FIELD_CELL)
	if f.size() < 3:
		return
	var origin: Vector4 = f[0]
	var dims: Vector2i = f[1]
	var data: PackedFloat32Array = f[2]
	var img := Image.create_from_data(dims.x, dims.y, false, Image.FORMAT_RGBAF, data.to_byte_array())
	img.convert(Image.FORMAT_RGBAH)
	var tex := ImageTexture.create_from_image(img)
	terrain_material.set_shader_parameter("field", tex)
	terrain_material.set_shader_parameter("field_origin", Vector2(origin.x, origin.y))
	terrain_material.set_shader_parameter("field_size", Vector2((dims.x - 1) * origin.z, (dims.y - 1) * origin.z))
	terrain_material.set_shader_parameter("field_texel", Vector2(1.0 / dims.x, 1.0 / dims.y))


func _heights(flat: PackedVector2Array) -> PackedFloat64Array:
	if track.elevated:
		return track.native.heights_at(flat)
	var z := PackedFloat64Array()
	z.resize(flat.size())
	return z


func _build_road() -> void:
	var n := track.points.size()
	var hw := RaceTrack.HALF_WIDTH
	var cols := int(ceil(hw * 2.0 / RaceTrack.ROAD_STRIP)) + 1
	var rows := n + 1
	var flat := PackedVector2Array()
	flat.resize(rows * cols)
	for r in rows:
		var i := r % n
		var side := track.tangents[i].cross(Vector3.UP).normalized()
		for c in cols:
			var d := lerpf(-hw, hw, float(c) / (cols - 1))
			var p := track.points[i] + side * d
			flat[r * cols + c] = Vector2(p.x, p.z)
	var ys := _heights(flat)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	verts.resize(rows * cols)
	uvs.resize(rows * cols)
	uv2s.resize(rows * cols)
	for r in rows:
		for c in cols:
			var k := r * cols + c
			verts[k] = Vector3(flat[k].x, ys[k] + ROAD_LIFT, flat[k].y)
			uvs[k] = Vector2(s_at[r], lerpf(-hw, hw, float(c) / (cols - 1)))
			uv2s[k] = Vector2(float(r), 0.0)
	var mesh := _grid_mesh(verts, uvs, uv2s, rows, cols, road_material)
	var mi := MeshInstance3D.new()
	mi.name = "Road"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_pit_lane() -> void:
	var pad: PackedFloat64Array = track.native.paddock() if track.native != null and track.native.has_method("paddock") else PackedFloat64Array()
	if pad.size() < 10:
		return
	var n := track.points.size()
	var length := s_at[n]
	var side := pad[0]
	var entry := pad[1]
	var exit := pad[4]
	var rows := int(ceil((exit - entry) / PIT_STEP)) + 1
	var cols := PIT_COLUMNS
	var flat := PackedVector2Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	flat.resize(rows * cols)
	uvs.resize(rows * cols)
	uv2s.resize(rows * cols)
	var k := 0
	for r in rows:
		var s := minf(entry + r * PIT_STEP, exit)
		var t := fposmod(s, length)
		while k < n - 1 and s_at[k + 1] <= t:
			k += 1
		if s_at[k] > t:
			k = 0
			while k < n - 1 and s_at[k + 1] <= t:
				k += 1
		var f := clampf((t - s_at[k]) / maxf(s_at[k + 1] - s_at[k], 0.001), 0.0, 1.0)
		var p := track.points[k].lerp(track.points[(k + 1) % n], f)
		var tan := track.tangents[k].lerp(track.tangents[(k + 1) % n], f)
		var sd := tan.cross(Vector3.UP).normalized()
		var rise := clampf(minf((s - entry) / (pad[2] - entry), (exit - s) / (exit - pad[3])), 0.0, 1.0)
		var outer := RaceTrack.HALF_WIDTH + (pad[7] - RaceTrack.HALF_WIDTH) * rise
		for c in cols:
			var a := float(c) / (cols - 1)
			var lat := lerpf(RaceTrack.HALF_WIDTH - 0.05, outer, a if side > 0.0 else 1.0 - a)
			var d := lat * side
			var q := p + sd * d
			flat[r * cols + c] = Vector2(q.x, q.z)
			uvs[r * cols + c] = Vector2(t, d)
			uv2s[r * cols + c] = Vector2(float(k) + f, 0.0)
	var ys := _heights(flat)
	var verts := PackedVector3Array()
	verts.resize(rows * cols)
	for v in verts.size():
		verts[v] = Vector3(flat[v].x, ys[v] + ROAD_LIFT * 0.5, flat[v].y)
	var mi := MeshInstance3D.new()
	mi.name = "PitLane"
	mi.mesh = _grid_mesh(verts, uvs, uv2s, rows, cols, road_material)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	road_material.set_shader_parameter("pit_side", side)
	road_material.set_shader_parameter("pit_lane", Vector4(pad[6], pad[7], pad[2], pad[3]))


func _grid_mesh(verts: PackedVector3Array, uvs: PackedVector2Array, uv2s: PackedVector2Array, rows: int, cols: int, material: Material) -> ArrayMesh:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	for r in rows:
		for c in cols:
			var k := r * cols + c
			var a := verts[mini(r + 1, rows - 1) * cols + c] - verts[maxi(r - 1, 0) * cols + c]
			var b := verts[r * cols + mini(c + 1, cols - 1)] - verts[r * cols + maxi(c - 1, 0)]
			var nrm := b.cross(a).normalized()
			if nrm.y < 0.0:
				nrm = -nrm
			normals[k] = nrm
	var idx := PackedInt32Array()
	idx.resize((rows - 1) * (cols - 1) * 6)
	var w := 0
	for r in rows - 1:
		for c in cols - 1:
			var a := r * cols + c
			var b := a + 1
			var d := a + cols
			var e := d + 1
			idx[w] = a
			idx[w + 1] = d
			idx[w + 2] = b
			idx[w + 3] = b
			idx[w + 4] = d
			idx[w + 5] = e
			w += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	return mesh


func _curb_runs() -> Array:
	var n := track.points.size()
	var runs := []
	var start := -1
	var first := 0
	while first < n and track.curbed[first] == 1:
		first += 1
	if first == n:
		return [[0, n]]
	for k in range(first, first + n + 1):
		var i := k % n
		var on := track.curbed[i] == 1 and k < first + n
		if on and start < 0:
			start = k
		elif not on and start >= 0:
			runs.append([start, k])
			start = -1
	return runs


func _curb_height(a: float, s: float, taper: float) -> float:
	var rise := smoothstep(0.0, 0.3, a)
	var lip := 1.0 - 0.55 * smoothstep(0.86, 1.0, a)
	var ridge := 0.5 + 0.5 * cos(TAU * s / CarFeedback.CURB_RIDGE_SPACING)
	return (CURB_HEIGHT * rise * lip + CURB_RIDGE * ridge * ridge * smoothstep(0.15, 0.4, a) * (1.0 - smoothstep(0.85, 1.0, a))) * taper


func _build_curbs() -> void:
	var n := track.points.size()
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var idx := PackedInt32Array()
	var cols := CURB_COLUMNS + 2
	for run: Array in _curb_runs():
		var s0: float = s_at[int(run[0]) % n] + (s_at[n] if int(run[0]) >= n else 0.0)
		var run_len := 0.0
		for k in range(run[0], run[1]):
			run_len += s_at[k % n + 1] - s_at[k % n]
		var steps := maxi(int(run_len / CURB_STEP), 2)
		for side_sign in [-1.0, 1.0]:
			var flat := PackedVector2Array()
			flat.resize((steps + 1) * cols)
			var along := PackedFloat32Array()
			along.resize(steps + 1)
			var fidx := PackedFloat32Array()
			fidx.resize(steps + 1)
			var k := int(run[0])
			var acc := 0.0
			for st in steps + 1:
				var target := run_len * st / steps
				while k < int(run[1]) - 1 and acc + (s_at[k % n + 1] - s_at[k % n]) < target:
					acc += s_at[k % n + 1] - s_at[k % n]
					k += 1
				var seg := maxf(s_at[k % n + 1] - s_at[k % n], 0.001)
				var t := clampf((target - acc) / seg, 0.0, 1.0)
				var i0 := k % n
				var i1 := (k + 1) % n
				var p := track.points[i0].lerp(track.points[i1], t)
				var side := track.tangents[i0].lerp(track.tangents[i1], t).cross(Vector3.UP).normalized()
				along[st] = s0 + target
				fidx[st] = float(k) + t
				for c in cols:
					var a := _curb_a(c)
					var off: float = (RaceTrack.HALF_WIDTH + a * RaceTrack.CURB_WIDTH) * side_sign
					var q: Vector3 = p + side * off
					flat[st * cols + c] = Vector2(q.x, q.z)
			var ys := _heights(flat)
			var base := verts.size()
			for st in steps + 1:
				var dist_end := minf(along[st] - s0, s0 + run_len - along[st])
				var taper := smoothstep(0.0, CURB_TAPER, dist_end)
				for c in cols:
					var a := _curb_a(c)
					var kk := st * cols + c
					var h := _curb_height(clampf(a, 0.0, 1.0), along[st], taper)
					if c == cols - 1:
						h = -CURB_SKIRT
					verts.append(Vector3(flat[kk].x, ys[kk] + ROAD_LIFT + h, flat[kk].y))
					uvs.append(Vector2(along[st], clampf(a, 0.0, 1.0)))
					uv2s.append(Vector2(fidx[st], side_sign))
			for st in steps:
				for c in cols - 1:
					var a0 := base + st * cols + c
					var b0 := a0 + 1
					var d0 := a0 + cols
					var e0 := d0 + 1
					if side_sign > 0.0:
						idx.append_array([a0, d0, b0, b0, d0, e0])
					else:
						idx.append_array([a0, b0, d0, b0, e0, d0])
	if verts.is_empty():
		return
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	for t in range(0, idx.size(), 3):
		var fa := verts[idx[t]]
		var fn := (verts[idx[t + 1]] - fa).cross(verts[idx[t + 2]] - fa)
		for j in 3:
			normals[idx[t + j]] += fn
	for i in normals.size():
		normals[i] = normals[i].normalized() if normals[i].length_squared() > 0.0 else Vector3.UP
		if normals[i].y < -0.2:
			normals[i] = -normals[i]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, curb_material)
	var mi := MeshInstance3D.new()
	mi.name = "Curbs"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _curb_a(c: int) -> float:
	return clampf(float(c) / CURB_COLUMNS, 0.0, 1.0)
