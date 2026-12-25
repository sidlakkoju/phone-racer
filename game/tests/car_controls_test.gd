extends SceneTree

# Checks the car controls (click a part of the car to work it) on the Roadster:
# - it offers the wing, bargeboards, front flap, fans, headlights, both doors
#   and the trunk
# - each setting moves its part at a standstill: the wing to a fixed position,
#   one door without the other, the trunk, the flap and bargeboards out
# - switching the fans off stops them and takes their suction away, so the car
#   rides higher on its springs; switching them back on brings it back down
# - headlights set on open their covers and light the lamps by day
# - clicks land on the right part: a ray at each part's label point picks that
#   part (the wing deployed: stowed, it hides behind the trunk lid), and one
#   at empty sky picks nothing
#   PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path . --script res://tests/car_controls_test.gd

var car: Car
var act: CarActuators
var cam: Camera3D
var t := 0.0
var stage := "setup"
var failures: PackedStringArray = []
var _sag_on := 0.0


func _initialize() -> void:
	var world := Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	car = Car.new()
	car.definition = CarCatalog.find("roadster")
	world.add_child(car)
	cam = Camera3D.new()
	cam.fov = 42.0
	world.add_child(cam)
	get_root().add_child(world)
	CarLights.on = false


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures.append(what)


func _sag() -> float:
	var s := 0.0
	for w in car.wheels:
		s += w.compression
	return s / 4.0


func _next(to: String) -> void:
	stage = to
	t = 0.0


func _physics_process(delta: float) -> bool:
	t += delta
	car.input_throttle = 0.0
	car.input_brake = 0.0
	match stage:
		"setup":
			car.reset_to(Transform3D(Basis(), Vector3(0, 0.7, 1900.0)))
			act = car.model().actuators
			_next("settle")
		"settle":
			if t > 1.5:
				var want := ["wing", "bargeboards", "flap", "fans", "headlights", "door_l", "door_r", "trunk"]
				_check(act.controls() == want, "offers %s" % [act.controls()])
				_check(act.get_control("wing") == "auto" and act.get_control("door_l") == "closed", "starts on automatic with the doors shut")
				_sag_on = _sag()
				act.set_control("wing", "low")
				act.set_control("door_l", "open")
				act.set_control("trunk", "open")
				act.set_control("flap", "open")
				act.set_control("bargeboards", "out")
				act.set_control("fans", "off")
				act.set_control("headlights", "on")
				_next("set")
		"set":
			if t > 2.5:
				_check(act.state("wing") == 1.0 and act.mode == "low", "wing up in low drag at a standstill")
				_check(act.state("door_l") == 1.0 and act.state("door_r") == 0.0, "left door open, right door shut")
				_check(act.state("trunk") == 1.0, "trunk open")
				_check(act.state("flap") == 1.0 and act.state("bargeboard") == 1.0, "front flap and bargeboards out")
				_check(act.state("skirt") == 0.0 and act.state("skirt_end") == 0.0, "skirts up with the fans off")
				_check(act.fan_level() == 0.0, "fans stopped")
				_check(_sag() < _sag_on - 0.005, "car rides higher without fan suction (%.4f m -> %.4f m)" % [_sag_on, _sag()])
				_check(act.state("headlight") == 1.0 and car._lights.is_lit(), "headlight covers open and lamps lit by day")
				var beams := car._lights.beams
				_check(beams.size() == 1 and beams[0].spot_angle_attenuation > 0.0, "low beam has positive cone falloff for Godot's reciprocal exponent")
				act.set_control("fans", "auto")
				act.set_control("wing", "stowed")
				_next("fans_back")
		"fans_back":
			if t > 3.0:
				_check(act.fan_level() == 1.0, "fans running again")
				_check(absf(_sag() - _sag_on) < 0.003, "car back down on its fans (%.4f m vs %.4f m)" % [_sag(), _sag_on])
				_check(act.state("wing") == 0.0, "wing stowed when set to")
				act.set_control("door_l", "closed")
				act.set_control("trunk", "closed")
				act.set_control("headlights", "auto")
				# Stowed, the wing sits behind the trunk lid, which takes the click.
				act.set_control("wing", "high")
				var xf := car.global_transform
				var eye := xf * Vector3(-5.5, 2.2, -3.0)
				cam.global_transform = Transform3D(Basis.looking_at(xf.origin + Vector3(0, 0.4, 0) - eye, Vector3.UP), eye)
				cam.make_current()
				_next("pick")
		"pick":
			if t > 2.0:
				var picker := CarPicker.for_car(car)
				_check(picker.controls().size() == 8, "picker finds every part's meshes")
				for id: String in ["wing", "door_l", "trunk", "headlights", "bargeboards"]:
					var at := cam.unproject_position(picker.anchor(id, cam))
					var got: Variant = picker.pick_hit(cam, at).get("control")
					_check(got == id, "click on %s picks %s" % [id, got])
				_check(picker.pick_hit(cam, Vector2(5, 5)).is_empty(), "click on the sky picks nothing")
				# The fans sit in the duct at the tail, seen from behind.
				var tail := car.global_transform * Vector3(1.5, 0.9, 6.0)
				cam.global_transform = Transform3D(Basis.looking_at(car.global_transform * Vector3(0, 0.3, 2.0) - tail, Vector3.UP), tail)
				var fans := cam.unproject_position(picker.anchor("fans", cam))
				_check(picker.pick_hit(cam, fans).get("control") == "fans", "click on the fan duct picks the fans")
				var r := picker.screen_rect(cam)
				_check(r.size.x > 100.0 and r.size.y > 40.0, "car outline on screen %s" % r)
				_next("done")
		"done":
			print("car controls: %s" % ("PASS" if failures.is_empty() else "FAIL (%d)" % failures.size()))
			quit(0 if failures.is_empty() else 1)
	if stage != "done" and Engine.get_physics_frames() > 120 * 30:
		_check(false, "timed out in %s" % stage)
		quit(1)
	return false
