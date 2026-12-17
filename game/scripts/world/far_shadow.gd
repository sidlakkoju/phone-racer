class_name FarShadow
extends Node
## The web's baked far shadow: where the sun's live shadow fades out (150-200 m
## from the camera, Graphics.shadow_fade), the static scenery's shadow on the
## ground comes from a depth map drawn once from the sun.
##
## The bake draws the static casters (the track's furniture, structures,
## stand-ins, lights and terrain caster, and the playground's pieces; never a
## car) into a map seen from the sun. It leaves out what the far ground wouldn't
## show: a caster whose visibility range ends before the far shadow starts (the
## near levels of a furniture LOD chain, signs, small props: the live shadow
## loses them at that range too), and one narrower than THIN texels across the
## sun (a floodlight's arm, a rail), whose shadow the map can only hold as dots
## that crawl as the camera moves. Each texel keeps the depth of the nearest
## caster, packed into two 8-bit channels. It runs in a world of
## its own (RenderingServer instances of the casters' meshes and multimeshes
## with the bake material, far_shadow_bake.gdshader), a tile of TILE texels a
## frame, each read back into one RG8 image that the ground's shaders read
## (far_shadow.gdshaderinc). The map is fitted to the casters: turned about the
## sun's axis to the smallest rectangle that holds them.
##
## It bakes when the scene is ready and again when the sun moves (a lighting
## preset) or the tier changes the casters, behind the loading card or the
## warm-up's held frame (DriveScene waits for busy()). A sun without a shadow
## (night, the FrameGuard's last level) turns it off. Keep both daylight maps
## for this track so switching back doesn't stall WebGL reading the tiles again.
##
## Each frame it hands the ground's materials where the live shadow fades
## (the lens moves it), how much of the sun the shade keeps out
## (sun.shadow_opacity, Graphics.shadow_opacity) and the sky preset's sky light
## against its sun (Graphics.far_shadow_sky), so the far shade takes over from
## the near one without a seam.

const BAKE_SHADER := "res://scripts/world/far_shadow_bake.gdshader"
## Texels a side of a tile, drawn in one frame.
const TILE := 2048
## Casters' depths are kept between these, so a texel with none (1) and a point
## past every caster stay apart.
const DEPTH_NEAR := 0.01
const DEPTH_FAR := 0.98
## Texels of margin round the casters.
const MARGIN := 2.0
## Instances of a multimesh measured for THIN, at most.
const SAMPLES := 16
## Degrees between the fits tried about the sun's axis.
const FIT_STEP := 1.0
## The bias's constant part, in metres along the sun.
const BIAS := 0.15
## Casters narrower than this, in the map's texels across the sun, are left out.
const THIN := 1.5
## The nearest the live shadow's fade starts, as a share of the tier's reach: the
## chase camera's widest lens (84 degrees against the fit's 68, Graphics.fit_shadows)
## pulls it in to about three quarters. Casters whose visibility range ends before
## this are left out.
const REACH_SHARE := 0.7

## Called to list the materials that take the far shadow (see receivers()).
var receivers_source := Callable()
## The roots searched for casters.
var caster_roots: Array[Node] = []
var sun: DirectionalLight3D
## The sky preset's key, for its sky-light ratio.
var sky := ""

## The map, once baked, and how it was fitted: world to map (u, v in 0..1 and
## depth in 0..1), its size in texels and a texel's size in metres.
var texture: ImageTexture
var map_u := Vector4.ZERO
var map_v := Vector4.ZERO
var map_z := Vector4.ZERO
var map_size := Vector2i.ZERO
var texel_m := 0.0
## A texel's width and height in metres (the fit isn't square).
var texel_size := Vector2.ZERO
var depth_range := 0.0
## How the last bake went, for the log and tests: casters, ms, frames, size.
var stats := {}

# At most two RG8 maps (8 MiB each on touch, 32 MiB on desktop).
var _maps := {}
var _baked_key := ""
## Counts casters_changed() calls, so the key changes with them.
var _casters := 0
var _wanted_key := ""
var _generation := 0
var _busy := false
var _pushed := {}
var _rids: Array[RID] = []
var _bake_material: ShaderMaterial


static func enabled() -> bool:
	return bool(Graphics.settings.get("far_shadow", false)) and RenderingServer.get_current_rendering_method() == "gl_compatibility"


## Texels a side of the whole map.
static func map_texels() -> int:
	return int(Graphics.settings.get("far_shadow_size", TILE))


func _init() -> void:
	name = "FarShadow"
	process_mode = Node.PROCESS_MODE_ALWAYS
	# After the lens has been set and the shadow fitted to it (Lighting.ShadowFit).
	process_priority = 101


## True while a bake is under way or due.
func busy() -> bool:
	return _busy or (_wanted_key != "" and _wanted_key != _baked_key)


## Asks for the map that goes with the sun as it is now: bakes it (over the next
## frames) if it differs from the one held, or drops the map when the sun casts no
## shadow. Cheap to call often.
func refresh() -> void:
	if sun == null or not sun.shadow_enabled:
		_wanted_key = ""
		if not _busy:
			_drop()
		return
	_wanted_key = _key()
	if _wanted_key != _baked_key and not _busy:
		if _maps.has(_wanted_key):
			_use_map(_wanted_key)
		else:
			_bake()


func _key() -> String:
	var d := -sun.global_transform.basis.z
	return "%.4f,%.4f,%.4f|%s|%d|%d" % [d.x, d.y, d.z, Graphics.tier, map_texels(), _casters]


## Bakes again for casters added since (the web builds the playground's pieces late,
## see DriveScene.playground_first).
func casters_changed() -> void:
	_maps.clear()
	_casters += 1
	refresh()


func _drop() -> void:
	_baked_key = ""
	texture = null
	_push(true)


func _process(_delta: float) -> void:
	_push(false)


## The materials that take the far shadow.
func receivers() -> Array:
	return receivers_source.call() if receivers_source.is_valid() else []


# Sets the receivers' uniforms; only what changed unless `all`.
func _push(all: bool) -> void:
	var fade := Graphics.shadow_fade(sun)
	var on := texture != null and fade != Vector2.ZERO and _baked_key == _wanted_key
	var opacity := sun.shadow_opacity if on else 0.0
	var params := {
		"far_shadow_fade": Vector4(fade.x, fade.y, opacity, Graphics.far_shadow_sky(sky)),
	}
	if all or not _pushed.has("far_shadow_map"):
		params["far_shadow_map"] = texture
		params["far_shadow_u"] = map_u
		params["far_shadow_v"] = map_v
		params["far_shadow_z"] = map_z
		var depth_per_m := (DEPTH_FAR - DEPTH_NEAR) / maxf(depth_range, 1e-3)
		params["far_shadow_texel"] = Vector4(map_size.x, map_size.y, BIAS * depth_per_m, 0.0)
		params["far_shadow_slope"] = Vector2(texel_size.x, texel_size.y) * depth_per_m
		if sun != null:
			params["far_shadow_sun"] = sun.global_transform.basis.z
	var mats := receivers()
	var fresh := mats.size() != int(_pushed.get("_count", -1))
	for key: String in params:
		if not all and not fresh and _pushed.get(key) == params[key]:
			continue
		_pushed[key] = params[key]
		for m: ShaderMaterial in mats:
			if m != null:
				m.set_shader_parameter(key, params[key])
	_pushed["_count"] = mats.size()


## Where the far shadow can first show, in metres from the camera (REACH_SHARE).
func reach() -> float:
	if sun == null:
		return 0.0
	return float(Graphics.settings.get("shadow_distance", 0.0)) * sun.directional_shadow_fade_start * REACH_SHARE


## The scene's static casters seen from `reach` metres or further:
## [base RID, world transform, world AABB, local AABB, sample world transforms]
## each (a multimesh's samples are some of its instances'). `skipped` counts the
## ones out of range.
func casters(from := 0.0, skipped: Array = []) -> Array:
	var out := []
	var out_of_range := 0
	var stack: Array[Node] = []
	for r in caster_roots:
		if is_instance_valid(r):
			stack.append(r)
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		# Cars move: they keep the live shadow only.
		if n is Car:
			continue
		for c in n.get_children():
			stack.append(c)
		var g := n as GeometryInstance3D
		if g == null or g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF or not g.is_visible_in_tree():
			continue
		if g.visibility_range_end > 0.0 and g.visibility_range_end + g.visibility_range_end_margin < from:
			out_of_range += 1
			continue
		var xf := g.global_transform
		var base := RID()
		var local := AABB()
		var samples: Array[Transform3D] = []
		if g is MeshInstance3D and (g as MeshInstance3D).mesh != null:
			base = (g as MeshInstance3D).mesh.get_rid()
			local = g.get_aabb()
			samples.append(xf)
		elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh != null:
			var mm := (g as MultiMeshInstance3D).multimesh
			if mm.instance_count == 0 or mm.mesh == null:
				continue
			base = mm.get_rid()
			local = mm.mesh.get_aabb()
			var step := maxi(mm.instance_count / SAMPLES, 1)
			for k in range(0, mm.instance_count, step):
				samples.append(xf * mm.get_instance_transform(k))
		if not base.is_valid():
			continue
		out.append([base, xf, xf * g.get_aabb(), local, samples])
	skipped.append(out_of_range)
	return out


## How wide a box is across the sun in the map's texels: the narrowest the map's
## outline of the box gets, for a map fitted as `f` (fit()) of `texels` a side.
static func texel_width(box: AABB, xf: Transform3D, f: Dictionary, texels: int) -> float:
	var pts := PackedVector2Array()
	var u: Vector4 = f.u
	var v: Vector4 = f.v
	for k in 8:
		var p := xf * box.get_endpoint(k)
		pts.append(Vector2(u.x * p.x + u.y * p.y + u.z * p.z, v.x * p.x + v.y * p.y + v.z * p.z) * texels)
	var hull := Geometry2D.convex_hull(pts)
	# The narrowest width of a convex outline lies across one of its edges.
	var best := INF
	for i in hull.size() - 1:
		var e := hull[i + 1] - hull[i]
		var n := e.length()
		if n < 1e-6:
			continue
		var across := Vector2(-e.y, e.x) / n
		var w := 0.0
		for q in hull:
			w = maxf(w, absf((q - hull[i]).dot(across)))
		best = minf(best, w)
	return best if best < INF else 0.0


## True when every sampled instance of a caster (casters()) is narrower than
## THIN texels across the sun.
static func is_thin(caster: Array, f: Dictionary, texels: int) -> bool:
	for xf: Transform3D in caster[4]:
		if texel_width(caster[3], xf, f, texels) >= THIN:
			return false
	return true


## Fits the map to the casters for a sun shining along `light` (from the sun):
## [u, v, z] as for the shader, the extent in metres (width, height) and the depth
## range in metres. Empty with no casters.
static func fit(boxes: Array, light: Vector3, texels: int) -> Dictionary:
	light = light.normalized()
	var e1 := light.cross(Vector3.UP if absf(light.y) < 0.99 else Vector3.RIGHT).normalized()
	var e2 := light.cross(e1).normalized()
	var flat := PackedVector2Array()
	var zmin := INF
	var zmax := -INF
	for box: AABB in boxes:
		for k in 8:
			var p := box.get_endpoint(k)
			flat.append(Vector2(p.dot(e1), p.dot(e2)))
			var z := p.dot(light)
			zmin = minf(zmin, z)
			zmax = maxf(zmax, z)
	if flat.is_empty():
		return {}
	var hull := Geometry2D.convex_hull(flat)
	var best := INF
	var best_a := 0.0
	var a := 0.0
	while a < 90.0:
		var r := Vector2.from_angle(deg_to_rad(a))
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for q in hull:
			var s := Vector2(q.dot(r), q.dot(Vector2(-r.y, r.x)))
			lo = lo.min(s)
			hi = hi.max(s)
		var area := (hi.x - lo.x) * (hi.y - lo.y)
		if area < best:
			best = area
			best_a = a
		a += FIT_STEP
	var r := Vector2.from_angle(deg_to_rad(best_a))
	var au := e1 * r.x + e2 * r.y
	var av := e1 * -r.y + e2 * r.x
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for q in hull:
		var s := Vector2(q.dot(r), q.dot(Vector2(-r.y, r.x)))
		lo = lo.min(s)
		hi = hi.max(s)
	var size := hi - lo
	var pad := size / float(texels) * MARGIN
	lo -= pad
	size += pad * 2.0
	var zr := maxf(zmax - zmin, 1.0)
	var zk := (DEPTH_FAR - DEPTH_NEAR) / zr
	return {
		"u": Vector4(au.x / size.x, au.y / size.x, au.z / size.x, -lo.x / size.x),
		"v": Vector4(av.x / size.y, av.y / size.y, av.z / size.y, -lo.y / size.y),
		"z": Vector4(light.x * zk, light.y * zk, light.z * zk, DEPTH_NEAR - zmin * zk),
		"size": size,
		"depth": zr,
		"angle": best_a,
	}


func _bake() -> void:
	_busy = true
	_generation += 1
	var gen := _generation
	var t0 := Time.get_ticks_usec()
	var busy_usec := 0
	# Let the scene finish placing its pieces (lights are built with the lighting).
	await get_tree().process_frame
	await get_tree().process_frame
	if gen != _generation or not is_inside_tree():
		return
	var key := _wanted_key
	if key == "" or _maps.has(key):
		_busy = false
		refresh()
		return
	var t1 := Time.get_ticks_usec()
	var light := -sun.global_transform.basis.z
	var skipped := []
	var all := casters(reach(), skipped)
	var boxes := []
	for c: Array in all:
		boxes.append(c[2])
	var texels := map_texels()
	var f := fit(boxes, light, texels)
	var list := []
	var thin := 0
	for c: Array in all:
		if is_thin(c, f, texels):
			thin += 1
		else:
			list.append(c)
	if f.is_empty():
		_busy = false
		_baked_key = key
		texture = null
		_push(true)
		return
	# A touch bake shares the GPU with the opening menu. Quarter the colour,
	# depth and readback buffers without changing the finished map.
	var tile_limit := 1024 if WebPage.touch() else TILE
	var tiles := maxi(texels / tile_limit, 1)
	var tile := texels / tiles
	if _bake_material == null:
		_bake_material = ShaderMaterial.new()
		_bake_material.shader = load(BAKE_SHADER)
	_bake_material.set_shader_parameter("bake_u", f.u)
	_bake_material.set_shader_parameter("bake_v", f.v)
	_bake_material.set_shader_parameter("bake_z", f.z)
	var rs := RenderingServer
	var scenario := rs.scenario_create()
	var cam := rs.camera_create()
	rs.camera_set_orthogonal(cam, 10.0, 0.05, 100.0)
	var vp := rs.viewport_create()
	rs.viewport_set_size(vp, tile, tile)
	rs.viewport_set_scenario(vp, scenario)
	rs.viewport_attach_camera(vp, cam)
	rs.viewport_set_transparent_background(vp, true)
	rs.viewport_set_disable_2d(vp, true)
	rs.viewport_set_msaa_3d(vp, rs.VIEWPORT_MSAA_DISABLED)
	rs.viewport_set_screen_space_aa(vp, rs.VIEWPORT_SCREEN_SPACE_AA_DISABLED)
	rs.viewport_set_positional_shadow_atlas_size(vp, 0)
	rs.viewport_set_update_mode(vp, rs.VIEWPORT_UPDATE_DISABLED)
	rs.viewport_set_active(vp, true)
	_rids = [scenario, cam, vp]
	for c: Array in list:
		var inst := rs.instance_create2(c[0], scenario)
		rs.instance_set_transform(inst, c[1])
		rs.instance_geometry_set_material_override(inst, _bake_material.get_rid())
		rs.instance_geometry_set_cast_shadows_setting(inst, rs.SHADOW_CASTING_SETTING_OFF)
		rs.instance_set_ignore_culling(inst, true)
		_rids.append(inst)
	var image := Image.create_empty(tile * tiles, tile * tiles, false, Image.FORMAT_RG8)
	busy_usec += Time.get_ticks_usec() - t1
	var frames := 0
	for t in tiles * tiles:
		var tx := t % tiles
		var ty := t / tiles
		# clip = (uv * tiles - (tx, ty)) * 2 - 1
		_bake_material.set_shader_parameter("bake_tile", Vector4(2.0 * tiles, 2.0 * tiles, -2.0 * tx - 1.0, -2.0 * ty - 1.0))
		rs.viewport_set_update_mode(vp, rs.VIEWPORT_UPDATE_ONCE)
		await rs.frame_post_draw
		frames += 1
		if gen != _generation or not is_inside_tree():
			_free_rids()
			return
		var t2 := Time.get_ticks_usec()
		var shot := rs.texture_2d_get(rs.viewport_get_texture(vp))
		if shot == null or shot.is_empty():
			push_warning("FarShadow: the bake read back nothing")
			_free_rids()
			_busy = false
			_baked_key = key
			texture = null
			_push(true)
			return
		shot.convert(Image.FORMAT_RG8)
		image.blit_rect(shot, Rect2i(0, 0, tile, tile), Vector2i(tx * tile, ty * tile))
		busy_usec += Time.get_ticks_usec() - t2
		# The next tile draws in the next frame.
		if t + 1 < tiles * tiles:
			await get_tree().process_frame
	var t3 := Time.get_ticks_usec()
	_free_rids()
	if _maps.size() >= 2:
		_maps.erase(_maps.keys()[0])
	_maps[key] = {"texture": ImageTexture.create_from_image(image), "fit": f}
	_use_map(key)
	busy_usec += Time.get_ticks_usec() - t3
	stats = {
		"casters": list.size(), "thin": thin, "out_of_range": skipped[0], "texels": map_size.x, "tiles": tiles * tiles,
		"extent": f.size, "depth": f.depth, "angle": f.angle, "texel": texel_size,
		"frames": frames, "busy_ms": busy_usec / 1000.0, "ms": (Time.get_ticks_usec() - t0) / 1000.0,
		"mb": image.get_data_size() / 1048576.0,
	}
	if OS.is_stdout_verbose() or OS.has_feature("web"):
		print("Far shadow: %d casters (left out: %d thin, %d out of range), %d px over %.0f x %.0f m (texels %.2f x %.2f m, %.0f m deep), %d tiles in %d frames, %.0f ms busy, %.0f ms in all" % [list.size(), thin, skipped[0], map_size.x, f.size.x, f.size.y, texel_size.x, texel_size.y, f.depth, tiles * tiles, frames, busy_usec / 1000.0, stats.ms])
	_busy = false
	# The sun may have moved again while this one baked.
	refresh()


func _use_map(key: String) -> void:
	_baked_key = key
	texture = _maps[key].texture
	var f: Dictionary = _maps[key].fit
	map_u = f.u
	map_v = f.v
	map_z = f.z
	map_size = texture.get_size()
	texel_size = Vector2(f.size.x / map_size.x, f.size.y / map_size.y)
	texel_m = maxf(texel_size.x, texel_size.y)
	depth_range = f.depth
	_push(true)


func _free_rids() -> void:
	# The instances first, then the viewport, camera and scenario.
	for i in range(_rids.size() - 1, -1, -1):
		RenderingServer.free_rid(_rids[i])
	_rids.clear()


func _exit_tree() -> void:
	_generation += 1
	_busy = false
	_free_rids()
