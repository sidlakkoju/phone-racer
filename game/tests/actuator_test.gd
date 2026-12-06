extends SceneTree

# Drives the Roadster on the proving ground and checks that its active parts
# follow the car: the aero set (wing, arms, bargeboards, front flap) and the
# skirts deploy at speed, stay up as an air brake, stow when slow, and the
# headlight covers open with the headlights.
#   PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path . --script res://tests/actuator_test.gd

var car: Car
var act: CarActuators
var t := 0.0
var stage := "launch"
var failures: PackedStringArray = []
var wing: Node3D
var wing_rest: Transform3D
var cover: Node3D
var cover_rest: Transform3D


func _initialize() -> void:
	var world := Node3D.new()
	var ground := ProvingGround.new()
	ground.decorate = false
	world.add_child(ground)
	car = Car.new()
	car.definition = CarCatalog.find("roadster")
	world.add_child(car)
	get_root().add_child(world)
	CarLights.on = false
	stage = "setup"


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures.append(what)


func _physics_process(delta: float) -> bool:
	t += delta
	var kmh := car.speed * 3.6
	car.input_throttle = 0.0
	car.input_brake = 0.0
	match stage:
		"setup":
			car.reset_to(Transform3D(Basis(), Vector3(0, 0.7, 1900.0)))
			act = car._model.actuators
			wing = car._model.scene.find_child("wing_pivot", true, false)
			cover = car._model.scene.find_child("headlight_hinge_l", true, false)
			wing_rest = wing.transform
			cover_rest = cover.transform
			stage = "launch"
			t = 0.0
		"launch":
			if t < 0.5:
				_check(act.state("aero") == 0.0 and wing.transform.is_equal_approx(wing_rest), "wing stowed at rest")
				stage = "accelerate"
		"accelerate":
			car.input_throttle = 1.0
			if kmh > 60.0 and kmh < 70.0:
				_check(act.state("aero") == 0.0, "wing still stowed at %.0f km/h" % kmh)
				stage = "to_speed"
		"to_speed":
			car.input_throttle = 1.0
			if kmh > 130.0:
				_check(act.state("aero") == 1.0, "wing fully up at %.0f km/h" % kmh)
				_check(wing.position.y > wing_rest.origin.y + 0.15, "wing raised %.3f m" % (wing.position.y - wing_rest.origin.y))
				_check(act.state("skirt") == 1.0, "skirts down at speed")
				stage = "brake"
				t = 0.0
		"brake":
			car.input_brake = 1.0
			if kmh > 62.0:
				if act.state("aero") < 1.0:
					_check(false, "wing stays up as an air brake while braking at %.0f km/h" % kmh)
					stage = "stop"
			else:
				_check(true, "wing held up as an air brake down to 62 km/h")
				stage = "stop"
				t = 0.0
		"stop":
			car.input_brake = 1.0
			if absf(car.speed) < 0.5 and t > 2.0:
				_check(act.state("aero") == 0.0 and wing.transform.is_equal_approx(wing_rest), "wing stowed again when stopped")
				_check(act.state("skirt") == 0.0, "skirts up when stopped")
				CarLights.on = true
				stage = "lights"
				t = 0.0
		"lights":
			if t > 1.0:
				_check(act.state("headlight") == 1.0, "headlight covers open with the headlights on")
				_check(not cover.transform.is_equal_approx(cover_rest), "headlight cover moved")
				CarLights.on = false
				stage = "lights_off"
				t = 0.0
		"lights_off":
			if t > 1.0:
				_check(act.state("headlight") == 0.0 and cover.transform.is_equal_approx(cover_rest), "headlight covers close again")
				stage = "done"
		"done":
			print("actuator_test: %d failures" % failures.size())
			quit(1 if failures.size() > 0 else 0)
	if t > 60.0:
		_check(false, "timed out in stage " + stage)
		stage = "done"
	return false
