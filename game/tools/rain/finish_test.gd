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
		_car(id)
	quit(1 if failed else 0)


func _car(id: String) -> void:
	var car := Car.new()
	car.definition = CarCatalog.find(id)
	root.add_child(car)
	var shell := car.model().scene
	var wheel := car.find_child("wheel_fl", true, false) as MeshInstance3D
	var original := wheel.mesh
	var light := car._lights.beams[0]
	var mask := light.light_cull_mask
	var adapter := Finish.new()
	adapter.fit(car)
	car._finish = adapter
	adapter.update(false, true)
	_check(wheel.mesh == original and not shell.has_node("RearMonitor"), id + " opponents keep the stock meshes")
	adapter.update(true, false)
	_check(shell.has_node("Pilot") and not shell.has_node("Windscreen"), id + " dry cockpit")
	_check(adapter.paint.next_pass == null and not adapter.screen.get_shader_parameter("wet"), id + " dry lacquer and glass")
	var tint := car.definition.paint(1)
	car.set_paint(tint)
	_check(adapter.paint.get_shader_parameter("base") == tint and not adapter.paint.get_shader_parameter("racing"), id + " catalog paint")
	if id == "roadster":
		_check(wheel.mesh.get_surface_count() == original.get_surface_count() - 1, "Roadster opens the aero inserts")
		_check(shell.has_node("CabinOutlets") and shell.has_node("OpticsAndGuards"), "Roadster interior and exterior hardware")
		var tail := shell.get_node("light_tail") as MeshInstance3D
		var lens := tail.get_active_material(0) as ShaderMaterial
		for state in ["off", "on"]:
			car.model().actuators.set_control("headlights", state)
			car._lights._process(0.0)
			var power := CarLights.RIBBON_NIGHT if state == "on" else CarLights.RIBBON_DAY
			_check(lens != null and is_equal_approx(lens.get_shader_parameter("power"), power), "Ribbon responds to lights " + state)
	else:
		_check(car._lights._drl == [shell.get_node("light_head")], "GT3 retains original projector controls")
	car.set_rain(true)
	adapter.update(true, true)
	var blade := shell.get_node("Windscreen")
	_check(adapter.paint.next_pass == adapter.rain and blade.runoff.has(adapter.rain), id + " water follows the exterior panels")
	_check(blade.outside == adapter.screen and adapter.screen.get_shader_parameter("tandem") == (id == "gt3rs"), id + " exterior and interior share blade motion")
	var mirror := shell.get_node("RearMonitor")
	adapter.update(true, true)
	_check(shell.get_node("RearMonitor") == mirror and shell.find_children("Pilot*", "", true, false).size() == 1, id + " relighting reuses the cabin")
	adapter.update(false, true)
	_check(wheel.mesh == original and blade.outside == null and not shell.has_node("RearMonitor"), id + " leaving spectator focus frees close-up parts")
	adapter.update(true, true)
	car.set_rain(false)
	adapter.update(true, false)
	_check(adapter.paint.next_pass == null and not shell.has_node("Windscreen"), id + " dry switch clears water")
	adapter.restore()
	_check(light.light_cull_mask == mask and not shell.has_node("Pilot") and car.model().paint_material.albedo_color == tint, id + " lower tier restores original lights and paint")
	car.contact_shadow = false
	adapter.fit(car)
	adapter.update(true, true)
	adapter.update(true, false)
	_check(not shell.has_node("RearMonitor") and not shell.has_node("Pilot"), id + " parked preview skips camera and driver")
	adapter.restore()
	car.free()
