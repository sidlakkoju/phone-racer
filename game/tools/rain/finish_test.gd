extends SceneTree
## PHONE_RACER_PORT=0 godot --path game --headless --script res://tools/rain/finish_test.gd
## Exercise the desktop adapter directly. The production selector deliberately
## leaves it out of headless builds, web exports, and the mobile renderer.

const Finish := preload("finish.gd")
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, description: String) -> void:
	print(("PASS " if ok else "FAIL ") + description)
	failed = failed or not ok


func _run() -> void:
	for id: String in ["roadster", "gt3rs"]:
		await _car(id)
	_lightweight_gt3()
	_roadster_returns()
	quit(1 if failed else 0)


func _car(id: String) -> void:
	var car := Car.new()
	car.definition = CarCatalog.find(id)
	car.body_color = car.definition.paint(0)
	root.add_child(car)
	var shell := car.model().scene
	var wheel := car.find_child("wheel_fl", true, false) as MeshInstance3D
	var original := wheel.mesh
	var light := car._lights.beams[0]
	var mask := light.light_cull_mask
	var tail := shell.get_node("light_tail") as MeshInstance3D
	var original_tail := tail.material_override
	var adapter := Finish.new()
	adapter.fit(car)
	car._finish = adapter
	adapter.update(false, true)
	if id == "gt3rs":
		var strip := tail.material_override as ShaderMaterial
		for state in ["on", "off"]:
			car.model().actuators.set_control("headlights", state)
			car._lights._process(0.0)
			var power := CarLights.TAIL_NIGHT if state == "on" else CarLights.TAIL_DAY
			_check(strip != null and is_equal_approx(strip.get_shader_parameter("power"), power), "GT3 opponent running light " + state)
	_check(wheel.mesh == original and not shell.has_node("RearMonitor"), id + " opponents keep the stock meshes")
	adapter.update(true, false)
	_check(shell.has_node("Pilot") and not shell.has_node("Windscreen"), id + " dry cockpit")
	_check(adapter.paint.next_pass == null and not adapter.screen.get_shader_parameter("wet"), id + " dry lacquer and glass")
	var panels := car.model().paint_material
	_check(adapter.paint.get_shader_parameter("matte") == (id == "roadster"), id + " default catalog finish")
	if id == "roadster":
		_check(panels.roughness > 0.6 and panels.metallic == 0.0 and not panels.clearcoat_enabled, "Ano White has no metallic flake or clearcoat")
	else:
		_check(adapter.paint.get_shader_parameter("silver") and adapter.paint.get_shader_parameter("branded"), "GT Silver metallic and factory side graphics")
		_check(shell.has_node("GT3Rear/Mount/Plate") and shell.has_node("GT3Rear/Tailpipes") and shell.has_node("GT3Exhaust"), "GT3 rear hardware and running exhaust")
		var rim := _finish(wheel, "rim")
		var tyre := _finish(wheel, "rubber")
		_check(rim != null and tyre != null and rim.get_shader_parameter("branded") and tyre.get_shader_parameter("branded") \
				and rim.get_shader_parameter("mould") is Texture2D and rim.get_shader_parameter("mould") == tyre.get_shader_parameter("mould"), "GT3 centre lock and tyre share one mould atlas")
		var body := shell.get_node("body") as MeshInstance3D
		var grille := _finish(body, "mesh")
		var roof := _finish(body, "carbon")
		_check(grille != null and roof != null and grille.get_shader_parameter("grille") \
				and not roof.get_shader_parameter("grille") and adapter.beaded.has(roof) and not adapter.beaded.has(grille), "GT3 roof catches rain while the radiator stays open")
	var tint := car.definition.paint(1)
	car.set_paint(tint)
	_check(adapter.paint.get_shader_parameter("base") == tint and not adapter.paint.get_shader_parameter("racing"), id + " catalog paint")
	if id == "roadster":
		_check(not adapter.paint.get_shader_parameter("matte") and panels.roughness < 0.6, "changing color restores the original gloss")
		car.set_paint(car.definition.paint(0))
		car.model()._update_finish()
		_check(panels.next_pass == null and not panels.clearcoat_enabled and adapter.paint.get_shader_parameter("matte"), "relighting keeps Ano White matte")
		car.set_paint(tint)
		var covers := false
		for i in wheel.mesh.get_surface_count():
			covers = covers or wheel.mesh.surface_get_material(i).resource_name == "rim_disc"
		_check(wheel.mesh == original and covers, "Roadster keeps the factory aero inserts")
		_check(shell.find_children("DoorSeals", "", true, false).size() == 2, "Roadster door seals")
		_check_cabin(shell)
		_check(car._lights._tail_glare.is_empty(), "Roadster tail ribbon has no discrete glare sprites")
		var bar := shell.get_node("light_bar_front") as MeshInstance3D
		_check(bar.get_active_material(0) == adapter.optics[car.model().drl_material], "factory running light uses the continuous diffuser")
		var lens := tail.get_active_material(0) as ShaderMaterial
		for state in ["off", "on"]:
			car.model().actuators.set_control("headlights", state)
			car._lights._process(0.0)
			var power := CarLights.RIBBON_NIGHT if state == "on" else CarLights.RIBBON_DAY
			_check(lens != null and is_equal_approx(lens.get_shader_parameter("power"), power), "Ribbon responds to lights " + state)
	else:
		_check(not adapter.paint.get_shader_parameter("silver"), "Guards Red uses solid pigment")
		_check(car._lights._drl == [shell.get_node("light_head")], "GT3 retains original projector controls")
	# An opponent can be watched in rain without owning a wiper or a cabin.
	car.set_physics_process(false)
	car.speed = 50.0
	adapter.update(true, true)
	var fallback := adapter.exterior
	await process_frame
	await process_frame
	var moving: Vector4 = adapter.rain.get_shader_parameter("cycle")
	_check(moving.w > 0.0 and adapter.screen.get_shader_parameter("cycle") == moving \
			and not shell.has_node("Windscreen"), id + " spectator airflow reaches paint and glass")
	paused = true
	await process_frame
	await process_frame
	_check(adapter.rain.get_shader_parameter("cycle") == moving, id + " spectator beads pause")
	paused = false
	car.speed = 0.0
	await process_frame
	_check(adapter.rain.get_shader_parameter("cycle").z > moving.z and adapter.rain.get_shader_parameter("air") == 0.0, id + " stationary runoff resumes")
	car.set_rain(true)
	adapter.update(true, true)
	var blade := shell.get_node("Windscreen")
	car.speed = 25.0
	await process_frame
	var takeover: Vector4 = adapter.rain.get_shader_parameter("cycle")
	_check(not is_instance_valid(fallback) and adapter.rain.get_shader_parameter("air") == 0.5 \
			and is_equal_approx(takeover.z, blade.rain_time), id + " wiper takes over exterior timing")
	_check(adapter.paint.next_pass == adapter.rain and blade.runoff.has(adapter.rain), id + " water follows the exterior panels")
	_check(blade.outside == adapter.screen and adapter.screen.get_shader_parameter("tandem") == (id == "gt3rs"), id + " exterior and interior share blade motion")
	var mirror := shell.get_node("RearMonitor")
	adapter.update(true, true)
	_check(shell.get_node("RearMonitor") == mirror and shell.find_children("Pilot*", "", true, false).size() == 1, id + " relighting reuses the cabin")
	adapter.update(false, true)
	if id == "gt3rs":
		_check(not shell.has_node("GT3Rear") and not shell.has_node("GT3Exhaust"), "GT3 releases rear hardware and vapor when leaving focus")
	_check(wheel.mesh == original and blade.outside == null and blade.runoff.is_empty() and not shell.has_node("RearMonitor"), id + " leaving spectator focus frees close-up parts")
	adapter.update(true, true)
	car.set_rain(false)
	adapter.update(true, false)
	_check(adapter.paint.next_pass == null and not shell.has_node("Windscreen"), id + " dry switch clears water")
	adapter.restore()
	_check(tail.material_override == original_tail, id + " restores the original tail material")
	_check(light.light_cull_mask == mask and not shell.has_node("Pilot") and car.model().paint_material.albedo_color == tint, id + " lower tier restores original lights and paint")
	if id == "roadster":
		_check_cabin(shell)
	elif id == "gt3rs":
		_check(_finish(wheel, "rim") == null and _finish(wheel, "rubber") == null, "GT3 restores wheel materials")
	car.contact_shadow = false
	car.process_mode = Node.PROCESS_MODE_DISABLED
	car.speed = 0.0
	adapter.fit(car)
	adapter.update(true, true)
	if id == "gt3rs":
		_check(shell.has_node("GT3Rear") and not shell.has_node("GT3Exhaust"), "GT3 parked preview keeps its tailpipes without vapor")
	fallback = adapter.exterior
	await process_frame
	_check(adapter.rain.get_shader_parameter("cycle").w < 0.0, id + " parked preview drains with driving disabled")
	adapter.update(true, false)
	_check(not is_instance_valid(fallback) and not shell.has_node("RearMonitor") \
			and not shell.has_node("Pilot"), id + " parked preview clears rain without camera or driver")
	adapter.update(true, true)
	fallback = adapter.exterior
	adapter.restore()
	_check(not is_instance_valid(fallback), id + " leaving a wet preview releases its clock")
	car.free()


func _check_cabin(shell: Node3D) -> void:
	var panels := {
		"dash": ["cabin_suede"],
		"interior": ["headliner", "pillar_suede"],
		"steering_wheel": ["yoke_hide", "yoke_suede"],
	}
	for part in panels:
		var mesh := shell.find_child(part, true, false) as MeshInstance3D
		for key in panels[part]:
			var trim := _surface(mesh, key) as StandardMaterial3D
			_check(trim != null and trim.vertex_color_use_as_albedo and trim.normal_texture != null \
					and trim.cull_mode == BaseMaterial3D.CULL_DISABLED, key + " keeps contact shading, grain and both faces")
			_check(trim != null and (trim.albedo_color.v > 0.85 if key == "yoke_suede" else trim.albedo_color.v < 0.25), "Roadster trim colour for " + key)


func _finish(part: MeshInstance3D, key: String) -> ShaderMaterial:
	return _surface(part, key) as ShaderMaterial


func _surface(part: MeshInstance3D, key: String) -> Material:
	for i in part.mesh.get_surface_count():
		if part.mesh.surface_get_material(i).resource_name == key:
			return part.get_active_material(i)
	return null


func _lightweight_gt3() -> void:
	var settings := Graphics.settings
	Graphics.settings = Graphics.DEFAULT.duplicate()
	var def := CarCatalog.find("gt3rs").duplicate() as CarDefinition
	def.detailed_model_path = ""
	var car := Showroom.parked_car(def, def.paint(0))
	root.add_child(car)
	var shell := car.model().scene
	var cabin := shell.get_node("interior") as MeshInstance3D
	var wing := shell.get_node("wing_main") as MeshInstance3D
	var adapter := Finish.new()
	adapter.fit(car)
	adapter.update(true, true)
	var faded := _surface(cabin, "carbon") as StandardMaterial3D
	_check(faded.next_pass == null and _surface(wing, "carbon").next_pass == adapter.rain, "Lightweight GT3 keeps the cabin dry through the glass")
	car.set_interior_view(true)
	var trim := _surface(cabin, "carbon") as StandardMaterial3D
	_check(trim != faded and trim.clearcoat_enabled and trim.next_pass == null, "Lightweight GT3 cockpit keeps clearcoat without beads")
	car.set_interior_view(false)
	Graphics.settings = Graphics.MAX.duplicate()
	car.model().apply_graphics()
	adapter.update(false, true)
	adapter.update(true, true)
	_check(_surface(cabin, "carbon").next_pass == null and _surface(wing, "carbon").next_pass == adapter.rain, "Lightweight GT3 keeps rain outside after reselection on Max")
	adapter.update(true, false)
	_check(_surface(wing, "carbon").next_pass == null, "Lightweight GT3 wing dries with the weather")
	adapter.restore()
	car.free()
	Graphics.settings = settings


# A second parked Roadster can wear another trim and be wet while the
# selected car dries. Exercise the materials the renderer actually draws.
func _roadster_returns() -> void:
	var settings := Graphics.settings
	Graphics.settings = Graphics.DEFAULT.duplicate()
	var def := CarCatalog.find("roadster")
	var alt := def.duplicate() as CarDefinition
	alt.trim = "thrust"
	var car := Showroom.parked_car(def, def.paint(0))
	var other := Showroom.parked_car(alt, alt.paint(1))
	root.add_child(car)
	root.add_child(other)
	var a := Finish.new()
	var b := Finish.new()
	a.fit(car)
	b.fit(other)
	var shell := car.model().scene
	var dash := shell.find_child("dash", true, false) as MeshInstance3D
	var duct := shell.find_child("body_under_duct", true, false) as MeshInstance3D
	var pack := shell.find_child("body_under_pack", true, false) as MeshInstance3D
	var second := other.model().scene.find_child("body_under_pack", true, false) as MeshInstance3D
	var stock := _surface(dash, "cabin_suede")
	a.update(true, false)
	b.update(true, true)
	var detailed := _surface(dash, "cabin_suede")
	var carbon: WeakRef = weakref(_surface(pack, "carbon"))
	var door := shell.find_child("door_l", true, false) as MeshInstance3D
	var seal := door.get_node("DoorSeals") as MeshInstance3D
	var mesh := seal.mesh
	var local := seal.transform
	car.model().actuators.set_control("door_l", "open")
	car.animate_parked(2.0)
	var shared := CarModel._faded.size()
	var stable := detailed != stock
	var wet_ok := true
	for i in 6:
		var wet := i % 2 == 0
		a.update(false, wet)
		stable = stable and _surface(dash, "cabin_suede") == stock
		a.update(true, wet)
		stable = stable and _surface(dash, "cabin_suede") == detailed and _surface(pack, "carbon") == carbon.get_ref()
		var beads := a.rain if wet else null
		wet_ok = wet_ok and _surface(duct, "carbon").next_pass == beads and _surface(pack, "carbon").next_pass == beads
		wet_ok = wet_ok and _surface(second, "carbon").next_pass == b.rain and _surface(dash, "carbon").next_pass == null
	_check(stable and CarModel._faded.size() == shared, "Repeated selections reuse the finish and restore the stock cabin between visits")
	_check(wet_ok, "Only the wet car's exterior carbon carries its own rain pass")
	var mounted := door.get_node("DoorSeals") as MeshInstance3D
	_check(not is_instance_valid(seal) and mounted.mesh == mesh and mounted.transform == local \
			and car.model().actuators.state("door_l") == 1.0, "Remounting on an open door reuses the seal in door space")
	var reach := (carbon.get_ref() as StandardMaterial3D).distance_fade_min_distance
	Graphics.settings = Graphics.MAX.duplicate()
	a.update(true, true)
	car.model().apply_graphics()
	var far := _surface(pack, "carbon") as StandardMaterial3D
	_check(is_equal_approx(far.distance_fade_min_distance, reach * Graphics.MAX.lod_scale) and far.next_pass == a.rain, "Max scales the underbody fade and keeps rain")
	Graphics.settings.lod_fade = false
	car.model().apply_graphics()
	a.update(true, false)
	_check(_surface(pack, "carbon").next_pass == null and far.next_pass == null, "Drying without fades clears the rain pass")
	Graphics.settings = Graphics.DEFAULT.duplicate()
	car.model().apply_graphics()
	_check(_surface(pack, "carbon") == carbon.get_ref() and _surface(pack, "carbon").next_pass == null, "Restoring Default keeps carbon dry")
	car.set_interior_view(true)
	var inside := _surface(dash, "cabin_suede") as StandardMaterial3D
	_check(inside.distance_fade_mode == BaseMaterial3D.DISTANCE_FADE_DISABLED and inside.rim_enabled, "Cockpit keeps full-detail suede")
	car.set_interior_view(false)
	_check(_surface(dash, "cabin_suede") == detailed, "Leaving the cabin restores the exterior fade")
	a.restore()

	# Re-enable detail while the door is still up. Compare to the first
	# closed fit, including the normals and where it mounts on the door.
	var open_pose := door.global_transform
	a.fit(car)
	a.update(true, false)
	var fitted := door.get_node("DoorSeals") as MeshInstance3D
	_check(door.global_transform == open_pose and fitted.transform == local \
			and fitted.mesh.surface_get_arrays(0) == mesh.surface_get_arrays(0), "Fitting an open door uses its closed geometry without moving it")
	var fitted_mesh := fitted.mesh
	car.model().actuators.set_control("door_l", "closed")
	car.animate_parked(2.0)
	a.update(false, false)
	a.update(true, false)
	var closed := door.get_node("DoorSeals") as MeshInstance3D
	_check(car.model().actuators.state("door_l") == 0.0 and closed.mesh == fitted_mesh \
			and closed.transform == local, "Closing and reselecting keeps the same seal flush")
	a.restore()
	b.restore()
	car.free()
	other.free()
	Graphics.settings = settings
	_check(carbon.get_ref() == null, "Retiring a shell releases its faded carbon")
