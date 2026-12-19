extends RefCounted
## Fixed hardware in the Roadster GLB's local metres. One draw close to the car.

const GRAPHITE := Color("#27292b")
const ANODIZED := Color("#63686a")
const MACHINED := Color("#bfc3c5")
var surface := SurfaceTool.new()


func fit(car: Car) -> MeshInstance3D:
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in [-1.0, 1.0]:
		_optics(side)
		_extractors(side)
		_plate_hardware(side)
		for x in [0.14619, 0.45319]:
			_guard(Vector3(side * x, 0.32649, 2.04473))
		for x in [0.11988, 0.36060]:
			_bell(Vector3(side * x, 0.50436, 2.26402))
	var finish := StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo = true
	finish.vertex_color_is_srgb = true
	finish.metallic = 0.58
	finish.roughness = 0.28
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.set_material(finish)
	surface.generate_normals()
	surface.index()
	var trim := MeshInstance3D.new()
	trim.name = "OpticsAndGuards"
	trim.mesh = surface.commit()
	trim.layers = Graphics.WATCHED_LAYER
	trim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trim.visibility_range_end = 24.0
	car.model().scene.add_child(trim)
	return trim


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	surface.set_color(color)
	for p: Vector3 in [a, b, c, a, c, d]:
		surface.add_vertex(p)


func _optics(side: float) -> void:
	# The twelve LED packages and their divider blades sit on the fixed
	# optical bench behind the moving triangular cover.
	var start := Vector3(side * 0.57816, 0.5932, -1.951)
	var row := Vector3(side * 0.14372, 0.00379, 0.0)
	var vertical := Vector3(0.0, 0.008, 0.003)
	var width := Vector3(0.00115, 0.0, 0.0)
	for i in 13:
		var p := start + row * (i / 12.0)
		_quad(p - width - vertical, p + width - vertical, p + width + vertical, p - width + vertical, GRAPHITE)
	for k: float in [-1.0, 1.0]:
		var a := start + vertical * k
		var b := a + row
		var lip := vertical * (k * 0.35) + Vector3.BACK * 0.002
		_quad(a, b, b + lip, a + lip, MACHINED)
		_quad(a + lip, b + lip, b + lip * 2, a + lip * 2, GRAPHITE)

	# An extruded black gasket and a narrow machined edge under the
	# daytime-running light. The aluminium follows the curve of the nose.
	for i in 24:
		var x := 0.6179 * side * i / 24.0
		var y := 0.6179 * side * (i + 1) / 24.0
		var a := Vector3(x, 0.453, -2.324 + 0.2296 * x * x)
		var b := Vector3(y, 0.453, -2.324 + 0.2296 * y * y)
		var step := Vector3(0.0, -0.003, 0.0006)
		_quad(a, b, b + step, a + step, ANODIZED)
		_quad(a + step, b + step, b + step * 3, a + step * 3, GRAPHITE)


func _guard(hub: Vector3) -> void:
	# Fixed stator grille. Incline the guard with the 18 degree throat
	# and stand it off the swept area of the rotating fan blades.
	var axis := Vector3(0.0, 0.309017, 0.951057)
	var center := hub + axis * 0.018
	for r: float in [0.05, 0.077, 0.109]:
		_ring(center, axis, r - 0.002, r + 0.002, 0.0015, ANODIZED)
	for k in 6:
		var spoke := Vector3.UP.rotated(Vector3.RIGHT, -deg_to_rad(18.0)).rotated(axis, TAU * k / 6.0)
		var w := axis.cross(spoke) * 0.002
		var a := center + spoke * 0.048
		var b := center + spoke * 0.11
		_quad(a - w, a + w, b + w, b - w, ANODIZED)
		_quad(b - w, b + w, b + w - axis * 0.011, b - w - axis * 0.011, GRAPHITE)


func _bell(center: Vector3) -> void:
	# Rolled metal lip and dark taper into the nozzle. Leave the mouth open.
	_ring(center + Vector3.BACK * 0.002, Vector3.BACK, 0.040, 0.045, -0.002, MACHINED)
	_ring(center + Vector3.BACK * 0.002, Vector3.BACK, 0.045, 0.046, -0.009, ANODIZED)
	_ring(center + Vector3.BACK * 0.002, Vector3.BACK, 0.040, 0.034, -0.015, GRAPHITE)


func _ring(origin: Vector3, axis: Vector3, inner: float, outer: float, depth: float, color: Color, segments := 32) -> void:
	var end := origin + axis * depth
	for i in segments:
		var a := Vector3.RIGHT.rotated(axis, TAU * i / segments)
		var b := a.rotated(axis, TAU / segments)
		_quad(origin + a * inner, origin + b * inner, end + b * outer, end + a * outer, color)


func _plate_hardware(side: float) -> void:
	# Screws normal to the 13 degree rake of the stamped plate. The dark
	# centre of the driver recess sits 1.2 mm below the bevelled head.
	var axis := Vector3(0.0, 0.22495, 0.97437)
	for y: float in [-0.048, 0.048]:
		var base := Vector3(0.12 * side, 0.6651, 2.22469) + axis.cross(Vector3.RIGHT) * y
		_ring(base, axis, 0.0062, 0.0055, 0.001, GRAPHITE, 12)
		_ring(base + axis * 0.001, axis, 0.0055, 0.0044, 0.0018, ANODIZED, 12)
		_ring(base + axis * 0.0028, axis, 0.0044, 0.0020, 0.0, MACHINED, 12)
		_ring(base + axis * 0.0028, axis, 0.002, 0.0, -0.0012, GRAPHITE, 12)


func _extractors(side: float) -> void:
	# Deep louvres in the quarter-panel outlets. Keep the blades back
	# from the lip of the wing and clear of the brake lamp in the shelf.
	for row in 6:
		var y := 0.595 + row * 0.025
		var a := Vector3(side * (0.525 + 0.062 * smoothstep(0.665, 0.73, y)), y, 2.125)
		var b := Vector3(side * 0.817, y, 2.069)
		var fold := Vector3(0.0, 0.009, -0.018)
		var edge := Vector3(0.0, -0.003, -0.001)
		_quad(a, b, b + fold, a + fold, Color("#35393b"))
		_quad(a, b, b + edge, a + edge, ANODIZED)
		var under := Vector3(0, -0.008, -0.038)
		_quad(a + edge, b + edge, b + under, a + under, GRAPHITE)
		_quad(a, a + fold, a + under, a + edge, GRAPHITE)
	for u: float in [0.44, 0.82]:
		var p := Vector3(side * lerpf(0.545, 0.817, u), 0.576, lerpf(2.125, 2.069, u) + 0.001)
		var q := p + Vector3.UP * 0.168
		var w := Vector3.RIGHT * 0.002
		_quad(p - w, q - w, q + w, p + w, GRAPHITE)
