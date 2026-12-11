class_name ShaderWarmup
extends Node3D
## Builds the web version's shaders before they are needed, behind a cover.
##
## WebGL (Godot's Compatibility renderer) compiles a material's shader program the
## first time it draws, and which program it needs depends on more than the material:
## whether it is a MultiMesh, which kinds of light touch it that frame (an omni, a
## spot, a spot with shadows) and scene-wide state (the sun's shadow and splits, fog).
## Each new program holds the page for a frame of 20-200 ms, more on a phone. The
## lights near the pit garages, the AI cars, the tyre marks and the racing line only
## turn up once driving, so most of these landed in the first lap.
##
## This draws every material the scene can show, once in each light context it can
## meet, on a few millimetres of geometry: a row of cells with no light, an omni, a
## spot, both, and a spot with shadows, each light black and 0.2 m across, in front of
## a camera of its own high above the world, out of reach of the scene's lights.
## Proxies go up in batches sized to keep frames short and come down two frames later,
## while something covers the picture (the page's loading screen, or the last frame
## held on screen). The materials are those of every GeometryInstance3D in the scene,
## hidden ones too, plus the catalogue's other cars, which stay loaded so their
## programs aren't freed. Materials that share a shader share its programs, so one of
## them stands for all. Which contexts a material gets follows the scene's lights:
## their kind, their cull mask, where the static ones reach (a car's lights reach
## anywhere, its beams only the playground), and whether the lighting can turn them on.
##
## Native builds compile shaders their own way, so this only runs on the web
## (PHONE_RACER_WARMUP=1 forces it, for tests).

signal finished

## Light contexts, one cell each.
enum {NONE, OMNI, SPOT, BOTH, SHADOWED, SHADOWED_OMNI, CELLS}

## Where the warm-up camera looks from: well above anything the scene's lights reach.
const EYE_AT := Vector3(0.0, 2500.0, 0.0)
const AHEAD := 3.0
const CELL_GAP := 0.5
const LIGHT_REACH := 0.2
## Proxies are scaled to about this size (m).
const PROXY_SIZE := 0.002
## Frames a batch stays up: lights pair with a new instance in the frame it appears.
const HOLD_FRAMES := 2
## A frame that compiles a program takes 20-200 ms (several times that on a slow
## phone), and nearly every proxy compiles one, so a batch starts at one proxy: it
## doubles while frames stay under FAST_USEC (programs built already draw in no time)
## and drops back to one as soon as a frame passes SLOW_USEC. Each frame then holds
## the page for at most a program or two.
const FIRST_BATCH := 1
const MAX_BATCH := 64
const FAST_USEC := 30000
const SLOW_USEC := 50000
## The plan walks the scene a slice of this long a frame.
const PLAN_SLICE_USEC := 8000
## Anything larger than this (m) is treated as reaching every light, like the tyre marks
## and racing line, whose bounds cover the whole world.
const HUGE := 5000.0

## What the last warm-up covered (see state_key); a start from the menu warms again
## when the lighting or graphics changed since.
static var warmed_key := ""
## The other catalogue cars' scenes and materials, kept so their programs stay built.
static var _kept: Array = []
## Materials the last warm-up drew, by RID, and their shaders (see shader_key), for
## tests and diagnostics.
static var planned := {}
static var planned_keys := {}

var drive: DriveScene
## 0..1 while running.
var progress := 0.0
var done := false
## Number of proxies drawn, and how many frames it took.
var proxies := 0
var frames := 0
var elapsed_usec := 0
var cars_usec := 0
var plan_usec := 0
## Jobs per light context, for the log.
var cell_jobs: Array[int] = []

var _jobs: Array = []
var _next := 0
var _batch := FIRST_BATCH
var _up: Array = []
var _cells: Array[Node3D] = []
var _rig: Node3D
var _eye: Camera3D
var _was: Camera3D
var _spares: Node3D
var _last_usec := 0
var _t0 := 0


static func enabled() -> bool:
	return OS.has_feature("web") or OS.get_environment("PHONE_RACER_WARMUP") == "1"


## The scene-wide state that decides which programs the materials need.
static func state_key() -> String:
	var d := DriveScene.current
	var light := d.race.settings.lighting if d != null and d.race != null else -1.0
	return "%d|%s|%d" % [roundi(light), Graphics.tier, Graphics.guard_shadows]


func _init() -> void:
	name = "ShaderWarmup"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_t0 = Time.get_ticks_usec()
	# Look away from the scene from the first frame: drawn as it is, the scene would
	# build all its programs in one frame (2 s and more on a slow phone, behind the
	# loading card), where the proxies build them one or two a frame.
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		_make_eye(cam)
	_run()


func _run() -> void:
	# Let the scene settle for a frame: the menu places its camera and the lighting
	# shows or hides its lights.
	await get_tree().process_frame
	if not is_inside_tree():
		return
	# The window's camera: on phones a View3D draws the 3D picture from its place.
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		_finish()
		return
	if _eye == null:
		_make_eye(cam)
	elif cam != _eye:
		# Something took the picture back in that frame (a camera made current).
		_was = cam
		_eye.make_current()
	_spares = Node3D.new()
	_spares.name = "Cars"
	_spares.visible = false
	add_child(_spares)
	var t := Time.get_ticks_usec()
	_add_other_cars()
	cars_usec = Time.get_ticks_usec() - t
	# The loading card gets a frame between the two.
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await _plan()
	if not is_inside_tree():
		return
	_build_rig()
	_last_usec = Time.get_ticks_usec()


func _process(_delta: float) -> void:
	if _rig == null or done:
		return
	var now := Time.get_ticks_usec()
	var took := now - _last_usec
	_last_usec = now
	frames += 1
	# Take down what has been up long enough.
	while not _up.is_empty() and (_up[0][0] as int) <= frames:
		for n: Node in _up[0][1]:
			n.queue_free()
		_up.pop_front()
	if _next >= _jobs.size():
		if _up.is_empty():
			_finish()
		return
	if took < FAST_USEC:
		_batch = mini(_batch * 2, MAX_BATCH)
	elif took > SLOW_USEC:
		_batch = 1
	var shown: Array[Node] = []
	var end := mini(_next + _batch, _jobs.size())
	while _next < end:
		var job: Array = _jobs[_next]
		_next += 1
		var p := _proxy(job)
		if p != null:
			_cells[job[1]].add_child(p)
			shown.append(p)
	proxies += shown.size()
	_up.append([frames + HOLD_FRAMES, shown])
	progress = float(_next) / float(maxi(_jobs.size(), 1))


func _finish() -> void:
	if done:
		return
	done = true
	progress = 1.0
	elapsed_usec = Time.get_ticks_usec() - _t0
	for entry: Array in _up:
		for n: Node in entry[1]:
			n.queue_free()
	_up.clear()
	if _rig != null:
		_rig.queue_free()
		_rig = null
	if _eye != null:
		if _eye.current and is_instance_valid(_was):
			_was.make_current()
		_eye.queue_free()
		_eye = null
	if _spares != null:
		_spares.queue_free()
		_spares = null
	warmed_key = state_key()
	finished.emit()


## The catalogue's other cars, built hidden so their materials are collected too. Their
## materials and scenes are kept for the session: a program belongs to its shader, and
## a shader nothing uses any more is freed with its programs.
func _add_other_cars() -> void:
	var shown := drive.car.definition if drive != null and drive.car != null else null
	for i in CarCatalog.count():
		var def := CarCatalog.get_car(i)
		# The player's car among them: switching away frees its model otherwise.
		if def.model_scene() != null and not _kept.has(def.model_scene()):
			_kept.append(def.model_scene())
		if def == shown or not CarCatalog.available(i):
			continue
		var c := Car.new()
		c.definition = def
		c.tuning = def.load_tuning()
		c.body_color = def.paint(0)
		c.contact_shadow = false
		c.process_mode = Node.PROCESS_MODE_DISABLED
		c.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		c.freeze = true
		c.collision_layer = 0
		c.collision_mask = 0
		_spares.add_child(c)
		Graphics.apply_car(c, false)



## One job per material and light context it can meet: [source, cell, material, mesh,
## multimesh, layers, shadows]. It takes a few frames, a slice of PLAN_SLICE_USEC each;
## plan_usec counts the time spent in it.
func _plan() -> void:
	var t := Time.get_ticks_usec()
	var lights := _lights()
	var seen := {}
	var root: Node = drive if drive != null else get_parent()
	var all := root.find_children("*", "GeometryInstance3D", true, false)
	for n in all:
		if Time.get_ticks_usec() - t > PLAN_SLICE_USEC:
			plan_usec += Time.get_ticks_usec() - t
			await get_tree().process_frame
			if not is_inside_tree():
				return
			t = Time.get_ticks_usec()
		if not is_instance_valid(n) or n == self or is_ancestor_of(n) and not _spares.is_ancestor_of(n):
			continue
		_plan_instance(n as GeometryInstance3D, lights, seen)
	cell_jobs.resize(CELLS)
	cell_jobs.fill(0)
	for j: Array in _jobs:
		cell_jobs[j[1]] += 1
	# Keep the spare cars' materials (and so their shaders) for the session.
	for n in _spares.find_children("*", "GeometryInstance3D", true, false):
		for m in _materials(n as GeometryInstance3D):
			if not _kept.has(m[0]):
				_kept.append(m[0])
	plan_usec += Time.get_ticks_usec() - t


func _plan_instance(g: GeometryInstance3D, lights: Array, seen: Dictionary) -> void:
	var layers := g.layers
	var shadows := g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var moving := _moving(g)
	var local := g.custom_aabb if g.custom_aabb.has_volume() else g.get_aabb()
	var box := g.global_transform * local
	var huge := box.get_longest_axis_size() > HUGE
	var mm: MultiMesh = (g as MultiMeshInstance3D).multimesh if g is MultiMeshInstance3D else null
	var entries := _materials(g)
	if entries.is_empty() and not (g is MeshInstance3D or g is MultiMeshInstance3D):
		# Label3D, Sprite3D and the like make their materials internally: draw a copy.
		entries = [[null, null, _signature(g)]]
	if entries.is_empty():
		return
	var kinds := _kinds(g.layers, box, moving or huge, lights)
	for e: Array in entries:
		var mat: Material = e[0]
		var key: Variant = _shader_key(mat) if mat != null else e[2]
		if mat != null:
			planned[mat.get_rid()] = true
		planned_keys[key] = true
		var tag := "%s|%d|%d" % [key, 1 if mm != null else 0, 1 if shadows else 0]
		var prev: Array = seen.get(tag, [])
		for cell in _cells_for(kinds):
			if prev.has(cell):
				continue
			prev.append(cell)
			_jobs.append([g, cell, mat, e[1], mm, layers, shadows])
		seen[tag] = prev


## [material, mesh] for each surface the instance draws, and its overlay.
func _materials(g: GeometryInstance3D) -> Array:
	var out := []
	var mesh: Mesh = null
	if g is MeshInstance3D:
		mesh = (g as MeshInstance3D).mesh
	elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh != null:
		mesh = (g as MultiMeshInstance3D).multimesh.mesh
	if mesh == null:
		return out
	if g.material_override != null:
		out.append([g.material_override, mesh])
	else:
		for i in mesh.get_surface_count():
			var m: Material = null
			if g is MeshInstance3D:
				m = (g as MeshInstance3D).get_surface_override_material(i)
			if m == null:
				m = mesh.surface_get_material(i)
			if m != null:
				out.append([m, mesh])
	if g.material_overlay != null:
		out.append([g.material_overlay, mesh])
	# A material's next pass draws with its own shader.
	for i in out.size():
		var m: Material = out[i][0].next_pass
		while m != null:
			out.append([m, mesh])
			m = m.next_pass
	return out


## Materials with the same key share a shader, and so its programs. A ShaderMaterial's
## is its shader; a BaseMaterial3D generates its shader from its modes, flags and
## features (its whole and enum properties), never from colours, amounts or textures.
var _key_of := {}


func _shader_key(m: Material) -> Variant:
	var rid := m.get_rid()
	if not _key_of.has(rid):
		_key_of[rid] = shader_key(m)
	return _key_of[rid]


static func shader_key(m: Material) -> Variant:
	if m is ShaderMaterial:
		var sh := (m as ShaderMaterial).shader
		return sh.get_rid() if sh != null else m.get_rid()
	if not (m is BaseMaterial3D):
		return m.get_rid()
	var parts := PackedStringArray([m.get_class()])
	for p: Dictionary in m.get_property_list():
		var t: int = p["type"]
		if (t == TYPE_INT or t == TYPE_BOOL) and p["usage"] & PROPERTY_USAGE_STORAGE:
			parts.append(str(m.get(p["name"])))
	return "|".join(parts)


## What decides the internal material of a Label3D or Sprite3D.
func _signature(g: GeometryInstance3D) -> String:
	var parts := [g.get_class()]
	for p in ["shaded", "double_sided", "no_depth_test", "fixed_size", "alpha_cut", "billboard", "texture_filter", "transparent"]:
		if p in g:
			parts.append(str(g.get(p)))
	return "|".join(parts)


func _under(n: Node, cls: String) -> bool:
	while n != null and n != drive:
		if n.get_class() == cls or (n.get_script() != null and n.get_script().get_global_name() == cls):
			return true
		n = n.get_parent()
	return false


## Cars, and whatever is attached to one or follows them (the planner, the racing
## line, tyre marks), can be anywhere any light reaches.
func _moving(n: Node) -> bool:
	while n != null and n != drive:
		if n is Car or n is PlannerView or n is RacingLineView or n is TyreMarks:
			return true
		n = n.get_parent()
	return false


## Where the headlight beams can shine: they only light up off the floodlit tracks, on
## the playground, so their reach is the playground's ground and what stands on it,
## grown by a beam's length. Null when there is no playground.
func _playground_reach(lights: Array[Node]) -> Variant:
	var pg: Node = drive.playground if drive != null else null
	if pg == null:
		return null
	var box := AABB()
	var any := false
	for n in pg.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		var b := g.global_transform * g.get_aabb()
		if b.get_longest_axis_size() > HUGE:
			continue
		box = box.merge(b) if any else b
		any = true
	if not any:
		return null
	var reach := 0.0
	for l in lights:
		if l is SpotLight3D and l.get_parent() is CarLights:
			reach = maxf(reach, (l as SpotLight3D).spot_range)
	return box.grow(reach)


## The scene's omni and spot lights that can be on under this lighting:
## [kind (OMNI, SPOT or SHADOWED), cull mask, reach box or null for one that moves].
func _lights() -> Array:
	var out := []
	var atlas := drive.view_3d().positional_shadow_atlas_size if drive != null else 0
	var all := (drive if drive != null else get_parent()).find_children("*", "Light3D", true, false)
	var beams: Variant = _playground_reach(all)
	for n in all:
		if n is DirectionalLight3D or is_ancestor_of(n):
			continue
		var l := n as Light3D
		var parent := l.get_parent()
		var on := l.is_visible_in_tree()
		var moving := _moving(l)
		if _under(l, "Showroom"):
			# The menu's own key light: the menu draws what it lights itself.
			continue
		if parent is CarLights:
			on = CarLights.on if l is OmniLight3D else CarLights.beam_level > 0.0
		elif parent is TrackLights:
			on = (parent as TrackLights).lit()
			moving = true
		elif l.has_meta(&"warmup_may_light"):
			on = true
		if not on or l.light_energy <= 0.0 and not (parent is CarLights or parent is TrackLights):
			continue
		var kind := OMNI
		var reach := 0.0
		if l is SpotLight3D:
			reach = (l as SpotLight3D).spot_range
			kind = SHADOWED if l.shadow_enabled and atlas > 0 else SPOT
		elif l is OmniLight3D:
			reach = (l as OmniLight3D).omni_range
		var box: Variant = null
		if parent is CarLights and l is SpotLight3D:
			if beams == null:
				continue
			box = beams
		elif not moving:
			var r := reach * l.global_transform.basis.get_scale().abs().x
			box = AABB(l.global_position - Vector3.ONE * r, Vector3.ONE * r * 2.0)
		out.append([kind, l.light_cull_mask, box])
	return out


## Which kinds of light can touch an instance with these layers and bounds.
func _kinds(layers: int, box: AABB, anywhere: bool, lights: Array) -> int:
	var kinds := 0
	for l: Array in lights:
		var bit := 1 << int(l[0])
		if kinds & bit or not (int(l[1]) & layers):
			continue
		if anywhere or l[2] == null or (l[2] as AABB).intersects(box):
			kinds |= bit
	return kinds


func _cells_for(kinds: int) -> Array:
	var out := [NONE]
	var o := kinds & (1 << OMNI) != 0
	var s := kinds & (1 << SPOT) != 0
	if o:
		out.append(OMNI)
	if s:
		out.append(SPOT)
	if o and s:
		out.append(BOTH)
	if kinds & (1 << SHADOWED):
		out.append(SHADOWED)
		if o:
			out.append(SHADOWED_OMNI)
	return out


## A camera like the scene's, far from its lights, made current in its place.
func _make_eye(cam: Camera3D) -> void:
	_was = cam
	_eye = Camera3D.new()
	_eye.name = "Eye"
	_eye.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_eye.fov = cam.fov
	_eye.near = 0.05
	_eye.far = 50.0
	_eye.cull_mask = Graphics.ALL_LAYERS
	_eye.environment = cam.environment
	_eye.attributes = cam.attributes
	_eye.compositor = cam.compositor
	add_child(_eye)
	_eye.global_transform = Transform3D(Basis(), EYE_AT)
	_eye.make_current()


## A row of cells in front of the eye, each lit by its context's lights. The scene's
## camera may have changed its environment since the eye copied it.
func _build_rig() -> void:
	if is_instance_valid(_was):
		_eye.environment = _was.environment
		_eye.attributes = _was.attributes
		_eye.compositor = _was.compositor
	_rig = Node3D.new()
	_rig.name = "Rig"
	_rig.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_rig)
	_rig.global_transform = Transform3D(Basis(), EYE_AT + Vector3(0.0, 0.0, -AHEAD))
	for i in CELLS:
		var cell := Node3D.new()
		cell.name = "Cell%d" % i
		cell.position = Vector3((float(i) - float(CELLS - 1) * 0.5) * CELL_GAP, 0.0, 0.0)
		_rig.add_child(cell)
		_cells.append(cell)
		if i == OMNI or i == BOTH or i == SHADOWED_OMNI:
			var o := OmniLight3D.new()
			o.omni_range = LIGHT_REACH
			_black(o)
			cell.add_child(o)
		if i == SPOT or i == BOTH or i == SHADOWED or i == SHADOWED_OMNI:
			var s := SpotLight3D.new()
			s.spot_range = LIGHT_REACH * 1.5
			s.spot_angle = 50.0
			s.position = Vector3(0.0, 0.0, 0.1)
			s.shadow_enabled = i == SHADOWED or i == SHADOWED_OMNI
			_black(s)
			cell.add_child(s)


func _black(l: Light3D) -> void:
	l.light_color = Color.BLACK
	l.light_specular = 0.0
	l.light_cull_mask = Graphics.ALL_LAYERS
	l.distance_fade_enabled = false


var _tri: ArrayMesh


## A triangle with every vertex attribute a material can read.
func _triangle() -> ArrayMesh:
	if _tri != null:
		return _tri
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, -1, 0), Vector3(1, -1, 0), Vector3(0, 1, 0)])
	a[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	a[Mesh.ARRAY_TANGENT] = PackedFloat32Array([1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1])
	a[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(0.5, 0)])
	a[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(0.5, 0)])
	_tri = ArrayMesh.new()
	_tri.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return _tri


func _proxy(job: Array) -> GeometryInstance3D:
	var src := job[0] as GeometryInstance3D
	var mat := job[2] as Material
	var mesh := job[3] as Mesh
	var mm := job[4] as MultiMesh
	var g: GeometryInstance3D
	if mat == null:
		if not is_instance_valid(src):
			return null
		g = src.duplicate(0) as GeometryInstance3D
		g.visible = true
		# An empty label draws nothing.
		if g is Label3D and (g as Label3D).text == "":
			(g as Label3D).text = "8"
		g.transform = Transform3D(Basis().scaled(Vector3.ONE * 0.001), Vector3.ZERO)
	elif mesh == null or mesh.get_surface_count() == 0:
		# An empty mesh (a line not drawn yet) draws nothing: a triangle stands in.
		mesh = _triangle()
		var tri := MeshInstance3D.new()
		tri.mesh = mesh
		g = tri
	elif mm != null:
		var copy := MultiMesh.new()
		copy.transform_format = mm.transform_format
		copy.use_colors = mm.use_colors
		copy.use_custom_data = mm.use_custom_data
		copy.mesh = mesh
		copy.instance_count = 1
		copy.set_instance_transform(0, Transform3D())
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = copy
		g = mmi
	else:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		g = mi
	if mat != null:
		g.material_override = mat
		var size := maxf(mesh.get_aabb().get_longest_axis_size(), 0.001)
		var k := PROXY_SIZE / size
		g.transform = Transform3D(Basis().scaled(Vector3.ONE * k), -mesh.get_aabb().get_center() * k)
	g.layers = job[5]
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if job[6] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	g.extra_cull_margin = 0.0
	g.visibility_range_end = 0.0
	return g
