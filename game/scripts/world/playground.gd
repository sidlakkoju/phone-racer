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
const PAD_LIFT := 0.02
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
const RUNWAY_Z := -240.0
const TAXIWAY_X := 60.0
const TAXIWAY_WIDTH := 18.0
const RUNWAY_LIGHT_SPACING := 60.0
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

var pieces: Array[Node3D] = []
var lineup: Array[Car] = []
var _lineup_root: Node3D


func _ready() -> void:
	position = Vector3.ZERO
	_build_pad()
	_build_runway()
	for entry in LAYOUT:
		_place(entry[0], entry[1], entry[2])
	_build_lineup()


func _process(_delta: float) -> void:
	if _lineup_root == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		_lineup_root.visible = cam.global_position.distance_to(CENTER + LINEUP_AT) < LINEUP_VISIBLE


static func spawn_transform() -> Transform3D:
	var basis := Basis(Vector3.UP, deg_to_rad(SPAWN_YAW))
	return Transform3D(basis, CENTER + SPAWN + Vector3(0, 0.7, 0))


static func runway_start() -> Transform3D:
	var basis := Basis(Vector3.UP, -PI * 0.5)
	return Transform3D(basis, CENTER + Vector3(-RUNWAY_LENGTH * 0.5 + RUNWAY_START_IN, 0.7, RUNWAY_Z))


# The start box behind the parked cars, facing along the row (north).
static func lineup_start() -> Transform3D:
	return Transform3D(Basis(), CENTER + LINEUP_AT + Vector3(0, 0.7, LINEUP_RUN_UP))


# Whether p is on the lot, the taxiway or the runway (plus margin).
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
	plane.size = PAD_SIZE + Vector2(24, 24)
	plane.subdivide_width = 0
	plane.subdivide_depth = 0
	var material := ShaderMaterial.new()
	material.shader = load("res://scripts/world/playground_pad.gdshader")
	material.set_shader_parameter("asphalt_ar", TrackSurfaces.texture("asphalt_ar"))
	material.set_shader_parameter("meadow_ar", TrackSurfaces.texture("meadow_ar"))
	material.set_shader_parameter("lawn_ar", TrackSurfaces.texture("lawn_ar"))
	material.set_shader_parameter("noise_map", load(TrackSurfaces.LITE_DIR + "/noise.webp"))
	material.set_shader_parameter("center", Vector2(CENTER.x, CENTER.z))
	material.set_shader_parameter("half_size", PAD_SIZE * 0.5)
	material.set_shader_parameter("taxiway", Vector2(TAXIWAY_X, TAXIWAY_WIDTH))
	plane.material = material
	mesh.mesh = plane
	mesh.position = CENTER + Vector3(0, PAD_LIFT, 0)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)


func _build_runway() -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = "Runway"
	var plane := PlaneMesh.new()
	var half_w := RUNWAY_WIDTH * 0.5 + RUNWAY_SHOULDER
	plane.size = Vector2(RUNWAY_LENGTH + 140.0, half_w * 2.0 + 16.0)
	# A vertex every 50 m along, so the far end isn't one huge triangle.
	plane.subdivide_width = int(RUNWAY_LENGTH / 50.0)
	var material := ShaderMaterial.new()
	material.shader = load("res://scripts/world/playground_runway.gdshader")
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
	mesh.position = CENTER + Vector3(0, PAD_LIFT, RUNWAY_Z)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)
	# The taxiway from the lot's north edge to the runway's shoulder.
	var taxi := MeshInstance3D.new()
	taxi.name = "Taxiway"
	var tplane := PlaneMesh.new()
	var gap := -RUNWAY_Z - half_w - PAD_SIZE.y * 0.5
	tplane.size = Vector2(TAXIWAY_WIDTH + 16.0, gap + 8.0)
	tplane.material = material
	taxi.mesh = tplane
	taxi.position = CENTER + Vector3(TAXIWAY_X, PAD_LIFT * 0.5, -PAD_SIZE.y * 0.5 - gap * 0.5)
	taxi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(taxi)
	_build_runway_lights()


# Edge lights every RUNWAY_LIGHT_SPACING m: white along the sides, green at the
# west (start) threshold, red at the east end. Lit only by their emission.
func _build_runway_lights() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 0.35, 0.5)
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	# Unshaded and over-bright, so each lamp reads at night and blooms a little.
	material.shader.code = "shader_type spatial;\nrender_mode unshaded;\nvoid fragment() { ALBEDO = COLOR.rgb * 4.0; }\n"
	box.material = material
	var spots: Array = []
	var half := RUNWAY_LENGTH * 0.5
	var edge := RUNWAY_WIDTH * 0.5 + 1.5
	var n := int(RUNWAY_LENGTH / RUNWAY_LIGHT_SPACING)
	for i in n + 1:
		var x := -half + RUNWAY_LENGTH * i / float(n)
		for side in [-1.0, 1.0]:
			spots.append([Vector3(x, 0.15, RUNWAY_Z + side * edge), Color(1.0, 0.92, 0.78)])
	for k in 12:
		var z := RUNWAY_Z - RUNWAY_WIDTH * 0.5 + RUNWAY_WIDTH * (k + 0.5) / 12.0
		spots.append([Vector3(-half - 2.0, 0.15, z), Color(0.1, 1.0, 0.3)])
		spots.append([Vector3(half + 2.0, 0.15, z), Color(1.0, 0.08, 0.05)])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = box
	mm.instance_count = spots.size()
	for i in spots.size():
		mm.set_instance_transform(i, Transform3D(Basis(), CENTER + (spots[i][0] as Vector3)))
		mm.set_instance_color(i, spots[i][1])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "RunwayLights"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_lineup() -> void:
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
		c.process_mode = Node.PROCESS_MODE_DISABLED
		c.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		c.freeze = true
		_lineup_root.add_child(c)
		for w in c.wheels:
			w.compression = c.tuning.static_compression(w.front)
			w.pivot.position = w.mount - Vector3(0, c.tuning.rest_length - w.compression, 0)
		var at := CENTER + LINEUP_AT + Vector3(0, 0, -LINEUP_PITCH * k)
		c.global_transform = Transform3D(Basis(Vector3.UP, -PI * 0.5), at - Vector3(0, c.tuning.ground_offset(), 0))
		Graphics.apply_car(c, false)
		lineup.append(c)


func _place(model: String, offset: Vector3, yaw_deg: float) -> void:
	var path := "%s/%s.glb" % [MODEL_DIR, model]
	if not ResourceLoader.exists(path):
		push_warning("Playground: %s is missing" % path)
		return
	var scene := load(path) as PackedScene
	var root := scene.instantiate() as Node3D
	root.name = model
	root.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), CENTER + offset)
	add_child(root)
	_wire_collision(root, root)
	pieces.append(root)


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
