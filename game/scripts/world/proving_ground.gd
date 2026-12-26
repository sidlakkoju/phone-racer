class_name ProvingGround
extends Node3D

# Wide enough for the playground's 4-mile runway (6.4 km east-west).
const GROUND_SIZE := 8000.0

var lighting: Lighting


func _ready() -> void:
	_build_environment()
	_build_ground()


func _build_environment() -> void:
	lighting = Lighting.new()
	lighting.name = "Lighting"
	add_child(lighting)


func _build_ground() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(GROUND_SIZE, 2.0, GROUND_SIZE)
	shape.shape = box
	shape.position = Vector3(0, -1.0, 0)
	body.add_child(shape)
	body.add_child(meadow(_plane()))
	body.name = "Plane"
	add_child(body)


## The endless plane is for tests and benches that use this node by itself. A track with a
## Frontier brings its own ground, with water below the plane.
func remove_plane() -> void:
	var body := get_node_or_null("Plane")
	if body != null:
		body.free()


## Flat grass at height 0, in one mesh.
static func meadow(faces: PackedVector3Array) -> MeshInstance3D:
	var normals := PackedVector3Array()
	normals.resize(faces.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces
	arrays[Mesh.ARRAY_NORMAL] = normals
	var flat := ArrayMesh.new()
	flat.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mesh := MeshInstance3D.new()
	mesh.name = "Meadow"
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/world/ground.gdshader")
	material.set_shader_parameter("meadow_ar", TrackSurfaces.texture("meadow_ar"))
	material.set_shader_parameter("lawn_ar", TrackSurfaces.texture("lawn_ar"))
	material.set_shader_parameter("noise_map", load(TrackSurfaces.LITE_DIR + "/noise.webp"))
	mesh.mesh = flat
	mesh.material_override = material
	return mesh


# The drive scene fills three bands of this plane with the playground.
# At flyover distances even a 2 cm lift let grass win the depth test.
# Leave the collision box whole and draw the remaining grass in one mesh.
static func _plane() -> PackedVector3Array:
	const EDGE := GROUND_SIZE * 0.5
	var out := PackedVector3Array()
	var z := -EDGE
	for r: Rect2 in [Playground.RUNWAY_RECT, Playground.TAXIWAY_RECT, Playground.PAD_RECT]:
		if r.position.y > z:
			_strip(out, Rect2(-EDGE, z, GROUND_SIZE, r.position.y - z))
		_strip(out, Rect2(-EDGE, r.position.y, r.position.x + EDGE, r.size.y))
		_strip(out, Rect2(r.end.x, r.position.y, EDGE - r.end.x, r.size.y))
		z = r.end.y
	_strip(out, Rect2(-EDGE, z, GROUND_SIZE, EDGE - z))
	return out


static func _strip(out: PackedVector3Array, r: Rect2) -> void:
	var a := Vector3(r.position.x, 0, r.position.y)
	var b := Vector3(r.end.x, 0, r.position.y)
	var c := Vector3(r.end.x, 0, r.end.y)
	var d := Vector3(r.position.x, 0, r.end.y)
	out.append_array([a, b, c, a, c, d])
