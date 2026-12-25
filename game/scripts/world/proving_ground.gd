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
	var mesh := MeshInstance3D.new()
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/world/ground.gdshader")
	material.set_shader_parameter("meadow_ar", TrackSurfaces.texture("meadow_ar"))
	material.set_shader_parameter("lawn_ar", TrackSurfaces.texture("lawn_ar"))
	material.set_shader_parameter("noise_map", load(TrackSurfaces.LITE_DIR + "/noise.webp"))
	mesh.mesh = _meadow()
	mesh.material_override = material
	body.add_child(mesh)
	add_child(body)


# The drive scene fills three bands of this plane with the playground.
# At flyover distances even a 2 cm lift let grass win the depth test.
# Leave the collision box whole and draw the remaining grass in one mesh.
static func _meadow() -> ArrayMesh:
	const EDGE := GROUND_SIZE * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	var z := -EDGE
	for r: Rect2 in [Playground.RUNWAY_RECT, Playground.TAXIWAY_RECT, Playground.PAD_RECT]:
		if r.position.y > z:
			_strip(st, -EDGE, EDGE, z, r.position.y)
		_strip(st, -EDGE, r.position.x, r.position.y, r.end.y)
		_strip(st, r.end.x, EDGE, r.position.y, r.end.y)
		z = r.end.y
	_strip(st, -EDGE, EDGE, z, EDGE)
	return st.commit()


static func _strip(st: SurfaceTool, left: float, right: float, top: float, bottom: float) -> void:
	var a := Vector3(left, 0, top)
	var b := Vector3(right, 0, top)
	var c := Vector3(right, 0, bottom)
	var d := Vector3(left, 0, bottom)
	for v: Vector3 in [a, b, c, a, c, d]:
		st.add_vertex(v)
