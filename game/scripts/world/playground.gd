class_name Playground
extends Node3D

# A car playground on the flat meadow north of the circuit: a paved lot with
# the Roadster ramp and other pieces to drive over. The pieces are models built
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

var pieces: Array[Node3D] = []


func _ready() -> void:
	position = Vector3.ZERO
	_build_pad()
	for entry in LAYOUT:
		_place(entry[0], entry[1], entry[2])


static func spawn_transform() -> Transform3D:
	var basis := Basis(Vector3.UP, deg_to_rad(SPAWN_YAW))
	return Transform3D(basis, CENTER + SPAWN + Vector3(0, 0.7, 0))


static func contains(p: Vector3, margin := 0.0) -> bool:
	var d := p - CENTER
	return absf(d.x) <= PAD_SIZE.x * 0.5 + margin and absf(d.z) <= PAD_SIZE.y * 0.5 + margin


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
	plane.material = material
	mesh.mesh = plane
	mesh.position = CENTER + Vector3(0, PAD_LIFT, 0)
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)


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
