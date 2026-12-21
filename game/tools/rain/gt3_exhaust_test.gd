extends SceneTree
## PHONE_RACER_PORT=0 godot --headless --path game --script res://tools/rain/gt3_exhaust_test.gd

const Finish := preload("finish.gd")
const Exhaust := preload("gt3_exhaust.gd")
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failed = failed or not ok


func _run() -> void:
	var car := Car.new()
	car.definition = CarCatalog.find("gt3rs")
	root.add_child(car)
	var shell := car.model().scene
	var finish := Finish.new()
	finish.fit(car)
	finish.update(true, false)
	var plume := shell.get_node_or_null("GT3Exhaust") as Exhaust
	_check(plume != null, "Watched HD Porsche gets its twin exhaust")
	if plume != null:
		_check(plume.multimesh.instance_count == 2 * Exhaust.PUFFS and plume.layers == Graphics.WEATHER_LAYER, "Twin outlets share the weather draw")
		plume._advance(0.1, "sunny")
		_check(not plume.visible, "No warm-weather vapor")
		plume._advance(0.1, "night")
		_check(plume.visible and plume.thrust < 0.01, "Cold idle with no throttle")
		var at_pause := plume.phase
		paused = true
		plume._advance(0.1, "night")
		_check(plume.phase == at_pause and plume.visible, "Vapor stops with the paused race")
		plume._advance(0.1, "golden")
		_check(not plume.visible, "Switching to golden hour while paused clears the vapor")
		paused = false
		car.input_throttle = 1.0
		plume._advance(0.1, "rain")
		var under_load := plume.thrust
		car.engine_rpm = car.tuning.redline_rpm
		plume._advance(0.1, "rain")
		_check(plume.visible and under_load > 0.0 and plume.thrust > under_load, "Cold rain responds to engine load")
		var origin := plume.global_position
		car.reset_to(Transform3D(Basis.IDENTITY, Vector3(100, 0, 0)))
		_check(plume.global_position.is_equal_approx(origin + Vector3(100, 0, 0)), "The plume moves with a reset")
		car.speed = 21.0
		plume._advance(0.1, "rain")
		_check(not plume.visible, "Moving air disperses the vapor")
		car.speed = 0.0
		car.engine_rpm = 0.0
		plume._advance(0.1, "night")
		_check(not plume.visible, "Engine off")
	finish.update(false, false)
	_check(not shell.has_node("GT3Exhaust"), "Changing focus removes vapor")
	car.contact_shadow = false
	finish.update(true, true)
	_check(not shell.has_node("GT3Exhaust"), "Showroom stays clear")
	finish.restore()
	car.free()
	quit(1 if failed else 0)
