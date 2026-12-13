class_name TrackLights
extends Node3D

const TOWER_HEAD := Vector3(0.0, 30.8, 0.4)
const TOWER_POWER := 1000.0
const TOWER_CONE := 0.45
const POLE_SPACING := 28.0
const POLE_HEIGHT := 16.0
const POLE_SETBACK := 4.5
const POLE_POWER := 520.0
const POLE_CONE := 0.34
const ROOF_POWER := 90.0
const ROOF_SPACING := 18.0
const ROOF_HEIGHT := 13.0
const PIT_POWER := 14.0
const PIT_SPACING := 15.0
const PIT_HEIGHT := 5.2
const PIT_OUT := 2.5
const POLE_CLEAR := 2.0
const TOWER_CLEAR := 16.0
const GAP := 26.0
const CELL := 4.0
const REACH := 110.0
const SLOTS := 8
const MAX_MASTS := 255
const CAR_SPOTS := 6
const CAR_SPOT_GAIN := 0.6
const SPOT_FADE := 0.5
const LENS_DAY := 0.0
const LENS_SHARE := 0.5
const CARS := 16
const GRID := 4
const GRID_RADIUS := 8.5
const BARRIER_FADE := 3.5
const TRUSS_HEIGHT := 9.0
const TRUSS_SPACING := 16.0
const TRUSS_POWER := 40.0
const TRUSS_BACK := 0.5
const STEEL_GLOW := 0.04
const MIN_SHARE := 0.03
const TOWER_HALO := 26.0
const SHADOW_SHAFT := 0.26
const TOWER_VEIL := 0.025
const HOUSING_GLOW := 0.025
const ROOF_BACK := 1.0

var furniture: TrackFurniture
var masts: Array = []
var poles: Array[Transform3D] = []
var pole_heights: Array[float] = []
var fixture_masts: Array[int] = []
var _car_spots: Array[SpotLight3D] = []
var _spot_mast := PackedInt32Array()
var _candidates: Array = []
var _cars_img: Image
var _cars_tex: ImageTexture
var _grid_img: Image
var _grid_tex: ImageTexture
var _grid_bytes := PackedByteArray()
var _grid_marked := PackedInt32Array()
var _grid_size := Vector2i.ZERO
var _strength := 0.0
var _wait := 0.0
var _lens: ShaderMaterial
var _halo: ShaderMaterial
var _steel: StandardMaterial3D
var _housing: StandardMaterial3D
var _tower_halo: ShaderMaterial
var tower_masts: Array[int] = []
var _built := false
var _mapped := false
var _map_task := -1
var _map_images: Array[Image] = []
var _map_origin := Vector2.ZERO
var _origin := Vector4(0.0, 0.0, 1.0, 0.0)
var _tint := Vector4(1.0, 1.0, 1.0, 0.0)


func _init() -> void:
	name = "TrackLights"


func build(f: TrackFurniture) -> void:
	furniture = f
	for it: Array in f.items:
		var fam := String(it[3])
		var xf: Transform3D = it[2]
		if fam == "floodlight":
			_tower_mast(xf)
		elif FurnitureCatalog.kind(fam) == "grandstand":
			var stand: Dictionary = FurnitureCatalog.STANDS[fam]
			for x: float in stand["lights"]:
				var p := xf * Vector3(x, stand["roof"], 0.6)
				_roof_mast(p, _track_point(p), ROOF_POWER)
		elif FurnitureCatalog.kind(fam) == "pit_building":
			_building_lights(xf, fam)
	_place_poles()
	_build_poles()
	_build_tower_halos()
	_cars_img = Image.create(CARS, 2, false, Image.FORMAT_RGBAF)
	_cars_tex = ImageTexture.create_from_image(_cars_img)
	RenderingServer.global_shader_parameter_set("flood_cars", _cars_tex)
	for k in CAR_SPOTS:
		var s := SpotLight3D.new()
		s.light_cull_mask = Graphics.CAR_LAYER | Graphics.WATCHED_LAYER
		s.shadow_enabled = false
		s.spot_attenuation = 2.0
		s.spot_angle_attenuation = 1.2
		s.light_specular = 0.35
		s.visible = false
		add_child(s)
		_car_spots.append(s)
	_built = true
	# The grid depends only on the track. Prepare it while the phone
	# finishes loading the venue, well before the first lighting change.
	if Graphics.mobile() and not Graphics.web():
		_map_task = WorkerThreadPool.add_task(_build_maps.bind(f.pts), false, "Floodlight maps")


func _tower_mast(xf: Transform3D) -> void:
	var f := furniture
	var i := f.track.nearest(xf.origin, -1)
	var fr := f.frame_at(f.s_at[i])
	var side: Vector3 = fr[2]
	var sd := 1 if (xf.origin - (fr[0] as Vector3)).dot(side) >= 0.0 else -1
	var back := f._barrier_back(i, sd)
	var barrier := back if back >= 0.0 else f._edge(i) + 4.0
	var toward := -side * float(sd)
	var line: Vector3 = fr[0] + side * float(sd) * barrier
	tower_masts.append(masts.size())
	_add_mast(xf * TOWER_HEAD, fr[0], TOWER_CONE, TOWER_POWER, 1.4, Vector3(toward.x, 0.0, toward.z).normalized(), line)


func _roof_mast(head: Vector3, target: Vector3, power: float) -> void:
	var toward := Vector3(target.x - head.x, 0.0, target.z - head.z).normalized()
	_add_mast(head, target, POLE_CONE, power, 1.0, toward, head - toward * ROOF_BACK)


func _track_point(p: Vector3) -> Vector3:
	var i := furniture.track.nearest(p, -1)
	return furniture.frame_at(furniture.s_at[i])[0]


func _add_mast(head: Vector3, target: Vector3, cone: float, power: float, reach: float, facing := Vector3.ZERO, line := Vector3.ZERO) -> void:
	if masts.size() >= MAX_MASTS:
		return
	masts.append([head, (target - head).normalized(), cone, power, reach, facing, line])


func _building_lights(xf: Transform3D, family: String) -> void:
	var from := 0.0
	var length := 0.0
	for b: Array in FurnitureCatalog.boxes(family):
		var size: Vector3 = b[1]
		if size.x > length:
			from = (b[0] as Vector3).x
			length = size.x
	var count := maxi(1, roundi(length / PIT_SPACING))
	for k in count:
		var x := from + (float(k) + 0.5) * length / count
		var p := xf * Vector3(x, PIT_HEIGHT, PIT_OUT)
		_add_mast(p, xf * Vector3(x, 0.0, PIT_OUT + 2.0), 0.35, PIT_POWER, 0.3)
	var roofs := maxi(1, roundi(length / ROOF_SPACING))
	for k in roofs:
		var x := from + (float(k) + 0.5) * length / roofs
		var p := xf * Vector3(x, FurnitureCatalog.PIT_ROOF.get(family, ROOF_HEIGHT), 1.0)
		_roof_mast(p, _track_point(p), ROOF_POWER)


func _place_poles() -> void:
	var f := furniture
	var taken: Array[Vector3] = []
	var towers: Array[Vector3] = []
	for it: Array in f.items:
		if String(it[1]) in ["prop", "building"]:
			taken.append((it[2] as Transform3D).origin)
		elif String(it[3]) == "floodlight":
			towers.append((it[2] as Transform3D).origin)
	var placed: Array[Vector3] = []
	for sd in [-1, 1]:
		var s := POLE_SPACING * (0.25 if sd < 0 else 0.75)
		while s < f.length():
			_try_pole(s, sd, taken, towers, placed, false)
			s += POLE_SPACING
	var s := 0.0
	while s < f.length():
		var p: Vector3 = f.frame_at(s)[0]
		var lit := false
		for m: Array in masts:
			var h: Vector3 = m[0]
			if float(m[3]) >= ROOF_POWER and Vector2(h.x - p.x, h.z - p.z).length() < GAP:
				lit = true
				break
		if not lit:
			if not _try_pole(s, 1, taken, towers, placed, true):
				_try_pole(s, -1, taken, towers, placed, true)
		s += 10.0
	_place_truss(taken)


func _place_truss(taken: Array[Vector3]) -> void:
	var f := furniture
	if f.pad.size() < 10:
		return
	var ps := int(f.pit_side)
	var from := float(f.pad[13]) + 6.0 if f.pad.size() >= 20 else float(f.pad[1]) + 30.0
	var to := float(f.pad[16]) - 6.0 if f.pad.size() >= 20 else float(f.pad[4]) - 30.0
	var runs := [[ps, from, to], [-ps, -62.0, 62.0]]
	for run: Array in runs:
		var sd: int = run[0]
		var count := maxi(1, roundi((float(run[2]) - float(run[1])) / TRUSS_SPACING))
		for k in count + 1:
			var s0: float = lerpf(run[1], run[2], float(k) / count)
			var i := f.index_at(s0)
			var fr := f.frame_at(s0)
			var side: Vector3 = fr[2]
			var lateral: float = float(f.pad[5]) + 0.25 if sd == ps else maxf(f._barrier_back(i, sd), f._edge(i) + 2.0) + TRUSS_BACK
			var base: Vector3 = fr[0] + side * float(sd) * lateral
			if _near(base, taken, 3.0) or _in_pit_wall(base):
				continue
			base.y = f.ground(PackedVector2Array([Vector2(base.x, base.z)]))[0] - 0.05
			var toward := -side * float(sd)
			var x := Vector3.UP.cross(toward).normalized()
			var xf := Transform3D(Basis(x, Vector3.UP, toward), base)
			poles.append(xf)
			pole_heights.append(TRUSS_HEIGHT)
			fixture_masts.append(masts.size())
			var head := base + Vector3(0.0, TRUSS_HEIGHT, 0.0) + toward * 0.7
			var line: Vector3 = fr[0] + side * float(sd) * (lateral - 0.3)
			_add_mast(head, fr[0] - side * float(sd) * 2.0, POLE_CONE, TRUSS_POWER, 0.8, Vector3(toward.x, 0.0, toward.z).normalized(), line)


func _in_pit_wall(p: Vector3) -> bool:
	for it: Array in furniture.items:
		if FurnitureCatalog.kind(it[3]) != "pit_wall":
			continue
		var xf: Transform3D = it[2]
		var d := p - xf.origin
		var dx := d.dot(xf.basis.x.normalized())
		if dx > -3.0 and dx < FurnitureCatalog.pit_wall_length(it[3]) + 3.0 and absf(d.dot(xf.basis.z.normalized())) < 8.0:
			return true
	return false


func _try_pole(s0: float, sd: int, taken: Array[Vector3], towers: Array[Vector3], placed: Array[Vector3], relaxed: bool) -> bool:
	var f := furniture
	for shift in [0.0, 7.0, -7.0, 14.0, -14.0]:
		var i := f.index_at(s0 + float(shift))
		if f._near_complex(f.s_rel(i), 25.0) and (sd == int(f.pit_side) or absf(f.s_rel(i)) < 60.0):
			continue
		for extra in ([0.0, 2.5, 5.0, 8.0] if relaxed else [0.0, 2.5]):
			var back := f._barrier_back(i, sd)
			var barrier := back if back >= 0.0 else f._edge(i) + 4.0
			var lateral: float = barrier + POLE_SETBACK + float(extra)
			var fr := f.frame_at(f.s_at[i])
			var side: Vector3 = fr[2]
			var base: Vector3 = fr[0] + side * float(sd) * lateral
			if f.behind_barriers(base) < POLE_CLEAR:
				continue
			if not f._free_behind(i, sd, lateral - 0.4, 0.8, 0.8):
				continue
			if _near(base, taken, 4.0) or _near(base, towers, TOWER_CLEAR) or _near(base, placed, POLE_SPACING * 0.45):
				continue
			base.y = f.ground(PackedVector2Array([Vector2(base.x, base.z)]))[0] - 0.05
			var toward := -side * float(sd)
			var x := Vector3.UP.cross(toward).normalized()
			poles.append(Transform3D(Basis(x, Vector3.UP, toward), base))
			pole_heights.append(POLE_HEIGHT)
			fixture_masts.append(masts.size())
			placed.append(base)
			var head := base + Vector3(0.0, POLE_HEIGHT, 0.0) + toward * 0.7
			var line: Vector3 = fr[0] + side * float(sd) * barrier
			_add_mast(head, fr[0] - side * float(sd) * 2.0, POLE_CONE, POLE_POWER, 1.0, Vector3(toward.x, 0.0, toward.z).normalized(), line)
			return true
	return false


func _near(p: Vector3, list: Array[Vector3], r: float) -> bool:
	for q in list:
		if Vector2(q.x - p.x, q.z - p.z).length() < r:
			return true
	return false


func _build_poles() -> void:
	if poles.is_empty():
		return
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.55, 0.57, 0.6)
	steel.metallic = 0.7
	steel.roughness = 0.45
	_steel = steel
	_steel_glow()
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.07, 0.075, 0.08)
	dark.metallic = 0.4
	dark.roughness = 0.5
	_housing = dark
	_steel_glow()
	var pole := CylinderMesh.new()
	pole.top_radius = 0.09
	pole.bottom_radius = 0.17
	pole.height = POLE_HEIGHT
	pole.radial_segments = 10
	pole.rings = 1
	pole.material = steel
	_multi(pole, Transform3D(Basis(), Vector3(0.0, POLE_HEIGHT * 0.5, 0.0)), false, true)
	var proxy := CylinderMesh.new()
	proxy.top_radius = SHADOW_SHAFT
	proxy.bottom_radius = SHADOW_SHAFT
	proxy.height = POLE_HEIGHT
	proxy.radial_segments = 6
	proxy.rings = 1
	proxy.material = steel
	_multi(proxy, Transform3D(Basis(), Vector3(0.0, POLE_HEIGHT * 0.5, 0.0)), true, true).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	var arm := BoxMesh.new()
	arm.size = Vector3(3.6, 0.14, 0.14)
	arm.material = steel
	_multi(arm, Transform3D(Basis(), Vector3(0.0, POLE_HEIGHT - 0.35, 0.25)), true)
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(28.0))
	for x in [-1.2, 0.0, 1.2]:
		var housing := BoxMesh.new()
		housing.size = Vector3(1.0, 0.7, 0.26)
		housing.material = dark
		_multi(housing, Transform3D(tilt, Vector3(x, POLE_HEIGHT, 0.55)), true)
		var lens := QuadMesh.new()
		lens.size = Vector2(0.9, 0.58)
		_lens = _lens_material() if _lens == null else _lens
		lens.material = _lens
		_multi(lens, Transform3D(tilt, Vector3(x, POLE_HEIGHT, 0.55)) * Transform3D(Basis(), Vector3(0.0, 0.0, 0.135)), false)
	var halo := QuadMesh.new()
	halo.size = Vector2(3.2, 3.2)
	_halo = _halo_material()
	halo.material = _halo
	var hxf: Array = []
	var hc: Array[Color] = []
	for mi_k in fixture_masts:
		# Long drawn tracks can have more poles than MAX_MASTS; the extras stay dark.
		if mi_k >= masts.size():
			continue
		var m: Array = masts[mi_k]
		var aim: Vector3 = m[1]
		hxf.append(Transform3D(Basis(), m[0]))
		hc.append(Color(aim.x * 0.5 + 0.5, aim.y * 0.5 + 0.5, aim.z * 0.5 + 0.5, 1.0))
	var mi := _multi_xf(halo, hxf, false, hc)
	mi.set_meta("halo", true)


func _multi(mesh: Mesh, local: Transform3D, shadow: bool, shaft := false) -> MultiMeshInstance3D:
	var xfs: Array = []
	for k in poles.size():
		var h := pole_heights[k]
		var l := local
		if shaft:
			l = Transform3D(local.basis.scaled(Vector3(1.0, h / POLE_HEIGHT, 1.0)), Vector3(local.origin.x, h * 0.5, local.origin.z))
		else:
			l.origin.y += h - POLE_HEIGHT
		xfs.append(poles[k] * l)
	return _multi_xf(mesh, xfs, shadow)


func _multi_xf(mesh: Mesh, xfs: Array, shadow: bool, custom: Array[Color] = []) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = not custom.is_empty()
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for k in xfs.size():
		mm.set_instance_transform(k, xfs[k])
		if not custom.is_empty():
			mm.set_instance_custom_data(k, custom[k])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _lens_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://scripts/world/flood_lens.gdshader")
	return m


func _build_tower_halos() -> void:
	if tower_masts.is_empty():
		return
	var q := QuadMesh.new()
	q.size = Vector2(TOWER_HALO, TOWER_HALO)
	_tower_halo = _halo_material()
	_tower_halo.set_shader_parameter("core_weight", 0.0)
	_tower_halo.set_shader_parameter("veil_weight", TOWER_VEIL)
	_tower_halo.set_shader_parameter("veil_falloff", 6.0)
	_tower_halo.set_shader_parameter("lift", 3.0)
	_tower_halo.set_shader_parameter("facing_power", 2.0)
	q.material = _tower_halo
	var xfs: Array = []
	var cs: Array[Color] = []
	for k in tower_masts:
		if k >= masts.size():
			continue
		var m: Array = masts[k]
		var aim: Vector3 = m[1]
		xfs.append(Transform3D(Basis(), m[0]))
		cs.append(Color(aim.x * 0.5 + 0.5, aim.y * 0.5 + 0.5, aim.z * 0.5 + 0.5, 1.0))
	var mi := _multi_xf(q, xfs, false, cs)
	mi.set_meta("halo", true)


func _halo_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://scripts/world/flood_halo.gdshader")
	return m


# Worker input is the packed point array and the now immutable mast list.
# No scene nodes or renderer state are accessed until _install_maps().
func _build_maps(points: PackedVector3Array) -> void:
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in points:
		lo = lo.min(Vector2(p.x, p.z))
		hi = hi.max(Vector2(p.x, p.z))
	for m: Array in masts:
		var h: Vector3 = m[0]
		lo = lo.min(Vector2(h.x, h.z))
		hi = hi.max(Vector2(h.x, h.z))
	lo -= Vector2(REACH, REACH)
	hi += Vector2(REACH, REACH)
	var w := mini(ceili((hi.x - lo.x) / CELL), 1024)
	var h := mini(ceili((hi.y - lo.y) / CELL), 1024)
	var score := PackedFloat32Array()
	score.resize(w * h * SLOTS)
	var idx := PackedByteArray()
	idx.resize(w * h * SLOTS)
	var data := Image.create(maxi(masts.size(), 1) * 3, 1, false, Image.FORMAT_RGBAF)
	for mi in masts.size():
		var m: Array = masts[mi]
		var head: Vector3 = m[0]
		var aim: Vector3 = m[1]
		var power: float = m[3]
		var facing: Vector3 = m[5]
		var line: Vector3 = m[6]
		data.set_pixel(mi * 3, 0, Color(head.x, head.y, head.z, power))
		data.set_pixel(mi * 3 + 1, 0, Color(aim.x, aim.y, aim.z, m[2]))
		data.set_pixel(mi * 3 + 2, 0, Color(facing.x, facing.z, facing.x * line.x + facing.z * line.z, BARRIER_FADE))
		var reach: float = REACH * float(m[4])
		var cx := (head.x - lo.x) / CELL
		var cz := (head.z - lo.y) / CELL
		var r := reach / CELL
		var height := maxf(head.y - points[0].y, 4.0)
		for gz in range(maxi(0, floori(cz - r)), mini(h, ceili(cz + r) + 1)):
			for gx in range(maxi(0, floori(cx - r)), mini(w, ceili(cx + r) + 1)):
				var dx := (float(gx) + 0.5 - cx) * CELL
				var dz := (float(gz) + 0.5 - cz) * CELL
				var d2 := dx * dx + dz * dz
				if d2 > reach * reach:
					continue
				var ld := Vector3(dx, -height, dz).normalized()
				if ld.dot(aim) < float(m[2]) - 0.15:
					continue
				var sc := power / (d2 + height * height)
				var base := (gz * w + gx) * SLOTS
				var worst := 0
				for k in range(1, SLOTS):
					if score[base + k] < score[base + worst]:
						worst = k
				if sc > score[base + worst]:
					score[base + worst] = sc
					idx[base + worst] = mi + 1
	var a := PackedByteArray()
	var b := PackedByteArray()
	a.resize(w * h * 4)
	b.resize(w * h * 4)
	for t in w * h:
		var cell: Array = []
		var best := 0.0
		for k in SLOTS:
			if idx[t * SLOTS + k] > 0:
				cell.append([score[t * SLOTS + k], idx[t * SLOTS + k]])
				best = maxf(best, score[t * SLOTS + k])
		cell.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) > float(y[0]))
		var n := 0
		for c: Array in cell:
			if float(c[0]) < best * MIN_SHARE:
				break
			if n < 4:
				a[t * 4 + n] = c[1]
			else:
				b[t * 4 + n - 4] = c[1]
			n += 1
	var ia := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, a)
	var ib := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, b)
	_map_images = [ia, ib, data]
	_map_origin = lo


func _install_maps() -> void:
	_mapped = true
	var size := _map_images[0].get_size()
	RenderingServer.global_shader_parameter_set("flood_map_a", ImageTexture.create_from_image(_map_images[0]))
	RenderingServer.global_shader_parameter_set("flood_map_b", ImageTexture.create_from_image(_map_images[1]))
	RenderingServer.global_shader_parameter_set("flood_masts", ImageTexture.create_from_image(_map_images[2]))
	_map_images.clear()
	_origin = Vector4(_map_origin.x, _map_origin.y, CELL, _strength)
	RenderingServer.global_shader_parameter_set("flood_params", _origin)
	_grid_size = Vector2i(ceili(size.x / float(GRID)), ceili(size.y / float(GRID)))
	_grid_bytes.resize(_grid_size.x * _grid_size.y * 2)
	_grid_bytes.fill(0)
	_grid_marked.clear()
	_grid_img = Image.create_from_data(_grid_size.x, _grid_size.y, false, Image.FORMAT_RG8, _grid_bytes)
	_grid_tex = ImageTexture.create_from_image(_grid_img)
	RenderingServer.global_shader_parameter_set("flood_grid", _grid_tex)


## True when the floodlights are on, and with them the spots that follow the cars.
func lit() -> bool:
	return _strength > 0.0


func set_preset(p: SkyPreset) -> void:
	_strength = p.flood_energy
	if _strength > 0.0 and not _mapped and _map_task < 0:
		_build_maps(furniture.pts)
		_install_maps()
	var c := p.flood_color
	_tint = Vector4(c.r, c.g, c.b, 0.0)
	RenderingServer.global_shader_parameter_set("flood_tint", _tint)
	_origin.w = _strength if _mapped else 0.0
	RenderingServer.global_shader_parameter_set("flood_params", _origin)
	if _lens != null:
		_lens.set_shader_parameter("energy", p.lamp_energy * LENS_SHARE if _strength > 0.0 else LENS_DAY)
		_lens.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))
	for hm: ShaderMaterial in [_halo, _tower_halo]:
		if hm != null:
			hm.set_shader_parameter("energy", p.halo_energy if _strength > 0.0 else 0.0)
			hm.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))
			hm.set_shader_parameter("fog", Vector3(p.fog_density, p.fog_depth_begin, p.fog_depth_end))
	for n in get_children():
		if n.has_meta("halo"):
			(n as Node3D).visible = _strength > 0.0
	for s in _car_spots:
		s.light_color = c
		s.visible = false
	_spot_mast.clear()
	_candidates.clear()
	_steel_glow()
	_wait = 0.0


func _steel_glow() -> void:
	if _steel == null:
		return
	# A black emission keeps the same material variant on daylight switches.
	var light := Color(_tint.x, _tint.y, _tint.z) if _strength > 0.0 else Color.BLACK
	_steel.emission_enabled = true
	_steel.emission = light * STEEL_GLOW
	if _housing != null:
		_housing.emission_enabled = true
		_housing.emission = light * HOUSING_GLOW


func _exit_tree() -> void:
	if _map_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_map_task)
		_map_task = -1
	RenderingServer.global_shader_parameter_set("flood_params", Vector4(0.0, 0.0, 1.0, 0.0))


func _process(delta: float) -> void:
	if _map_task >= 0:
		if not WorkerThreadPool.is_task_completed(_map_task):
			return
		WorkerThreadPool.wait_for_task_completion(_map_task)
		_map_task = -1
		_install_maps()
	if not _built or _strength <= 0.0:
		return
	_update_cars()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var at := cam.global_position
	_wait -= delta
	if _wait <= 0.0 or _candidates.is_empty():
		_wait = 0.3
		var order := range(masts.size())
		order.sort_custom(func(a: int, b: int) -> bool: return _mast_key(a, at) < _mast_key(b, at))
		_candidates = order.slice(0, CAR_SPOTS + 6)
	_place_spots(at)


func _mast_key(i: int, at: Vector3) -> float:
	return at.distance_squared_to(masts[i][0]) * 1000.0 / float(masts[i][3])


func _place_spots(at: Vector3) -> void:
	var ranked := _candidates.duplicate()
	ranked.sort_custom(func(a: int, b: int) -> bool: return _mast_key(a, at) < _mast_key(b, at))
	var n := mini(CAR_SPOTS, ranked.size())
	var cut := _mast_key(ranked[n], at) if ranked.size() > n else INF
	var keep := ranked.slice(0, n)
	if _spot_mast.size() != _car_spots.size():
		_spot_mast.resize(_car_spots.size())
		_spot_mast.fill(-1)
	for k in _car_spots.size():
		if not keep.has(_spot_mast[k]):
			_spot_mast[k] = -1
	for i: int in keep:
		if _spot_mast.has(i):
			continue
		var k := _spot_mast.find(-1)
		_spot_mast[k] = i
		var m: Array = masts[i]
		var head: Vector3 = m[0]
		var aim: Vector3 = m[1]
		var s := _car_spots[k]
		s.global_position = head
		s.look_at(head + aim, Vector3.UP if absf(aim.y) < 0.99 else Vector3.FORWARD)
		s.spot_angle = rad_to_deg(acos(clampf(float(m[2]), -1.0, 1.0)))
		s.spot_range = REACH * float(m[4]) * 1.3
	for k in _car_spots.size():
		var s := _car_spots[k]
		var i := _spot_mast[k]
		if i < 0:
			s.visible = false
			continue
		var w := 1.0 if is_inf(cut) else clampf((cut - _mast_key(i, at)) / (cut * SPOT_FADE), 0.0, 1.0)
		s.light_energy = float(masts[i][3]) * _strength * CAR_SPOT_GAIN * w
		s.visible = w > 0.0


func _update_cars() -> void:
	var cars: Array = furniture.cars_source.call() if furniture.cars_source.is_valid() else []
	var count := 0
	for k in _grid_marked:
		_grid_bytes[k] = 0
		_grid_bytes[k + 1] = 0
	_grid_marked.clear()
	for car in cars:
		if count >= CARS:
			break
		if car == null or not is_instance_valid(car) or not (car as Node3D).is_visible_in_tree():
			continue
		var c := car as Car
		var xf := c.get_global_transform_interpolated()
		var fwd := -xf.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		_cars_img.set_pixel(count, 0, Color(xf.origin.x, xf.origin.y - 0.3, xf.origin.z, 0.0))
		_cars_img.set_pixel(count, 1, Color(fwd.x, fwd.z, c.tuning.body_width * 0.85, c.tuning.body_length * 0.72))
		_mark_grid(xf.origin, count)
		count += 1
	_cars_tex.update(_cars_img)
	if _grid_img != null:
		_grid_img.set_data(_grid_size.x, _grid_size.y, false, Image.FORMAT_RG8, _grid_bytes)
		_grid_tex.update(_grid_img)
	if int(_tint.w) != count:
		_tint.w = float(count)
		RenderingServer.global_shader_parameter_set("flood_tint", _tint)


func _mark_grid(p: Vector3, i: int) -> void:
	if _grid_size.x == 0:
		return
	var span := _origin.z * GRID
	var x0 := maxi(floori((p.x - GRID_RADIUS - _origin.x) / span), 0)
	var x1 := mini(floori((p.x + GRID_RADIUS - _origin.x) / span), _grid_size.x - 1)
	var z0 := maxi(floori((p.z - GRID_RADIUS - _origin.y) / span), 0)
	var z1 := mini(floori((p.z + GRID_RADIUS - _origin.y) / span), _grid_size.y - 1)
	var bit := 1 << (i & 7)
	var lane := i >> 3
	for gz in range(z0, z1 + 1):
		for gx in range(x0, x1 + 1):
			var k := (gz * _grid_size.x + gx) * 2
			if _grid_bytes[k] == 0 and _grid_bytes[k + 1] == 0:
				_grid_marked.append(k)
			_grid_bytes[k + lane] = _grid_bytes[k + lane] | bit
