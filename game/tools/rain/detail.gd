extends RefCounted
## Small exterior fittings for the hero Roadster. Dimensions in metres in
## the GLB's rest space. The seals move with the doors.

const BLACK := Color("#14171b")
const STEEL := Color("#737b84")
var surface := SurfaceTool.new()
var _seals := {}


func apply(car: Car, beads: ShaderMaterial, runoff: Array[ShaderMaterial], race_trim := false) -> void:
	var shell := car.model().scene
	hardware(car, race_trim)
	_finish_glass(car, shell, beads, runoff)
	_finish_wheels(car)
	_finish_carbon(car, shell)


func hardware(car: Car, race_trim := false) -> Array[Node]:
	var shell := car.model().scene
	# Production bodywork and lamp housings come directly from the GLB.
	var parts: Array[Node] = []
	if race_trim:
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		_tow_eye()
		parts.append(_mount(shell, "TowEye", _finish()))
	for suffix: String in ["l", "r"]:
		var door := shell.find_child("door_" + suffix, true, false) as MeshInstance3D
		var glass := shell.find_child("glass_door_" + suffix, true, false) as MeshInstance3D
		if door != null and glass != null:
			if not _seals.has(door):
				# The door skin and window share a hinge. Fit their seals at the
				# closed height even if detail was enabled with the door open.
				var hinge := car.model().actuators.rest_transform(door.get_parent_node_3d())
				var closed := hinge * door.transform
				surface.begin(Mesh.PRIMITIVE_TRIANGLES)
				_seal(glass, hinge * glass.transform, true)
				_seal(door, closed, false)
				_seals[door] = [_finish(), closed.affine_inverse()]
			var trim := _mount(door, "DoorSeals", _seals[door][0])
			trim.transform = _seals[door][1]
			parts.append(trim)
	return parts


static func roof_glass(base: StandardMaterial3D) -> StandardMaterial3D:
	var roof := base.duplicate() as StandardMaterial3D
	roof.albedo_color = Color("#241f1d")
	roof.roughness = 0.13
	roof.metallic = 0.32
	roof.metallic_specular = 0.34
	roof.clearcoat_enabled = false
	return roof


# Door, roof and windshield are surfaces of the original moving body.
# Preserve those nodes so the existing cockpit camera can still hide them.
func _finish_glass(car: Car, shell: Node3D, beads: ShaderMaterial, runoff: Array[ShaderMaterial]) -> void:
	const Screen := preload("res://scripts/rain/windscreen.gd")
	for pane: MeshInstance3D in shell.find_children("glass*", "MeshInstance3D", true, false):
		for i in pane.mesh.get_surface_count():
			var glass := pane.get_active_material(i) as StandardMaterial3D
			if glass == null or glass.resource_name not in ["glass", "glass_ws"]:
				continue
			if glass.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
				# The roof is opaque. Keep its depth and the existing reflection probe.
				var roof := roof_glass(glass)
				roof.next_pass = beads
				car.model()._set_surface(pane, i, roof)
				continue
			var layer := ShaderMaterial.new()
			layer.shader = preload("laminate.gdshader")
			layer.set_shader_parameter("roadster", true)
			if glass.resource_name == "glass_ws":
				layer.resource_name = "LaminatedScreen"
				layer.set_shader_parameter("windscreen", true)
				layer.set_shader_parameter("pivot", Screen.PIVOT)
				layer.set_shader_parameter("arc", Screen.ARC)
				layer.set_shader_parameter("reach", Screen.REACH)
				layer.set_shader_parameter("stroke", Screen.STROKE)
			else:
				runoff.append(layer)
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


func _finish() -> ArrayMesh:
	var metal := StandardMaterial3D.new()
	metal.vertex_color_use_as_albedo = true
	metal.vertex_color_is_srgb = true
	metal.roughness = 0.31
	metal.metallic = 0.45
	metal.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.set_material(metal)
	surface.generate_normals()
	surface.index()
	var mesh := surface.commit()
	surface.clear()
	return mesh


func _mount(parent: Node3D, label: String, mesh: Mesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = mesh
	node.layers = Graphics.WATCHED_LAYER
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = 32.0
	parent.add_child(node)
	return node


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	surface.set_color(tint)
	for p: Vector3 in [a, b, c, a, c, d]:
		surface.add_vertex(p)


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


func _seal(panel: MeshInstance3D, xf: Transform3D, window: bool) -> void:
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
