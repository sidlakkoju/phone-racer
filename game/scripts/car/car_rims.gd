extends RefCounted

## In picker order, with the default first. "stock" restores the imported GLB.
const ROADSTER := {
	"stock": ["Stock", "White aero inserts"],
	"open": ["Stock Open", "No aero inserts"],
	"apex": ["Apex", "Graphite / polished lip"],
	"disc": ["Aero Disc", "Vented carbon"],
}
const GT3RS := {
	"white": ["White", "OEM split seven-spoke"],
	"black": ["Black", "OEM satin ten-spoke"],
	"stock": ["Graphite", "Factory centre lock"],
	"forge": ["Bronze", "Swept ten-spoke"],
	"silver": ["Silver", "Forged five-spoke"],
}

const WHITE := Color("f9f9fa")

static var _sets := {}
static var _enamel := {}


static func options(id: String) -> Dictionary:
	match id:
		"roadster": return ROADSTER
		"gt3rs": return GT3RS
		_: return {}


## Keep the GLB and its surface overrides intact on the same spinner.
static func prepare(w: Car.Wheel) -> void:
	var fitted := MeshInstance3D.new()
	fitted.name = "FittedWheel"
	fitted.visible = false
	w.spinner.add_child(fitted)


static func active(w: Car.Wheel) -> MeshInstance3D:
	var fitted := w.spinner.get_node_or_null("FittedWheel") as MeshInstance3D
	if fitted != null and fitted.mesh != null:
		return fitted
	return w.spinner.find_child("wheel_*", false, false) as MeshInstance3D


static func fit(car: Car) -> void:
	var style := car.rim_style
	# The lightweight and detailed GT3 RS have different tyre profiles.
	var path := car.model().scene.scene_file_path.get_base_dir() + "/rims_%s.res" % style
	for w in car.wheels:
		var stock := w.spinner.find_child("wheel_*", false, false) as MeshInstance3D
		var fitted := w.spinner.get_node("FittedWheel") as MeshInstance3D
		var previous := active(w)
		stock.visible = style == "stock"
		fitted.visible = not stock.visible
		var badge := w.spinner.find_child("branding_wheel_*", false, false) as MeshInstance3D
		if badge != null:
			badge.visible = stock.visible and car.definition.show_branding
		fitted.transform = stock.transform
		if stock.visible:
			fitted.mesh = null
		elif style == "white":
			# Retain the Porsche's forged spokes, reliefs and per-corner LODs.
			fitted.mesh = stock.mesh
		else:
			if not _sets.has(path):
				_sets[path] = _load_set(path, stock.mesh)
			fitted.mesh = _sets[path].get_meta("front" if w.front else "rear")
			# Rotate the left face out without mirroring the lettering.
			if w.left:
				fitted.rotate_y(PI)
		if fitted.visible:
			# Surface indices can change between factory and baked wheels.
			for i in fitted.mesh.get_surface_count():
				if style == "white" and fitted.mesh.surface_get_material(i).resource_name in ["rim", "chrome"]:
					fitted.set_surface_override_material(i, _white(car.definition.show_branding, w.left))
				else:
					fitted.set_surface_override_material(i, null)
			sync_overrides(fitted)
		CarPicker.refresh_mesh(previous, active(w), car.definition)


static func _white(branded: bool, left: bool) -> ShaderMaterial:
	var key := Vector2i(int(branded), int(left))
	if not _enamel.has(key):
		var mat := ShaderMaterial.new()
		mat.resource_name = "rim_white"
		mat.shader = preload("gt3_white.gdshader")
		mat.set_shader_parameter("enamel", WHITE)
		mat.set_shader_parameter("branded", branded)
		mat.set_shader_parameter("outward", -1.0 if left else 1.0)
		if branded:
			mat.set_shader_parameter("decals", preload("res://cars/gt3rs/gt3rs_decals_atlas.png"))
		_enamel[key] = mat
	return _enamel[key]


## Follow the original tyres, retained alloys and centre lock when the
## graphics tier or watched car changes. Keep the white enamel in place.
static func sync_overrides(fitted: MeshInstance3D) -> void:
	var stock := fitted.get_parent().find_child("wheel_*", false, false) as MeshInstance3D
	for i in stock.mesh.get_surface_count():
		var key := stock.mesh.surface_get_material(i).resource_name
		var layer := stock.get_surface_override_material(i)
		if fitted.mesh == stock.mesh:
			if key == "rubber":
				fitted.set_surface_override_material(i, layer)
			continue
		var mesh := fitted.mesh as ArrayMesh
		var index := mesh.surface_find_by_name(key)
		if key == "rim" and index < 0:
			index = mesh.surface_find_by_name("centre_lock")
			if not layer is ShaderMaterial:
				layer = null
		if index >= 0:
			fitted.set_surface_override_material(index, layer)


## Link the baked factory surfaces by name, independent of GLB subresource IDs.
static func _load_set(path: String, stock: Mesh) -> Resource:
	var parts: Resource = load(path)
	for axle in ["front", "rear"]:
		var mesh := parts.get_meta(axle) as ArrayMesh
		for i in stock.get_surface_count():
			var mat := stock.surface_get_material(i)
			var index := mesh.surface_find_by_name(mat.resource_name)
			if index >= 0:
				mesh.surface_set_material(index, mat)
	return parts
