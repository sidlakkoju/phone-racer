extends SceneTree

# Exercise the exported rig, including clicks on actual triangles and cockpit
# entry/exit. Feed repeatable wheel speeds to the actual physics step.
const Display := preload("res://scripts/car/gt3rs_display.gd")

var car: Car
var model: CarModel
var act: CarActuators
var picker: CarPicker
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	failed = failed or not ok


func _part(id: String) -> Node3D:
	return model.scene.find_child(id, true, false) as Node3D


func _hit(eye: Vector3, target: Vector3) -> String:
	var hit := picker._ray(model.to_global(eye), (target - eye) * 2.0)
	if hit.is_empty():
		return ""
	return hit["collider"].get_meta("control", "")


func _at(mode: String) -> bool:
	var key: String = {"high": "open_deg", "low": "low_drag_deg", "brake": "air_brake_deg"}[mode]
	for id in ["aero_floor", "aero_upper", "aero_rear"]:
		var hinge := _part(id)
		var extras: Dictionary = hinge.get_meta("extras")
		if not is_equal_approx(hinge.rotation.x, deg_to_rad(float(extras[key]))):
			return false
	return act.mode == mode


func _rod_attached() -> bool:
	var rod := _part("wing_pushrod")
	var length := float(rod.get_meta("extras")["stroke_m"])
	return rod.to_global(Vector3.DOWN * length).distance_to(_part("wing_pin").global_position) < 0.0001


func _drive(ticks: int, speed := 200.0 / 3.6, gear := 5) -> void:
	car.linear_velocity = Vector3.FORWARD * speed
	for tick in ticks:
		car.gear = gear
		for w in car.wheels:
			w.spin = speed / w.radius
		car._physics_process(1.0 / 120.0)


func _run() -> void:
	var track := RaceTrack.new()
	track.points = PackedVector3Array([Vector3.ZERO, Vector3(60, 0, 50), Vector3(150, 0, 0)])
	track.bounds = Rect2(0, 0, 150, 50)
	car = Car.new()
	car.freeze = true
	car.definition = CarCatalog.find("gt3rs")
	car.track = track
	root.add_child(car)
	car.set_physics_process(false)
	model = car.model()
	act = model.actuators
	picker = CarPicker.for_car(car)
	await physics_frame
	if picker.controls() != ["aero", "headlights", "door_l", "door_r"]:
		push_error("Missing GT3 RS controls: %s" % [picker.controls()])
		quit(1)
		return
	_check(_hit(Vector3(0, 2, 3), Vector3(0, 1.25, 2.15)) == "aero", "rear wing operates the aero")
	_check(_hit(Vector3(-0.59, 0.24, -3), Vector3(-0.59, 0.24, -2)) == "aero", "front duct operates the aero")
	_check(_hit(Vector3(-0.69, 0.68, -3), Vector3(-0.69, 0.68, -1.6)) == "headlights", "lens picks the headlights")
	CarLights.on = false
	act.set_control("headlights", "on")
	_check(car._lights.is_lit() and not act.has_group("headlight"), "fixed lamps can be lit without covers")
	act.set_control("headlights", "auto")
	_check(not car._lights.is_lit(), "lamps return to automatic")
	for side in ["l", "r"]:
		var id: String = "door_" + side
		var sign_x := -1.0 if side == "l" else 1.0
		var eye := Vector3(3 * sign_x, 0.6, 0.2)
		_check(_hit(eye, Vector3(0, 0.6, 0.2)) == id, id + " picked closed")
		var hinge := _part("door_hinge_" + side)
		var rest := hinge.transform
		var point := Vector3(sign_x * 0.87, 0.6, 0.2)
		var local := hinge.to_local(model.to_global(point))
		act.set_control(id, "open")
		act.update(car, 0.6)
		_check(is_equal_approx(act.state(id), 0.5) and hinge.position == rest.origin, id + " swings on a fixed hinge")
		act.update(car, 0.7)
		await physics_frame
		var open := model.to_local(hinge.to_global(local))
		_check(open.x * sign_x > 1.5 and act.state("door_r" if side == "l" else "door_l") == 0.0, id + " alone swings out")
		_check(_hit(eye, open) == id, id + " remains pickable when open")
		for prefix in ["door_", "door_card_", "glass_door_"]:
			_check(_part(prefix + side).get_parent() == hinge, prefix + side + " travels with the door")
		act.set_control(id, "closed")
		act.update(car, 1.3)
		_check(hinge.transform.is_equal_approx(rest), id + " returns flush")
	var fixed := _part("wing_main").transform
	_check(_at("low"), "flat at rest")
	act.set_control("aero", "high")
	car.animate_parked(0.4)
	_check(_at("high") and car.downforce_kg() == Vector2.ZERO, "showroom preview moves the wing without applying force")
	act.set_control("aero", "auto")
	car.tuning.aero_ride_sensitivity = 0.0
	car.apply_tuning()
	car.input_throttle = 0.94
	_drive(45)
	_check(_at("high"), "partial throttle holds downforce")
	var high := car.downforce_kg()
	_check(high.is_equal_approx(Vector2(123, 286)), "reference axle loads at 200 km/h")
	car.input_throttle = 1.0
	_drive(45, 40.0, 7)
	_check(_at("high"), "low RPM prevents DRS")
	_drive(45, 26.0, 2)
	_check(_at("high"), "below DRS speed")
	_drive(10)
	_check(not _at("low") and not _at("high"), "smooth transition into DRS")
	_check(_rod_attached(), "pushrod tracks the flap in motion")
	var mid_angle := _part("aero_rear").rotation.x
	var mid_load := car.downforce_kg()
	car.save_state(1, 5)
	var frame := car.capture_state()
	_drive(35)
	_check(_at("low"), "DRS flattens both ends on a full-throttle straight")
	var low := car.downforce_kg()
	_check(low.x < mid_load.x and mid_load.x < high.x and low.y < mid_load.y and mid_load.y < high.y, "both axle loads follow the moving flaps")
	car.show_state(car.global_transform, frame)
	_check(is_equal_approx(_part("aero_rear").rotation.x, mid_angle), "rewind shows the recorded wing position")
	car.restore_state(1, frame)
	_check(car.downforce_kg() == mid_load, "restoring the native snapshot restores axle loads")
	_drive(35)
	_check(_at("low") and car.downforce_kg() == low, "resuming completes the same transition")
	car.angular_velocity.y = 0.3
	_drive(45)
	_check(_at("high"), "lateral load cancels DRS")
	car.angular_velocity = Vector3.ZERO
	car.input_brake = 0.95
	car.input_throttle = 0.0
	_drive(45)
	_check(_at("brake") and _part("wing_main").transform == fixed, "air brake leaves the main plane fixed")
	_check(_rod_attached(), "pushrod reaches the pin under braking")
	act.set_control("aero", "low")
	_drive(45)
	_check(_at("low") and car.downforce_kg() == low, "manual override changes the forces and flaps")
	act.set_control("aero", "auto")
	_drive(45)
	_check(_at("brake") and car.downforce_kg() == high, "back to auto")
	var panel := _part("screen_gt3rs") as MeshInstance3D
	var dark := panel.get_active_material(0)
	_check(model._instruments == null, "external view has no live display")
	car.set_interior_view(true)
	var vp := model._instruments
	var display := vp.get_child(0) as Display
	var surface := panel.get_active_material(0) as ShaderMaterial
	_check(vp.size == Display.SIZE and surface != null and surface.get_shader_parameter("instruments") == vp.get_texture(), "one texture drives all displays")
	var glow := display._spill
	Graphics.apply_car(car, true)
	CarLights.on = true
	display._process(Display.REFRESH)
	_check(glow.visible and glow.light_cull_mask == Graphics.WATCHED_LAYER, "night lights follow the watched car layer")
	CarLights.on = false
	display._process(Display.REFRESH)
	_check(not glow.visible, "daylight disables instrument spill")
	_check(display.path.size() == 4 and display.path[0] == display.path[-1], "circuit mapped and closed")
	_check(model.readout == null and model.tach_needle != null, "one speed display and a mechanical needle")
	for mark in [0, 5, 9]:
		model._update_needle(mark * 1000.0, 0.0)
		var pointer := model._tach_rest.basis.inverse() * -model.tach_needle.transform.basis.z
		var tick := (display._numbers[mark] - Display.TACH).normalized()
		_check(Vector2(pointer.x, pointer.z).normalized().is_equal_approx(tick), "needle aligns at %d rpm" % (mark * 1000))
	var camera := ChaseCamera.new()
	root.add_child(camera)
	camera.set_target(car)
	camera.set_mode(ChaseCamera.COCKPIT)
	var eye := car.definition.driver_eye + Vector3.UP * car.tuning.ground_offset()
	_check(camera.global_position.is_equal_approx(car.to_global(eye)), "driver eye mounts in the cockpit")
	_check(is_equal_approx(camera.fov, car.definition.cockpit_fov) and is_equal_approx(camera.rotation.x, car.definition.cockpit_pitch), "cockpit uses the car's lens and pitch")
	camera.free()
	car.set_interior_view(false)
	_check(panel.get_active_material(0) == dark, "returns to parked material")
	car.set_interior_view(true)
	await process_frame
	_check(not is_instance_valid(vp) and model._instruments != null, "camera changes discard old viewports")
	_check(not is_instance_valid(glow), "camera changes discard the old instrument light")
	car.free()
	track.free()
	quit(int(failed))
