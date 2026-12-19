extends RefCounted
## Small exterior fittings for the hero Roadster. Dimensions in metres in
## the GLB's rest space. The window seals and releases ride on the doors.

const BLACK := Color("#14171b")
const STEEL := Color("#737b84")
const BRIGHT := Color("#d7dce0")
var surface := SurfaceTool.new()


func apply(car: Car, race_trim := false) -> void:
	var shell := car.model().scene
	hardware(car, race_trim)
	_finish_glass(car, shell)
	_finish_wheels(car)
	_finish_carbon(car, shell)


func hardware(car: Car, race_trim := false) -> Array[Node]:
	var shell := car.model().scene
	var parts: Array[Node] = [preload("body_trim.gd").new().fit(car)]
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_intake()
	_lenses()
	if race_trim:
		_tow_eye()
	parts.append(_finish(shell, "IntakeAndOptics"))
	for side in [-1.0, 1.0]:
		var suffix := "l" if side < 0 else "r"
		var door := shell.find_child("door_" + suffix, true, false) as MeshInstance3D
		var glass := shell.find_child("glass_door_" + suffix, true, false) as MeshInstance3D
		if door != null and glass != null:
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			_handle(side)
			_seal(glass, shell, true)
			_seal(door, shell, false)
			var trim := _finish(door, "WindowRubberAndRelease")
			trim.transform = door.global_transform.affine_inverse() * shell.global_transform
			parts.append(trim)
	return parts


# Remove only the aero inserts, retaining the split spokes, hubs,
# ventilated brake rotors and stationary calipers of the Roadster.
static func open_wheel(wheel: MeshInstance3D) -> void:
	for i in wheel.mesh.get_surface_count():
		if wheel.mesh.surface_get_material(i).resource_name == "rim_disc":
			var open := wheel.mesh.duplicate() as ArrayMesh
			# The imported shadow mesh still includes the disc. Its surface
			# and LOD indices no longer match the open rim.
			open.shadow_mesh = null
			open.surface_remove(i)
			wheel.mesh = open
			return


# Door, roof and windshield are surfaces of the original moving body.
# Preserve those nodes so the existing cockpit camera can still hide them.
func _finish_glass(car: Car, shell: Node3D) -> void:
	const Screen := preload("res://scripts/rain/windscreen.gd")
	for pane: MeshInstance3D in shell.find_children("glass*", "MeshInstance3D", true, false):
		for i in pane.mesh.get_surface_count():
			var glass := pane.get_active_material(i) as StandardMaterial3D
			if glass == null or glass.resource_name not in ["glass", "glass_ws"]:
				continue
			if glass.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
				# The roof is opaque. Keep its depth and the existing reflection probe.
				var roof := glass.duplicate() as StandardMaterial3D
				roof.albedo_color = Color("#1c2c30")
				roof.roughness = 0.075
				roof.metallic = 0.48
				var rain := ShaderMaterial.new()
				rain.shader = preload("beads.gdshader")
				roof.next_pass = rain
				car.model()._set_surface(pane, i, roof)
				continue
			var layer := ShaderMaterial.new()
			layer.shader = preload("laminate.gdshader")
			if glass.resource_name == "glass_ws":
				layer.resource_name = "LaminatedScreen"
				layer.set_shader_parameter("windscreen", true)
				layer.set_shader_parameter("pivot", Screen.PIVOT)
				layer.set_shader_parameter("arc", Screen.ARC)
				layer.set_shader_parameter("reach", Screen.REACH)
				layer.set_shader_parameter("stroke", Screen.STROKE)
			car.model()._set_surface(pane, i, layer)


func _finish_wheels(car: Car) -> void:
	for wheel: MeshInstance3D in car.find_children("wheel_??", "MeshInstance3D", true, false):
		for i in wheel.mesh.get_surface_count():
			var source := wheel.get_active_material(i) as StandardMaterial3D
			if source == null or source.resource_name != "tyre_wall":
				continue
			var tyre := ShaderMaterial.new()
			tyre.shader = preload("tyre.gdshader")
			tyre.set_shader_parameter("markings", source.albedo_texture)
			tyre.set_shader_parameter("relief", source.normal_texture)
			tyre.set_shader_parameter("radius", wheel.get_aabb().size.y * 0.5)
			car.model()._set_surface(wheel, i, tyre)


# Road grit takes the sheen off the low-mounted splitter and sill.
func _finish_carbon(car: Car, shell: Node3D) -> void:
	for part: MeshInstance3D in shell.find_children("body*", "MeshInstance3D", true, false):
		for i in part.mesh.get_surface_count():
			var material := part.get_active_material(i) as StandardMaterial3D
			if material == null or material.resource_name != "carbon":
				continue
			var satin := material.duplicate() as StandardMaterial3D
			satin.roughness = 0.45
			satin.clearcoat = 0.23
			satin.clearcoat_roughness = 0.29
			car.model()._set_surface(part, i, satin)


func _finish(parent: Node3D, label: String) -> MeshInstance3D:
	var metal := StandardMaterial3D.new()
	metal.vertex_color_use_as_albedo = true
	metal.vertex_color_is_srgb = true
	metal.roughness = 0.31
	metal.metallic = 0.45
	metal.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.set_material(metal)
	surface.generate_normals()
	surface.index()
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = surface.commit()
	_mount(parent, node)
	return node


func _mount(parent: Node3D, node: MeshInstance3D) -> void:
	node.layers = Graphics.WATCHED_LAYER
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = 32.0
	parent.add_child(node)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	surface.set_color(tint)
	for p: Vector3 in [a, b, c, a, c, d]:
		surface.add_vertex(p)


# The intake face follows the nose's quadratic arc. Each mirrored row
# stops under the splitter lip and leaves the central sensor uncovered.
func _intake() -> void:
	const PITCH := 0.027
	for row in 5:
		for col in range(-22, 23):
			var x := PITCH * (col + 0.5 * (row % 2))
			var y := 0.239 + 0.866 * row * PITCH
			if absf(x) > 0.585 or (y > 0.30 and absf(x) < 0.038):
				continue
			var center := Vector3(x, y, -2.256 + 0.236 * x * x + 0.114 * (y - 0.238))
			for k in 6:
				var angle := TAU * (k + 0.5) / 6.0
				var a := Vector3(cos(angle), sin(angle), 0.0) * (PITCH / sqrt(3.0))
				var b := a.rotated(Vector3.BACK, TAU / 6.0)
				a.z = 0.472 * x * a.x + 0.114 * a.y
				b.z = 0.472 * x * b.x + 0.114 * b.y
				var u := center + a * 0.87
				var v := center + b * 0.87
				_quad(center + a, center + b, v, u, Color("#565e66"))
				_quad(u, v, v + Vector3.BACK * 0.005, u + Vector3.BACK * 0.005, BLACK)


func _lenses() -> void:
	# Recessed separators across the light bar and a thin lower reveal.
	for i in range(-24, 25):
		var x := i * 0.0247
		var top := Vector3(x, 0.477, -2.329 + 0.23 * x * x)
		var base := top + Vector3(0.0, -0.021, 0.004)
		var w := Vector3.RIGHT * 0.0023
		_quad(base - w, base + w, top + w, top - w, BLACK)
		var end := base + Vector3(0.0247, 0.0, 0.23 * (0.0494 * x + 0.00061))
		_quad(base, end, end + Vector3.DOWN * 0.004, base + Vector3.DOWN * 0.004, STEEL)


func _tow_eye() -> void:
	# Forged recovery eye and its threaded boss on the driver's side.
	const ORANGE := Color("#ff5011")
	var center := Vector3(-0.399, 0.278, -2.273)
	var profile := [Vector2(0.030, 0.005), Vector2(0.030, -0.004),
		Vector2(0.034, -0.008), Vector2(0.041, -0.008),
		Vector2(0.045, -0.004), Vector2(0.045, 0.005), Vector2(0.041, 0.008),
		Vector2(0.034, 0.008)]
	for i in 32:
		var a := Vector3.RIGHT.rotated(Vector3.BACK, TAU * i / 32.0)
		var b := a.rotated(Vector3.BACK, TAU / 32.0)
		for j in profile.size():
			var p: Vector2 = profile[j]
			var q: Vector2 = profile[(j + 1) % profile.size()]
			var u := center + Vector3.BACK * p.y
			var v := center + Vector3.BACK * q.y
			_quad(u + a * p.x, u + b * p.x, v + b * q.x, v + a * q.x, ORANGE)
		var mount := center + Vector3.UP * 0.037
		var root := mount + Vector3.BACK * 0.065
		_quad(mount + a * 0.012, mount + b * 0.012, root + b * 0.012, root + a * 0.012, STEEL)


func _handle(side: float) -> void:
	# Flush metal paddle with a dark rebate fitted to the door's shoulder.
	var center := Vector3(0.983 * side, 0.744, 0.227)
	var h := Vector3(0.0, 0.011, 0.0)
	var along := Vector3(-side * 0.002, 0.009, 0.091)
	var a := center - along
	var b := center + along
	_quad(a - h, a + h, b + h, b - h, BLACK)
	var raised := Vector3(side * 0.0015, 0.0, 0.0)
	a += raised + along * 0.07
	b += raised - along * 0.26
	h *= 0.58
	_quad(a - h, a + h, b + h, b - h, STEEL)
	_quad(a + h, a + h * 1.24, b + h * 1.24, b + h, BRIGHT)


func _seal(panel: MeshInstance3D, shell: Node3D, window: bool) -> void:
	# Isolate the boundary edges of the single-skin window and outer door skin.
	var arrays := panel.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	# The importer splits vertices at UV seams. Join equal positions
	# before counting, or the seal zigzags across the window.
	var weld := {}
	for i in points.size():
		weld[points[i]] = i
	var open := {}
	for i in range(0, indices.size(), 3):
		for j in 3:
			var a: int = weld[points[indices[i + j]]]
			var b: int = weld[points[indices[i + (j + 1) % 3]]]
			var key := Vector2i(mini(a, b), maxi(a, b))
			if not open.erase(key):
				open[key] = true
	var xf := shell.global_transform.affine_inverse() * panel.global_transform
	for edge: Vector2i in open:
		var a := xf * points[edge.x]
		var b := xf * points[edge.y]
		# The skin bends inboard above the beltline. Follow that change of
		# slope so the 4 mm shut line is flush at the shoulder and rocker.
		var rise := 0.8 if window else smoothstep(0.715, 0.845, (a.y + b.y) * 0.5) * 1.6
		var normal := Vector3(signf(a.x), rise, 0.0).normalized()
		var r := normal * (0.002 if window else 0.0013)
		var w := (b - a).cross(normal).normalized() * (0.006 if window else 0.0021)
		_quad(a + r - w, a + r + w, b + r + w, b + r - w, BLACK)
