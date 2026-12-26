extends RefCounted
## Desktop finish for the production cars. Only the car in focus gets the
## close-up geometry, independent wheel optics and cockpit camera. All changes
## are reversible, including when spectating a different car during a race.

const Detail := preload("detail.gd")
const Cabin := preload("cabin.gd")
const RearView := preload("rear_view.gd")
const ALLOYS := {
	"rim": Color("#41454a"), "wheel_frame": Color("#a4a6a5"),
	"wheel_gold": Color("#dbb570"), "wheel_hub": Color("#65625d"),
	"caliper_bronze": Color("#c78539"),
}
var car: Car
var model: CarModel
var roadster: bool
var light_settings: Array = []
var optics: Dictionary = {}
var surfaces: Array = []
var parts: Array[Node] = []
var paint: ShaderMaterial
var screen: ShaderMaterial
var mirror: RearView
var tinted: Array[ShaderMaterial] = []
var beaded: Array[Material] = []
var rain := ShaderMaterial.new()
var wet := false
var exterior: ExteriorRain
# Keep the trim for this shell across changes of focus. Exterior carbon
# takes this car's rain pass, even when it shares a source with the cabin.
var _interior := {}
var _exterior_carbon := {}
var _alloys := {}
var _hardware: Detail


# Spectators and showroom cars have no Windscreen node. Match its accumulated
# airflow, leaving the sweep age high so a missing blade never clears glass.
class ExteriorRain extends Node:
	var car: Car
	var layers: Array[ShaderMaterial] = []
	var cycle := Vector4(5.0, 3.0, 0.0, 0.0)

	func _init(target: Car, beads: ShaderMaterial) -> void:
		car = target
		layers.append(beads)
		process_mode = Node.PROCESS_MODE_PAUSABLE

	func _process(delta: float) -> void:
		if not car.is_visible_in_tree():
			return
		var air := smoothstep(0.0, 50.0, car.speed)
		cycle.z += delta
		cycle.w += delta * (air * 0.091 - 0.005)
		for layer in layers:
			layer.set_shader_parameter("cycle", cycle)
			layer.set_shader_parameter("air", air)


func fit(target: Car) -> void:
	car = target
	model = car.model()
	roadster = car.definition.id == "roadster"
	rain.shader = preload("beads.gdshader")
	# Keep the grazing beam off vertical bumpers in traffic. Additive glare
	# must output coverage in the reflection camera, even on opponents.
	var lights := car._lights
	# The HD Porsche's running light spans the rear of the car. Filter it
	# on opponents too. Brake and reversing lights have separate meshes.
	if not roadster and model.scene.has_node("glass_headlights"):
		var tail := model.scene.get_node_or_null("light_tail") as MeshInstance3D
		if tail != null and model.tail_material != null:
			var strip := ShaderMaterial.new()
			strip.shader = preload("gt3_tail.gdshader")
			_change(tail, &"material_override", strip)
			optics[model.tail_material] = strip
			lights.lamps_changed.connect(_sync_lamps)
			_sync_lamps()
	for halo: MeshInstance3D in lights._head_glare + lights._tail_glare:
		var lens := (halo.mesh as QuadMesh).material as ShaderMaterial
		_change(lens, &"shader", Graphics.shader("res://scripts/car/car_glare.gdshader", false, "WET_ROAD"))
	for beam in lights.beams:
		_change(beam, &"light_specular", 0.012)
		_change(beam, &"light_volumetric_fog_energy", 0.0)
		_change(beam, &"light_cull_mask", Graphics.ALL_LAYERS & ~Graphics.CAR_LAYER & ~Graphics.WATCHED_LAYER)
	if lights.rear != null:
		_change(lights.rear, &"light_volumetric_fog_energy", 0.3)
		_change(lights.rear, &"omni_attenuation", 2.6)
		_change(lights.rear, &"light_specular", 0.12)


func _change(target: Object, key: StringName, value: Variant) -> void:
	light_settings.append([target, key, target.get(key)])
	_set_light_setting(target, key, value)


func _set_light_setting(target: Object, key: StringName, value: Variant) -> void:
	# Detach a live projector from its old receiver list before a tier
	# switch. CarLights re-enables it on the next lighting update.
	if key == &"light_cull_mask" and target is Light3D:
		(target as Light3D).visible = false
	target.set(key, value)


func update(watched: bool, raining: bool) -> void:
	if not watched:
		_remove_detail()
		return
	if car.contact_shadow and model.steering_wheel != null and not model.scene.has_node("Pilot"):
		preload("res://scripts/rain/driver.gd").new().fit(car)
	var first := paint == null
	if first:
		_detail()
	elif mirror != null:
		mirror.relight()
	if first or wet != raining:
		wet = raining
		paint.set_shader_parameter("wet", wet)
		for glass in tinted:
			glass.set_shader_parameter("wet", wet)
		for layer in beaded:
			CarModel.set_next_pass(layer, rain if wet else null)
		bind_screen(model.scene.get_node_or_null("Windscreen"))


func set_paint(color: Color) -> void:
	if paint != null:
		paint.set_shader_parameter("base", color)
		paint.set_shader_parameter("matte", model.matte_paint)
		if not roadster:
			paint.set_shader_parameter("silver", color.is_equal_approx(car.definition.paint(0)))


func bind_screen(blade: Node) -> void:
	if exterior != null:
		exterior.free()
		exterior = null
	if blade == null:
		if wet:
			exterior = ExteriorRain.new(car, rain)
			exterior.layers.append_array(tinted)
			model.scene.add_child(exterior)
		return
	blade.outside = screen if wet else null
	blade.runoff.clear()
	if not wet:
		return
	if screen != null:
		blade._configure(screen)
	blade.runoff.append(rain)
	for glass in tinted:
		if glass != screen:
			blade.runoff.append(glass)


func _detail() -> void:
	paint = ShaderMaterial.new()
	var hd_gt3 := not roadster and model.scene.has_node("glass_headlights")
	var forged: ShaderMaterial
	if roadster:
		paint.shader = preload("enamel.gdshader")
	else:
		paint.shader = Graphics.shader("res://tools/rain/enamel.gdshader", false, "GT3RS")
		# Only the lightweight model already carries side graphics.
		paint.set_shader_parameter("branded", hd_gt3 and car.definition.show_branding)
		paint.set_shader_parameter("script_atlas", preload("res://cars/gt3rs/gt3rs_decals_atlas.png"))
		if hd_gt3:
			paint.set_shader_parameter("deck_script", preload("assets/gt3_script.svg"))
			forged = ShaderMaterial.new()
			forged.shader = preload("gt3_rim.gdshader")
			forged.set_shader_parameter("mould", preload("assets/gt3_sidewall.png"))
			forged.set_shader_parameter("branded", car.definition.show_branding)
	paint.set_shader_parameter("grain", preload("res://env/surfaces/noise.webp"))
	paint.set_shader_parameter("racing", false)
	set_paint(car.body_color)
	beaded.append(paint)
	for mi: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		# Fitted wheels inherit the stock overrides by name when rims change.
		if mi.mesh == null or mi.material_override != null or mi.name == "FittedWheel":
			continue
		for i in mi.mesh.get_surface_count():
			var source := mi.mesh.surface_get_material(i) as StandardMaterial3D
			if source == null:
				continue
			var original: Material = mi.get_meta("gfx_base")[i] if mi.has_meta("gfx_base") else mi.get_surface_override_material(i)
			var base := (original if original != null else source) as StandardMaterial3D
			if base == null:
				continue
			var key := source.resource_name
			var layer: Material
			if base == model.paint_material:
				layer = paint
			elif roadster and mi.name in ["interior", "steering_wheel", "dash", "door_card_l", "door_card_r"]:
				if not _interior.has(base):
					_interior[base] = Cabin._finish(base)
				layer = _interior[base]
			elif mi.name.begins_with("glass") and key in ["glass", "glass_ws"]:
				layer = _glass(mi, base, key)
			elif key == ("tyre_wall" if roadster else "rubber") and mi.name.match("wheel_??"):
				layer = _tyre(mi, base)
			elif roadster and base in [model.tail_material, model.drl_material, model.head_material]:
				layer = _optics(base)
			elif mi.name == "glass_headlights":
				layer = base.duplicate()
				beaded.append(layer)
			elif key == "rim" and forged != null:
				layer = forged
			elif key in ALLOYS:
				if not _alloys.has(base):
					_alloys[base] = _alloy(base, key)
				layer = _alloys[base]
			elif hd_gt3 and key in ["carbon", "mesh"]:
				var weave := ShaderMaterial.new()
				weave.shader = preload("gt3_weave.gdshader")
				weave.set_shader_parameter("pattern", base.albedo_texture)
				weave.set_shader_parameter("grille", key == "mesh")
				layer = weave
				if key == "carbon":
					beaded.append(layer)
			elif key == "carbon" and (not roadster or mi.name.begins_with("body")):
				# The lightweight GT3 uses the wing's carbon in the cabin.
				# Both get clearcoat, but only exterior trim takes the rain pass.
				var cabin := model._cabin.has(mi)
				var finishes := _interior if cabin else _exterior_carbon
				if not finishes.has(base):
					var carbon := base.duplicate() as StandardMaterial3D
					carbon.roughness = 0.36
					carbon.clearcoat_enabled = true
					carbon.clearcoat = 0.47
					carbon.clearcoat_roughness = 0.23
					finishes[base] = carbon
				layer = finishes[base]
				if not cabin and not beaded.has(layer):
					beaded.append(layer)
			if layer != null:
				surfaces.append([mi, i, original])
				model._set_surface(mi, i, layer)
	if roadster:
		car._lights.lamps_changed.connect(_sync_lamps)
		_sync_lamps()
		if _hardware == null:
			_hardware = Detail.new()
		parts = _hardware.hardware(car)
	elif hd_gt3:
		parts.append(preload("gt3_rear.gd").fit(model))
		if car.contact_shadow:
			var vapor := preload("gt3_exhaust.gd").new(car)
			parts.append(vapor)
			model.scene.add_child(vapor)
	# Showroom previews keep their exterior finish without a live camera
	# or driver. Only a car with a driving viewpoint needs either.
	if not car.contact_shadow:
		return
	mirror = RearView.new()
	if roadster:
		mirror.fit(car, Vector2(0.206, 0.057), Vector3(-0.038, 1.0352, -0.343), Vector3(7, -8, 0))
	else:
		mirror.fit(car, Vector2(0.234, 0.051), Vector3(-0.0034, 1.0952, -0.258), Vector3(5, -5, 0))
	parts.append(mirror.monitor)
	parts.append(mirror)


func _glass(mi: MeshInstance3D, base: StandardMaterial3D, key: String) -> Material:
	if roadster and base.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
		var roof := Detail.roof_glass(base)
		beaded.append(roof)
		return roof
	var pane := ShaderMaterial.new()
	pane.shader = preload("laminate.gdshader")
	pane.set_shader_parameter("roadster", roadster)
	if key == "glass_ws" or (not roadster and mi.name == "glass"):
		screen = pane
		screen.resource_name = "LaminatedScreen"
		screen.set_shader_parameter("windscreen", true)
		screen.set_shader_parameter("tandem", not roadster)
	tinted.append(pane)
	return pane


func _tyre(wheel: MeshInstance3D, source: StandardMaterial3D) -> ShaderMaterial:
	var tyre := ShaderMaterial.new()
	var box := wheel.get_aabb()
	if roadster:
		tyre.shader = preload("tyre.gdshader")
		tyre.set_shader_parameter("markings", source.albedo_texture)
		tyre.set_shader_parameter("relief", source.normal_texture)
		tyre.set_shader_parameter("radius", box.size.y * 0.5)
	else:
		tyre.shader = preload("gt3_tyre.gdshader")
		tyre.set_shader_parameter("mould", preload("assets/gt3_sidewall.png"))
		tyre.set_shader_parameter("branded", car.definition.show_branding)
		tyre.set_shader_parameter("casing", Vector3(box.get_center().x, box.size.x * 0.5, box.size.y * 0.5))
	return tyre


func _alloy(base: StandardMaterial3D, key: String) -> StandardMaterial3D:
	var metal := base.duplicate() as StandardMaterial3D
	metal.albedo_color = ALLOYS[key]
	metal.metallic = 0.83
	metal.roughness = 0.24
	return metal


func _optics(source: StandardMaterial3D) -> ShaderMaterial:
	var lens := ShaderMaterial.new()
	lens.shader = preload("light_guide.gdshader")
	lens.set_shader_parameter("kind", [model.tail_material, model.drl_material, model.head_material].find(source))
	optics[source] = lens
	return lens


func _sync_lamps() -> void:
	for source in optics:
		optics[source].set_shader_parameter("power", source.emission_energy_multiplier)


func _remove_detail() -> void:
	if paint == null:
		return
	if roadster:
		car._lights.lamps_changed.disconnect(_sync_lamps)
		optics.clear()
	var pilot := model.scene.get_node_or_null("Pilot")
	if pilot != null and not car._rain:
		pilot.free()
	wet = false
	bind_screen(model.scene.get_node_or_null("Windscreen"))
	for part in parts:
		part.free()
	for s in surfaces:
		model._set_surface(s[0], s[1], s[2])
	parts.clear()
	surfaces.clear()
	tinted.clear()
	beaded.clear()
	screen = null
	paint = null
	mirror = null


func restore() -> void:
	_remove_detail()
	_interior.clear()
	_exterior_carbon.clear()
	_alloys.clear()
	_hardware = null
	if not optics.is_empty():
		car._lights.lamps_changed.disconnect(_sync_lamps)
		optics.clear()
	for setting in light_settings:
		_set_light_setting(setting[0], setting[1], setting[2])
	light_settings.clear()
