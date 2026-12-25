class_name Playground
extends Node3D

# A car playground on the flat meadow north of the circuit: a paved lot with
# the Roadster ramp and other pieces to drive over, a line of parked cars to
# jump, and a 4-mile runway for top speed runs. The pieces are models built
# in Blender (art/env/scripts/build_playground.py) and exported to
# game/env/hd/playground_*.glb. Each model carries its own collision as meshes
# named "*_col_ground" (wheels drive on them) and "*_col_wall" (the car slides
# along them, like a barrier); those meshes are not drawn.

const CENTER := Vector3(0, 0, -450)
const PAD_SIZE := Vector2(360, 360)
const MODEL_DIR := "res://env/hd"
const WALL_FRICTION := 0.3
const GROUND_FRICTION := 1.0
# Where a car starts, relative to CENTER: on the lot's south edge, facing north
# (-z) towards the ramp.
const SPAWN := Vector3(0, 0, 150)
const SPAWN_YAW := 0.0

# [model, position of its run-in edge relative to CENTER, yaw in degrees,
# footprint (width, length) for the menu map]. Yaw 0 means a car drives onto
# the piece heading north (-z).
const LAYOUT := [
	["playground_ramp", Vector3(0, 0, 30), 0.0, Vector2(12, 40)],
	["playground_jump", Vector3(-90, 0, 70), 0.0, Vector2(8, 50)],
	["playground_kicker", Vector3(-45, 0, 90), 0.0, Vector2(6, 7)],
	["playground_loop", Vector3(80, 0, 70), 0.0, Vector2(16, 45)],
	["playground_bank", Vector3(-60, 0, -70), 0.0, Vector2(56, 34)],
]

# The runway: 4 miles long, east-west, north of the lot, joined to it by a
# taxiway. Positions are relative to CENTER.
const RUNWAY_LENGTH := 6437.4
const RUNWAY_WIDTH := 45.0
const RUNWAY_SHOULDER := 7.5
# Paved past each end (playground_runway.gdshader).
const RUNWAY_OVERRUN := 60.0
const RUNWAY_Z := -240.0
const TAXIWAY_X := 60.0
const TAXIWAY_WIDTH := 18.0

# The pavement shaders draw their own meadow fringe. Tile these rectangles
# edge to edge with ProvingGround so there's only one surface at any distance.
const LOT := Vector2(CENTER.x, CENTER.z)
const PAD_EXTENT := PAD_SIZE * 0.5 + Vector2(12, 12)
# Whole 50 m segments keep PlaneMesh's accumulated end vertices on the seam.
const RUNWAY_SEGMENTS := ceili((RUNWAY_LENGTH + 140.0) / 50.0)
const RUNWAY_EXTENT := Vector2(RUNWAY_SEGMENTS * 25.0, RUNWAY_WIDTH * 0.5 + RUNWAY_SHOULDER + 8.0)
const PAD_RECT := Rect2(LOT - PAD_EXTENT, PAD_EXTENT * 2.0)
const RUNWAY_RECT := Rect2(LOT + Vector2(0, RUNWAY_Z) - RUNWAY_EXTENT, RUNWAY_EXTENT * 2.0)
const TAXIWAY_RECT := Rect2(LOT.x + TAXIWAY_X - TAXIWAY_WIDTH * 0.5 - 8.0, RUNWAY_RECT.end.y,
		TAXIWAY_WIDTH + 16.0, PAD_RECT.position.y - RUNWAY_RECT.end.y)

const RUNWAY_LIGHT_SPACING := 60.0
const RUNWAY_CENTRE_SPACING := 30.0
# Airfield-style ground lights on the lot and the taxiway: blue edge lights
# (raised), green centreline and amber guide lights (flush with the ground).
const EDGE_SPACING := 15.0
const TAXI_SPACING := 7.5
const LIGHT_WHITE := Color(1.0, 0.92, 0.78)
const LIGHT_BLUE := Color(0.12, 0.32, 1.0)
const LIGHT_GREEN := Color(0.1, 1.0, 0.35)
const LIGHT_AMBER := Color(1.0, 0.62, 0.08)
const LIGHT_RED := Color(1.0, 0.08, 0.05)
# The paint the lights follow (relative to CENTER): the run-up lane to the ramp
# (x half width, z from/to) and the two drift circles (x, z, radius).
const LANE := Vector3(6.0, 30.0, 165.0)
const CIRCLES := [Vector3(-120, 125, 24), Vector3(120, 125, 24)]
const SPOT_ENERGY := 9.0
const SPOT_CONE := 22.0
const SPOT_RANGE := 40.0
const SPOT_FADE_BEGIN := 220.0
const SPOT_FADE_LENGTH := 60.0
const SPOT_COLOR := Color(1.0, 0.95, 0.88)
# Billboarded additive halo whose look depends on distance. Far off it is a
# soft 1.6 m glow that never shrinks below a few pixels, so the airfield reads
# from the air. Up close it tightens to a small, dimmer bloom round the lamp
# (as a real inset light looks from a car), and it fades out where it meets
# the ground instead of being cut off by it. It fades out by day.
const GLOW_SHADER := """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform float strength = 1.0;
uniform float near_size = 0.55;
uniform float far_size = 1.6;
uniform vec2 near_far = vec2(6.0, 45.0);
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
varying vec3 tint;
varying float far_k;
varying float size;
void vertex() {
	tint = COLOR.rgb;
	vec3 at = MODEL_MATRIX[3].xyz;
	float d = distance(at, CAMERA_POSITION_WORLD);
	far_k = smoothstep(near_far.x, near_far.y, d);
	size = max(mix(near_size, far_size, far_k), d * 0.0035);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2], vec4(at, 1.0));
}
void fragment() {
	float r = length(UV - 0.5) * 2.0;
	// A tight core up close, a broad soft glow far off.
	float a = pow(max(1.0 - r, 0.0), mix(3.5, 2.2, far_k));
	// Soft edge against whatever is behind (the ground under an inset light).
	float raw = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw, 1.0);
	float behind = (-v.z / v.w) - (-VERTEX.z);
	a *= clamp(behind / (0.35 * size), 0.0, 1.0);
	ALBEDO = tint * a * strength * mix(0.55, 1.6, far_k);
}
"""
# A top speed run starts just inside the west threshold, heading east.
const RUNWAY_START_IN := 40.0

# Parked cars side by side for the Roadster to jump over lengthwise: [car id,
# paint]. They face east; the row runs north from LINEUP_AT, with a painted
# start box LINEUP_RUN_UP south of the first car.
const LINEUP := [["gt3rs", 0], ["classic", 0], ["roadster", 0], ["roadster", 1], ["roadster", 2]]
const LINEUP_AT := Vector3(135, 0, 10)
const LINEUP_PITCH := 2.7
const LINEUP_RUN_UP := 12.0
# The parked cars are full detail; they are hidden while the camera is far off.
const LINEUP_VISIBLE := 900.0
# A parked car that has been still for LINEUP_REST seconds, with no car within
# LINEUP_AWAKE metres of the row, is frozen where it stands and its simulation
# skipped; it wakes before anything can reach it. Five idle cars stepped at
# 120 Hz cost a slow phone about a millisecond a frame.
const LINEUP_AWAKE := 300.0
const LINEUP_REST := 2.0
# Still: under LINEUP_STILL m/s and LINEUP_TURN rad/s. A parked Roadster reports
# about 0.14 rad/s from its contacts while its heading doesn't change.
const LINEUP_STILL := 0.05
const LINEUP_TURN := 0.3

var pieces: Array[Node3D] = []
var lineup: Array[Car] = []
## Returns the cars that could drive into the parked ones.
var cars_source: Callable
var _lineup_root: Node3D
var _lineup_still: PackedFloat32Array = []
## The pavement's materials, which take the web's far shadow.
var pad_material: ShaderMaterial
var runway_material: ShaderMaterial
var _light_material: ShaderMaterial
var _glow_material: ShaderMaterial
# Real spot lights on the pieces' stage-light fixtures, one per
# `<piece>_spot_<NN>` marker in the models (local -Z is the beam). They are
# off by day, dim at golden hour and full at night, have no shadows, and fade
# out with distance so only the ones near the camera cost anything.
var spots: Array[SpotLight3D] = []
var _spot_energy: Array[float] = []


## Whether the pieces and the parked cars are built. The web leaves them out of the
## scene's start, where they held the page for half a second (more on a phone) on every
## visit, though most visits never drive here: DriveScene.playground_first builds them
## the first time the playground is wanted, behind the busy card, and warms their
## shaders up.
var complete := false
## Set before _ready to leave the pieces and parked cars for build_pieces().
var defer_pieces := false
var _building := false


# The same pieces and ground shaders are needed on every track. Keep the
# resources across scene swaps, loading the pieces only when first requested.
static var _piece_scenes := {}
static var _ground_shaders := {}


func _ready() -> void:
	_build_pad()
	_build_runway()
	if not defer_pieces:
		for entry in LAYOUT:
			_place(entry[0], entry[1], entry[2])
		_build_lineup()
		complete = true


## The models the pieces and the parked cars are made of. On the web they come in a later
## pack (WebContent), which DriveScene.playground_first waits for.
static func content_paths() -> PackedStringArray:
	var out := PackedStringArray()
	for entry in LAYOUT:
		out.append("%s/%s.glb" % [MODEL_DIR, entry[0]])
	for entry in LINEUP:
		var def := CarCatalog.find(String(entry[0]))
		if def != null:
			out.append_array(def.model_paths())
	return out


## Builds the pieces and parked cars left out by defer_pieces, one a frame.
func build_pieces() -> void:
	if complete or _building:
		return
	_building = true
	for entry in LAYOUT:
		_place(entry[0], entry[1], entry[2])
		await get_tree().process_frame
	await _build_lineup(true)
	_building = false
	complete = true


func _process(_delta: float) -> void:
	if _lineup_root == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		_lineup_root.visible = cam.global_position.distance_to(CENTER + LINEUP_AT) < LINEUP_VISIBLE


func _physics_process(delta: float) -> void:
	if lineup.is_empty() or _building or not cars_source.is_valid():
		return
	var row := CENTER + LINEUP_AT + Vector3(0, 0, -LINEUP_PITCH * (lineup.size() - 1) * 0.5)
	var near := false
	for c: Variant in cars_source.call():
		if c is Car and is_instance_valid(c) and not lineup.has(c) and (c as Car).global_position.distance_to(row) < LINEUP_AWAKE:
			near = true
			break
	_lineup_still.resize(lineup.size())
	for k in lineup.size():
		var c := lineup[k]
		var still := c.freeze or (c.linear_velocity.length() < LINEUP_STILL and c.angular_velocity.length() < LINEUP_TURN)
		_lineup_still[k] = _lineup_still[k] + delta if still else 0.0
		_park(c, not near and _lineup_still[k] >= LINEUP_REST)


func _park(c: Car, frozen: bool) -> void:
	if c.freeze == frozen:
		return
	c.freeze = frozen
	c.process_mode = Node.PROCESS_MODE_DISABLED if frozen else Node.PROCESS_MODE_INHERIT


## The pad's or runway's shader: the file itself, unless the web's
## far shadow needs its variant (Graphics.far_shadow_define).
static func ground_shader(path: String) -> Shader:
	var far := Graphics.far_shadow_define()
	if far != "":
		return Graphics.shader(path, false, far)
	if not _ground_shaders.has(path):
		_ground_shaders[path] = load(path)
	return _ground_shaders[path]


static func spawn_transform() -> Transform3D:
	var basis := Basis(Vector3.UP, deg_to_rad(SPAWN_YAW))
	return Transform3D(basis, CENTER + SPAWN + Vector3(0, 0.7, 0))


# Short run-up for the wall stop, on the same centreline as the spawn.
static func ramp_start() -> Transform3D:
	return Transform3D(Basis(), CENTER + LAYOUT[0][1] + Vector3(0, 0.7, 18))


static func on_run_up(xf: Transform3D) -> bool:
	var offset: Vector3 = xf.origin - CENTER - LAYOUT[0][1]
	var aim := offset - xf.basis.z * offset.z
	return offset.z >= 8.0 and offset.z <= 140.0 and absf(offset.x) < 3.0 \
			and xf.basis.z.z > 0.999 and absf(aim.x) < 2.0 and absf(offset.y) < 1.0


static func runway_start() -> Transform3D:
	var basis := Basis(Vector3.UP, -PI * 0.5)
	return Transform3D(basis, CENTER + Vector3(-RUNWAY_LENGTH * 0.5 + RUNWAY_START_IN, 0.7, RUNWAY_Z))


# The start box behind the parked cars, facing along the row (north).
static func lineup_start() -> Transform3D:
	return Transform3D(Basis(), CENTER + LINEUP_AT + Vector3(0, 0.7, LINEUP_RUN_UP))


# Whether p is on the lot or the runway (plus margin). The taxiway between them
# counts only from a 15 m margin, where the two meet.
# Where the tarmac is drawn, in world x and z. Tyres have grass grip beyond it.
static func paved() -> Array[Rect2]:
	var runway := Vector2(RUNWAY_LENGTH * 0.5 + RUNWAY_OVERRUN, RUNWAY_WIDTH * 0.5 + RUNWAY_SHOULDER)
	var lot := Rect2(LOT - PAD_SIZE * 0.5, PAD_SIZE)
	var strip := Rect2(LOT + Vector2(0, RUNWAY_Z) - runway, runway * 2.0)
	var taxiway := Rect2(LOT.x + TAXIWAY_X - TAXIWAY_WIDTH * 0.5, strip.end.y, TAXIWAY_WIDTH, lot.position.y - strip.end.y)
	return [lot, strip, taxiway]


static func contains(p: Vector3, margin := 0.0) -> bool:
	var d := p - CENTER
	if absf(d.x) <= PAD_SIZE.x * 0.5 + margin and absf(d.z) <= PAD_SIZE.y * 0.5 + margin:
		return true
	var half_w := RUNWAY_WIDTH * 0.5 + RUNWAY_SHOULDER + margin
	return absf(d.x) <= RUNWAY_LENGTH * 0.5 + margin and absf(d.z - RUNWAY_Z) <= half_w


# The height of the first surface below `from_y` at (x, z): a deck the car is
# over (not one overhanging it, like the ramp's lip), otherwise the lot.
func ground_height(x: float, z: float, from_y := 200.0) -> float:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, from_y, z), Vector3(x, -10.0, z), Car.GROUND_LAYER)
	var hit := space.intersect_ray(q)
	return (hit.position as Vector3).y if not hit.is_empty() else 0.0


func _build_pad() -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = "Pad"
	var plane := PlaneMesh.new()
	plane.size = PAD_RECT.size
	var material := ShaderMaterial.new()
	material.shader = ground_shader("res://scripts/world/playground_pad.gdshader")
	pad_material = material
	material.set_shader_parameter("asphalt_ar", TrackSurfaces.texture("asphalt_ar"))
	material.set_shader_parameter("meadow_ar", TrackSurfaces.texture("meadow_ar"))
	material.set_shader_parameter("lawn_ar", TrackSurfaces.texture("lawn_ar"))
	material.set_shader_parameter("noise_map", load(TrackSurfaces.LITE_DIR + "/noise.webp"))
	material.set_shader_parameter("center", Vector2(CENTER.x, CENTER.z))
	material.set_shader_parameter("half_size", PAD_SIZE * 0.5)
	material.set_shader_parameter("taxiway", Vector2(TAXIWAY_X, TAXIWAY_WIDTH))
	material.set_shader_parameter("lane_x", Vector2(-LANE.x, LANE.x))
	material.set_shader_parameter("lane_y", Vector2(LANE.y, LANE.z))
	material.set_shader_parameter("circle_a", Vector4(CIRCLES[0].x, CIRCLES[0].y, CIRCLES[0].z, 0.0))
	material.set_shader_parameter("circle_b", Vector4(CIRCLES[1].x, CIRCLES[1].y, CIRCLES[1].z, 0.0))
	var box := LINEUP_AT + Vector3(0, 0, LINEUP_RUN_UP)
	material.set_shader_parameter("jump_box", Vector4(box.x, box.z, 1.6, 3.0))
	plane.material = material
	mesh.mesh = plane
	mesh.position = CENTER
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)


func _build_runway() -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = "Runway"
	var plane := PlaneMesh.new()
	plane.size = RUNWAY_RECT.size
	# A vertex every 50 m along, so the far end isn't one huge triangle.
	plane.subdivide_width = RUNWAY_SEGMENTS - 1
	var material := ShaderMaterial.new()
	material.shader = ground_shader("res://scripts/world/playground_runway.gdshader")
	runway_material = material
	material.set_shader_parameter("asphalt_ar", TrackSurfaces.texture("asphalt_ar"))
	material.set_shader_parameter("meadow_ar", TrackSurfaces.texture("meadow_ar"))
	material.set_shader_parameter("lawn_ar", TrackSurfaces.texture("lawn_ar"))
	material.set_shader_parameter("noise_map", load(TrackSurfaces.LITE_DIR + "/noise.webp"))
	material.set_shader_parameter("center", Vector2(CENTER.x, CENTER.z + RUNWAY_Z))
	material.set_shader_parameter("runway_length", RUNWAY_LENGTH)
	material.set_shader_parameter("runway_width", RUNWAY_WIDTH)
	material.set_shader_parameter("shoulder", RUNWAY_SHOULDER)
	material.set_shader_parameter("taxiway", Vector3(TAXIWAY_X, TAXIWAY_WIDTH, -RUNWAY_Z - PAD_SIZE.y * 0.5))
	plane.material = material
	mesh.mesh = plane
	mesh.position = CENTER + Vector3(0, 0, RUNWAY_Z)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
	# The taxiway from the lot's north edge to the runway's shoulder.
	var taxi := MeshInstance3D.new()
	taxi.name = "Taxiway"
	var tplane := PlaneMesh.new()
	tplane.size = TAXIWAY_RECT.size
	tplane.material = material
	taxi.mesh = tplane
	taxi.position = Vector3(TAXIWAY_RECT.get_center().x, CENTER.y, TAXIWAY_RECT.get_center().y)
	taxi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(taxi)
	_build_ground_lights()


# All the ground lights, as two MultiMeshes of small unshaded boxes (raised
# edge lights and flush inset lights) whose brightness follows the lighting
# preset (set_lighting). They mark the way; they don't light the ground.
func _build_ground_lights() -> void:
	_light_material = ShaderMaterial.new()
	_light_material.shader = Shader.new()
	_light_material.shader.code = "shader_type spatial;\nrender_mode unshaded;\nuniform float gain = 1.5;\nvoid fragment() { ALBEDO = COLOR.rgb * gain; }\n"
	var raised: Array = []
	var inset: Array = []
	_runway_lights(raised, inset)
	_taxiway_lights(raised, inset)
	_lot_lights(raised, inset)
	_add_lights("EdgeLights", raised, Vector3(0.5, 0.35, 0.5), 0.175)
	_add_lights("InsetLights", inset, Vector3(0.45, 0.05, 0.45), 0.045)
	# A soft halo round every light, which keeps a few pixels across however
	# far off it is, so the airfield reads from a distance after dark.
	_glow_material = ShaderMaterial.new()
	_glow_material.shader = Shader.new()
	_glow_material.shader.code = GLOW_SHADER
	var quad := QuadMesh.new()
	quad.material = _glow_material
	_add_lights("EdgeGlow", raised, Vector3.ZERO, 0.2, quad)
	_add_lights("InsetGlow", inset, Vector3.ZERO, 0.06, quad)


func set_lighting(preset: SkyPreset) -> void:
	# 0 by day, 0.2 at golden hour, 1 at night.
	var dark := clampf(preset.lamp_energy / 70.0, 0.0, 1.0)
	if _light_material != null:
		# 1.2 by day, about 1.8 at golden hour, 4.2 at night.
		_light_material.set_shader_parameter("gain", 1.2 + 3.0 * dark)
		_glow_material.set_shader_parameter("strength", dark * dark)
	for i in spots.size():
		spots[i].visible = dark > 0.05
		spots[i].light_energy = _spot_energy[i] * dark


# Edge lights every RUNWAY_LIGHT_SPACING m, green across the west (start)
# threshold, red across the east end, and centreline lights every 30 m: white,
# then alternating red and white over the last 900 m, red over the last 300 m.
func _runway_lights(raised: Array, inset: Array) -> void:
	var half := RUNWAY_LENGTH * 0.5
	var edge := RUNWAY_WIDTH * 0.5 + 1.5
	var n := int(RUNWAY_LENGTH / RUNWAY_LIGHT_SPACING)
	for i in n + 1:
		var x := -half + RUNWAY_LENGTH * i / float(n)
		for side in [-1.0, 1.0]:
			raised.append([Vector3(x, 0, RUNWAY_Z + side * edge), LIGHT_WHITE])
	for k in 12:
		var z := RUNWAY_Z - RUNWAY_WIDTH * 0.5 + RUNWAY_WIDTH * (k + 0.5) / 12.0
		raised.append([Vector3(-half - 2.0, 0, z), LIGHT_GREEN])
		raised.append([Vector3(half + 2.0, 0, z), LIGHT_RED])
	var m := int(RUNWAY_LENGTH / RUNWAY_CENTRE_SPACING)
	for i in range(1, m):
		var x := -half + RUNWAY_LENGTH * i / float(m)
		var left := half - x
		var c := LIGHT_WHITE
		if left < 300.0:
			c = LIGHT_RED
		elif left < 900.0 and i % 2 == 0:
			c = LIGHT_RED
		inset.append([Vector3(x, 0, RUNWAY_Z + 1.0), c])


# Blue edge lights both sides of the taxiway and a green centreline from the
# lot onto the runway's centreline.
func _taxiway_lights(raised: Array, inset: Array) -> void:
	var z0 := -PAD_SIZE.y * 0.5
	var z1 := RUNWAY_Z + RUNWAY_WIDTH * 0.5 + RUNWAY_SHOULDER
	var n := int(ceil((z0 - z1) / TAXI_SPACING))
	for i in n + 1:
		var z := lerpf(z0, z1, i / float(n))
		for side in [-1.0, 1.0]:
			raised.append([Vector3(TAXIWAY_X + side * (TAXIWAY_WIDTH * 0.5 + 0.5), 0, z), LIGHT_BLUE])
		inset.append([Vector3(TAXIWAY_X, 0, z), LIGHT_GREEN])
	var z := z1 - TAXI_SPACING
	while z > RUNWAY_Z + 2.0:
		inset.append([Vector3(TAXIWAY_X, 0, z), LIGHT_GREEN if int((z1 - z) / TAXI_SPACING) % 2 == 0 else LIGHT_AMBER])
		z -= TAXI_SPACING


# Blue edge lights round the lot (with a gap for the taxiway), a green
# centreline up the run-up lane turning amber near the ramp, and amber guide
# lights round the drift circles and the car line's start box.
func _lot_lights(raised: Array, inset: Array) -> void:
	var half := PAD_SIZE * 0.5
	var n := int(PAD_SIZE.x / EDGE_SPACING)
	for i in n + 1:
		var t := -half.x + PAD_SIZE.x * i / float(n)
		for side in [-1.0, 1.0]:
			var north := Vector3(t, 0, -half.y) if side < 0.0 else Vector3(t, 0, half.y)
			if not (side < 0.0 and absf(t - TAXIWAY_X) < TAXIWAY_WIDTH * 0.5 + 1.0):
				raised.append([north, LIGHT_BLUE])
			if i > 0 and i < n:
				raised.append([Vector3(side * half.x, 0, t), LIGHT_BLUE])
	var z := LANE.z
	while z > LANE.y:
		inset.append([Vector3(0, 0, z), LIGHT_AMBER if z < LANE.y + 30.0 else LIGHT_GREEN])
		z -= TAXI_SPACING
	for c: Vector3 in CIRCLES:
		var k := int(TAU * c.z / 6.0)
		for i in k:
			var a := TAU * i / float(k)
			inset.append([Vector3(c.x + cos(a) * c.z, 0, c.y + sin(a) * c.z), LIGHT_AMBER])
	var box := LINEUP_AT + Vector3(0, 0, LINEUP_RUN_UP)
	for dz in [-3.0, -1.5, 0.0, 1.5, 3.0]:
		for dx in [-1.6, 1.6]:
			inset.append([box + Vector3(dx, 0, dz), LIGHT_AMBER])


func _add_lights(node_name: String, spots: Array, size: Vector3, lift: float, mesh: Mesh = null) -> void:
	if mesh == null:
		var box := BoxMesh.new()
		box.size = size
		box.material = _light_material
		mesh = box
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, Transform3D(Basis(), CENTER + (spots[i][0] as Vector3) + Vector3(0, lift, 0)))
		mm.set_instance_color(i, spots[i][1])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_lineup(paced := false) -> void:
	_lineup_root = Node3D.new()
	_lineup_root.name = "Lineup"
	add_child(_lineup_root)
	for k in LINEUP.size():
		var def := CarCatalog.find(String(LINEUP[k][0]))
		if def == null:
			continue
		var c := Car.new()
		c.name = "Parked_%d_%s" % [k, def.id]
		c.definition = def
		c.tuning = def.load_tuning()
		c.body_color = def.paint(int(LINEUP[k][1]))
		_lineup_root.add_child(c)
		Graphics.apply_car(c, false)
		lineup.append(c)
		# Built late (build_pieces), a car a frame: held still until reset_lineup
		# puts the row in place.
		if paced:
			_park(c, true)
			await get_tree().process_frame
	reset_lineup()


# The parked cars are real cars: simulated, solid, with the parking brake on,
# so they sit on their suspension and are shoved and spun when something hits
# them. This puts them back in their row, at rest.
func reset_lineup() -> void:
	_lineup_still.fill(0.0)
	for k in lineup.size():
		var c := lineup[k]
		_park(c, false)
		var at := CENTER + LINEUP_AT + Vector3(0, 0, -LINEUP_PITCH * k)
		c.reset_to(Transform3D(Basis(Vector3.UP, -PI * 0.5), at - Vector3(0, c.tuning.ground_offset(), 0)))
		c.input_throttle = 0.0
		c.input_brake = 0.0
		c.input_steer = 0.0
		c.hold = true


func _place(model: String, offset: Vector3, yaw_deg: float) -> void:
	var path := "%s/%s.glb" % [MODEL_DIR, model]
	if not ResourceLoader.exists(path):
		push_warning("Playground: %s is missing" % path)
		return
	if not _piece_scenes.has(path):
		_piece_scenes[path] = load(path)
	var scene := _piece_scenes[path] as PackedScene
	var root := scene.instantiate() as Node3D
	root.name = model
	root.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), CENTER + offset)
	add_child(root)
	_wire_collision(root, root)
	_wire_spots(root)
	pieces.append(root)


func _wire_spots(node: Node) -> void:
	for child in node.get_children():
		_wire_spots(child)
	var marker := node as Node3D
	if marker == null or node is MeshInstance3D or not String(node.name).to_lower().contains("_spot_"):
		return
	var extras: Dictionary = marker.get_meta("extras", {})
	var light := SpotLight3D.new()
	light.name = "Light"
	light.light_color = SPOT_COLOR
	light.spot_angle = float(extras.get("cone_deg", SPOT_CONE))
	light.spot_range = float(extras.get("range_m", SPOT_RANGE))
	light.spot_attenuation = 1.0
	light.spot_angle_attenuation = 1.5
	light.shadow_enabled = false
	light.light_specular = 0.4
	light.distance_fade_enabled = true
	light.distance_fade_begin = SPOT_FADE_BEGIN
	light.distance_fade_length = SPOT_FADE_LENGTH
	light.visible = false
	marker.add_child(light)
	spots.append(light)
	# Longer throws get more power so the far end of the beam isn't dimmer.
	_spot_energy.append(SPOT_ENERGY * pow(light.spot_range / SPOT_RANGE, 1.2))


func _wire_collision(node: Node, piece: Node3D) -> void:
	for child in node.get_children():
		_wire_collision(child, piece)
	var mi := node as MeshInstance3D
	if mi == null or mi.mesh == null:
		return
	var n := String(mi.name).to_lower()
	var ground := n.contains("_col_ground")
	var wall := n.contains("_col_wall")
	if not ground and not wall:
		return
	var body := StaticBody3D.new()
	body.name = mi.name + "_body"
	body.collision_layer = Car.GROUND_LAYER if ground else Car.WALL_LAYER
	body.collision_mask = 0
	var material := PhysicsMaterial.new()
	material.friction = GROUND_FRICTION if ground else WALL_FRICTION
	body.physics_material_override = material
	var shape := CollisionShape3D.new()
	var tri := mi.mesh.create_trimesh_shape()
	tri.backface_collision = true
	shape.shape = tri
	body.add_child(shape)
	piece.add_child(body)
	body.global_transform = mi.global_transform
	mi.visible = false
	mi.queue_free()
