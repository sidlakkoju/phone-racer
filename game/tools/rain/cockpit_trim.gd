extends RefCounted
## Through-dash vents and a machined collar on the fixed steering column.
## Dimensions are in the shell frame of the Roadster GLB.

const CHARCOAL := Color("#36393d")
const EDGE := Color("#585b61")
const RUBBER := Color("#101115")
const SHADE := Color("#07080a")
const ALLOY := Color("#9ea5ae")
const CHAMPAGNE := Color("#bea782")
const SEGMENTS := 32

var body := SurfaceTool.new()
var metal := SurfaceTool.new()


func fit(car: Car) -> MeshInstance3D:
	for tool in [body, metal]:
		var finish := StandardMaterial3D.new()
		finish.vertex_color_use_as_albedo = true
		finish.vertex_color_is_srgb = true
		finish.metallic = 0.66 if tool == metal else 0.0
		finish.roughness = 0.30 if tool == metal else 0.76
		finish.metallic_specular = 0.44 if tool == metal else 0.15
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		tool.set_material(finish)
	# Keep the sight line over the wheel open, with the outlets either side.
	_outlet(-0.797, -0.51)
	_outlet(-0.307, 0.307)
	_outlet(0.51, 0.797)
	_collar()
	var mesh := ArrayMesh.new()
	for tool in [body, metal]:
		tool.generate_normals()
		tool.index()
		tool.commit(mesh)
	var node := MeshInstance3D.new()
	node.name = "CabinOutlets"
	node.mesh = mesh
	node.layers = Graphics.WATCHED_LAYER
	node.visibility_range_end = 8.0
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	car.model().scene.add_child(node)
	return node


func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	tool.set_color(color)
	for p in [a, b, c, a, c, d]:
		tool.add_vertex(p)


# Sweep a shallow aerodynamic cap down into the suede shelf. From the
# driver's eye the underside, rear wall and blades are all separate planes.
func _outlet(left: float, right: float) -> void:
	var profile := [
		Vector2(0.748, -0.667), Vector2(0.755, -0.667),
		Vector2(0.758, -0.681), Vector2(0.758, -0.698),
		Vector2(0.779, -0.698), Vector2(0.779, -0.668),
		Vector2(0.782, -0.665), Vector2(0.784, -0.665),
		Vector2(0.787, -0.672), Vector2(0.788, -0.69),
		Vector2(0.786, -0.729), Vector2(0.776, -0.795),
		Vector2(0.760, -0.857), Vector2(0.748, -0.884)
	]
	var colors := [RUBBER, CHARCOAL, RUBBER, SHADE, RUBBER, CHARCOAL, ALLOY,
		EDGE, CHARCOAL, CHARCOAL, CHARCOAL, CHARCOAL, CHARCOAL]
	var previous := PackedVector3Array()
	for x in [left - 0.034, left - 0.023, left, right, right + 0.023, right + 0.034]:
		var scale := clampf(1.0 + minf(x - left, right - x) / 0.038, 0.0, 1.0)
		var row := PackedVector3Array()
		for p: Vector2 in profile:
			row.append(Vector3(x, lerpf(0.744, p.x, scale), p.y - 0.018 * (1.0 - scale)))
		if not previous.is_empty():
			for i in range(row.size() - 1):
				var tool := metal if i == 6 else body
				_quad(tool, previous[i], previous[i + 1], row[i + 1], row[i], colors[i])
		previous = row

	var count := roundi((right - left) / 0.018)
	for i in count + 1:
		var x := lerpf(left, right, float(i) / count)
		var a := Vector3(x - 0.0012, 0.758, -0.68)
		var h := Vector3.UP * 0.021
		var w := Vector3.RIGHT * 0.0024
		var d := Vector3.FORWARD * 0.018 + Vector3.RIGHT * 0.006
		_quad(body, a, a + h, a + h + w, a + w, EDGE)
		_quad(body, a + w, a + w + h, a + w + h + d, a + w + d, CHARCOAL)
		_quad(body, a + d, a + d + h, a + h, a, CHARCOAL)
	var start := Vector3(left, 0.766, -0.674)
	var length := Vector3.RIGHT * (right - left)
	var depth := Vector3(0, 0.001, -0.02)
	var height := Vector3.UP * 0.0023
	_quad(metal, start, start + height, start + height + length, start + length, CHAMPAGNE)
	start += height
	_quad(body, start, start + depth, start + depth + length, start + length, EDGE)


# Turn the stepped ferrule about the same inclined axis as the original
# column in rd_cabin.py. The yoke turns freely in front of it.
func _collar() -> void:
	var pivot := Vector3(-0.40934, 0.69197, -0.18518)
	var axis := Vector3(0, -0.13917, -0.99027)
	var up := Vector3.RIGHT.cross(axis)
	var steps := [
		Vector2(0.292, 0.056), Vector2(0.294, 0.062),
		Vector2(0.297, 0.065), Vector2(0.302, 0.065),
		Vector2(0.304, 0.063), Vector2(0.344, 0.063),
		Vector2(0.347, 0.065), Vector2(0.352, 0.065),
		Vector2(0.355, 0.057)
	]
	var colors := [RUBBER, EDGE, ALLOY, CHARCOAL, RUBBER, CHARCOAL, CHAMPAGNE, EDGE]
	var previous := PackedVector3Array()
	for i in SEGMENTS + 1:
		var angle := TAU * i / SEGMENTS
		var radial := up * cos(angle) + Vector3.RIGHT * sin(angle)
		var row := PackedVector3Array()
		for p: Vector2 in steps:
			row.append(pivot + axis * p.x + radial * p.y)
		if i > 0:
			for j in steps.size() - 1:
				var tool := metal if j in [2, 6] else body
				_quad(tool, previous[j], previous[j + 1], row[j + 1], row[j], colors[j])
		previous = row
