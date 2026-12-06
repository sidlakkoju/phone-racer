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


func _lamp_glow_hidden() -> bool:
	var lights: CarLights = car._lights
	for mi in lights._drl + lights._head_glare:
		if mi.visible:
			return false
	return car._model.head_material.emission_energy_multiplier == 0.0


func _yoke_deg() -> float:
	var m: CarModel = car._model
	var rel := m._steering_rest.basis.inverse() * m.steering_wheel.transform.basis
	return rad_to_deg(rel.get_rotation_quaternion().get_angle())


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
				_check(_lamp_glow_hidden(), "no headlight glow over the closed covers by day")
				_check(car._model.drl_material.emission_energy_multiplier > 0.0, "light bar lit as the daytime light")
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
				_check(not _lamp_glow_hidden(), "headlight glow shows with the covers open")
				CarLights.on = false
				stage = "lights_off"
				t = 0.0
		"lights_off":
			if t > 1.0:
				_check(act.state("headlight") == 0.0 and cover.transform.is_equal_approx(cover_rest), "headlight covers close again")
				_check(_lamp_glow_hidden(), "headlight glow hidden again once the covers close")
				var yoke: Node3D = car._model.steering_wheel
				var extras: Dictionary = yoke.get_meta("extras", {}).duplicate()
				extras["lock_to_lock_deg"] = 180.0
				yoke.set_meta("extras", extras)
				car._model.read_steering_lock()
				stage = "yoke_still"
				t = 0.0
		"yoke_still":
			car.input_steer = 1.0
			if t > 1.0:
				var deg := _yoke_deg()
				_check(absf(deg - 90.0) < 1.0, "yoke at 90 deg with full input at a standstill (%.1f)" % deg)
				_check(car.steer_angle > 0.0, "road wheels steer the same way")
				stage = "yoke_speed"
				t = 0.0
		"yoke_speed":
			car.input_steer = 0.0
			car.input_throttle = 1.0
			if kmh > 120.0:
				stage = "yoke_speed_turn"
				t = 0.0
		"yoke_speed_turn":
			car.input_steer = 0.4
			if t > 0.5:
				var deg := _yoke_deg()
				_check(absf(deg - 36.0) < 1.0, "yoke at 36 deg with 0.4 input at %.0f km/h (%.1f)" % [kmh, deg])
				car.input_steer = 0.0
				stage = "done"
		"done":
			print("actuator_test: %d failures" % failures.size())
			quit(1 if failures.size() > 0 else 0)
	if t > 60.0:
		_check(false, "timed out in stage " + stage)
		stage = "done"
	return false
