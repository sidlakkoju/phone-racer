extends RefCounted
## Exterior triangle batches in each moving part's local frame. Cache paths
## and packed arrays, never nodes belonging to a particular race or car.

enum { PAINT = 5, TRIM, GLASS, TAIL, HEAD, METAL }
# Linear colors. Lamp intensities are applied when shading the hit.
const COLORS := {
	TRIM: Color(0.021, 0.023, 0.026),
	GLASS: Color(0.016, 0.031, 0.043),
	TAIL: Color(1.0, 0.024, 0.008),
	HEAD: Color(0.90, 0.95, 1.0),
	METAL: Color(0.23, 0.25, 0.27),
}
const SHELL := [
	"body", "bumper", "wing_", "aero_", "skirt_", "flap_", "bargeboard_",
	"door_l", "door_r", "glass", "trunk", "headlight_", "light_",
	"branding_plate", "thruster_fairing", "thruster_rear",
]
const BRAKES := ["disc_", "caliper_"]

var smooth_glass := false
var compact := false
var _cache := {}


class Batch:
	var path: NodePath
	var kind: int
	var tint := Color.TRANSPARENT
	var enamel := false
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var normals := PackedVector2Array()

	func append(mesh: Mesh, surface: int, xf: Transform3D, compact: bool) -> void:
		var arrays := mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var start := vertices.size()
		vertices.append_array(xf * points)
		if not compact and kind == GLASS and arrays[Mesh.ARRAY_NORMAL] != null:
			var transform := xf.basis.inverse().transposed()
			for normal: Vector3 in arrays[Mesh.ARRAY_NORMAL]:
				normals.append((transform * normal).normalized().octahedron_encode())
		# Desktop simplifies only dense trim and wheels. On the phone use
		# the second imported LOD where available, keeping the full lamps.
		# Only meshes below 65,536 vertices have 16-bit index buffers.
		var reduce := kind in [TRIM, METAL] and points.size() > 1200
		if compact:
			reduce = kind not in [HEAD, TAIL] and points.size() > 256
		if reduce and points.size() < 65536:
			var lods: Array = RenderingServer.mesh_get_surface(mesh.get_rid(), surface).get("lods", [])
			if not lods.is_empty():
				var level := 1 if compact and lods.size() > 1 else 0
				var data: PackedByteArray = lods[level].index_data
				var reduced := PackedInt32Array()
				reduced.resize(data.size() / 2)
				for i in reduced.size():
					reduced[i] = data.decode_u16(i * 2) + start
				indices.append_array(reduced)
				return
		if arrays[Mesh.ARRAY_INDEX] == null:
			for i in points.size():
				indices.append(start + i)
			return
		var local: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if start != 0:
			for i in local.size():
				local[i] += start
		indices.append_array(local)


func collect(car: Car, emit: Callable) -> void:
	if not car.visuals:
		return
	var model := car.model()
	if model == null:
		_classic(car, emit)
		return
	var key := car.definition.model_path() + "|" + car.definition.trim
	var paint := car.body_color.srgb_to_linear()
	# Use the diffuse response for matte panels on secondary desktop rays.
	# The compact Metal mesh shares one body ID across all paints.
	_emit_parts(model.scene, key, paint, emit, model.matte_paint and not compact)
	var roadster := car.definition.id == "roadster"
	var caliper := Color.TRANSPARENT
	if roadster and not compact:
		caliper = Car.Brakes.COLORS[Car.Brakes.IDS.find(car.roadster_calipers)].srgb_to_linear()
	for i in car.wheels.size():
		var wheel := car.wheels[i]
		var name := "wheel_" + String(CarModel.WHEEL_KEYS[i])
		var rim := Car.Rims.active(wheel)
		if rim == null or rim.mesh == null:
			continue
		var variant := key + "|" + name + "|" + car.rim_style
		_emit_parts(wheel.spinner, variant, paint, emit, false, rim, caliper)


func _emit_parts(root: Node3D, key: String, paint: Color, emit: Callable, matte: bool, rim: MeshInstance3D = null, caliper := Color.TRANSPARENT) -> void:
	if not _cache.has(key):
		_cache[key] = _bake(root, rim)
	for batch: Batch in _cache[key]:
		var frame := root.get_node(batch.path) as Node3D
		var color: Color = paint if batch.kind == PAINT else COLORS[batch.kind]
		var kind := TRIM if matte and batch.kind == PAINT else batch.kind
		if batch.enamel:
			color = caliper
			kind = PAINT
		elif batch.tint.a > 0.0:
			color = batch.tint
		if smooth_glass and batch.kind == GLASS and batch.normals.size() == batch.vertices.size():
			emit.call(batch.vertices, batch.indices, color, batch.kind, frame, Transform3D.IDENTITY, batch.normals)
		else:
			emit.call(batch.vertices, batch.indices, color, kind, frame, Transform3D.IDENTITY)


func _bake(root: Node3D, rim: MeshInstance3D) -> Array[Batch]:
	var out: Array[Batch] = []
	var groups := {}
	# Bind wheel parts relative to the spinner. The caliper frame is its
	# parent, while the tire, spokes and rotor all rotate with the spinner.
	var source := root.get_parent() if rim != null else root
	for mi: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
		var name := String(mi.name)
		if not mi.mesh is ArrayMesh or (mi != rim and not CarModel._named(name, BRAKES if rim != null else SHELL)):
			continue
		# Most panels ride on their parent's hinge. Skirts and pushrods
		# move on their own axis, so keep their transforms live too.
		var extras: Dictionary = mi.get_meta("extras", {})
		var frame := mi.get_parent() as Node3D
		if extras.has("deploy_m") or extras.has("open_axis") or extras.has("stroke_m"):
			frame = mi
		if not groups.has(frame):
			groups[frame] = {}
		var by_kind: Dictionary = groups[frame]
		for i in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(i)
			if mat == null:
				continue
			var kind := _kind(name, mat.resource_name)
			if kind < 0:
				continue
			# Separate the coated surfaces on desktop. Repainting can reuse
			# the same geometry. Metal has a fixed six-material palette.
			var enamel := not compact and mat.resource_name == "caliper_enamel"
			var white := not compact and mat.resource_name == "rim" and mi.get_active_material(i).resource_name == "rim_white"
			var face := white or (not compact and mat.resource_name in ["rim_disc", "rim_face"])
			var group := mat.resource_name if enamel or face else str(kind)
			if not by_kind.has(group):
				var batch := Batch.new()
				batch.path = root.get_path_to(frame)
				batch.kind = kind
				batch.enamel = enamel
				if white:
					batch.tint = Car.Rims.WHITE.srgb_to_linear()
				elif face and mat is StandardMaterial3D:
					batch.tint = mat.albedo_color.srgb_to_linear()
				by_kind[group] = batch
				out.append(batch)
			by_kind[group].append(mi.mesh, i, Transform3D.IDENTITY if frame == mi else mi.transform, compact)
	return out


func _kind(name: String, material: String) -> int:
	if name.begins_with("light_bar") or (name == "light_head" and material.begins_with("light")):
		return HEAD
	# Only the running lights are always emissive. Visible brake-only
	# elements get the actual lamp state from the rendered color buffer.
	if name == "light_tail" and material.begins_with("light"):
		return TAIL
	if material.begins_with("paint"):
		return PAINT
	if material in ["glass", "glass_ws"]:
		return GLASS
	if material == "lens":
		# Do not occlude the GT3 projectors with the clear lens cover.
		return -1
	if name == "FittedWheel" and material in ["aluminium", "rim_face", "rim_edge"]:
		return METAL
	if name.begins_with("caliper_") or material in [
			"rim", "rim_disc", "wheel_frame", "wheel_hub", "wheel_gold", "chrome", "disc", "titanium"]:
		return METAL
	return TRIM


# The original Classic boxes also bound the rounded wet-weather shell.
func _classic(car: Car, emit: Callable) -> void:
	var parents := [car._visual_root, car._lights]
	for wheel in car.wheels:
		parents.append(wheel.spinner)
	for parent: Node3D in parents:
		if parent == null:
			continue
		for child in parent.get_children():
			if child is MeshInstance3D:
				_primitive(car, child, emit)


func _primitive(car: Car, mi: MeshInstance3D, emit: Callable) -> void:
	if not (mi.mesh is BoxMesh or mi.mesh is CylinderMesh):
		return
	var kind := TRIM
	if mi.get_parent() == car._lights:
		kind = HEAD if mi.position.z < 0.0 else TAIL
	elif mi.get_parent() == car._visual_root:
		if mi.get_active_material(0) in car._paint_materials:
			kind = PAINT
		elif mi.position.y > 0.3:
			kind = GLASS
	elif mi.mesh is BoxMesh:
		kind = METAL
	var arrays := mi.mesh.surface_get_arrays(0)
	var color: Color = car.body_color.srgb_to_linear() if kind == PAINT else COLORS[kind]
	emit.call(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX], color, kind, mi, Transform3D.IDENTITY)
