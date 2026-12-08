extends SceneTree

# Drives the Roadster on the proving ground and checks that its active parts
# follow the car:
# - the wing stays stowed when slow, goes to high downforce at speed, to low
#   drag on a fast straight and to the air brake under hard braking
# - the front flap and skirts follow downforce demand; the bargeboards stay
#   out whenever the wing is up, low drag included
# - the down-thrusters stay fixed, even under hard braking
# - the headlight covers open with the headlights, with no glow showing over
#   them by day
# - the steer-by-wire yoke turns 180 degrees lock to lock
#   PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path . --script res://tests/actuator_test.gd

var car: Car
var act: CarActuators
var t := 0.0
var stage := "setup"
var failures: PackedStringArray = []
var nodes := {}
var rests := {}
var extras := {}
# The wing pivot at rest, in the car's frame.
var _wing_rest_global := Vector3.ZERO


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


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures.append(what)


# True when the node sits at its rest pose turned by the extra's angle for the
# given wing position, or at rest when key is "".
func _at(name: String, key: String) -> bool:
	var n: Node3D = nodes[name]
	var rest: Transform3D = rests[name]
	var want := rest.basis
	if key != "":
		var axis := CarActuators.blender_axis(String(extras[name].get("open_axis", "X")))
		want = rest.basis * Basis(axis, deg_to_rad(float(extras[name][key])))
	for i in 3:
		if (n.transform.basis[i] - want[i]).length() > 1e-3:
			return false
	return true


# True when both wing slides sit at the given fraction of their travel.
func _wing_out(frac: float) -> bool:
	for name in ["wing_strut_slide", "wing_rod_slide"]:
		var rest: Transform3D = rests[name]
		var want := rest.origin + rest.basis * Vector3(0, 0, float(extras[name]["deploy_m"]) * frac)
		if ((nodes[name] as Node3D).position - want).length() > 1e-3:
			return false
	return true


func _drop(name: String) -> float:
	return ((rests[name] as Transform3D).origin - (nodes[name] as Node3D).position).length()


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
			for name in ["wing_strut_slide", "wing_rod_slide", "wing_pivot", "flap_front_hinge", "bargeboard_hinge_l", "bargeboard_hinge_r", "headlight_hinge_l", "thruster_down_fl", "thruster_down_rl"]:
				var n: Node3D = car._model.scene.find_child(name, true, false)
				nodes[name] = n
				rests[name] = n.transform
				extras[name] = n.get_meta("extras", {})
			stage = "launch"
			t = 0.0
		"launch":
			if _wing_rest_global == Vector3.ZERO:
				_wing_rest_global = car.global_transform.affine_inverse() * (nodes["wing_pivot"] as Node3D).global_position
			if t > 0.2:
				_check(act.state("wing") == 0.0 and _wing_out(0.0) and _at("wing_pivot", ""), "wing stowed at rest")
				_check(_drop("thruster_down_fl") < 1e-4, "down-thrusters in place at rest")
				_check(_lamp_glow_hidden(), "no headlight glow over the closed covers by day")
				_check(car._model.drl_material.emission_energy_multiplier > 0.0, "light bar lit as the daytime light")
				stage = "accelerate"
		"accelerate":
			car.input_throttle = 1.0
			if kmh > 60.0 and kmh < 70.0:
				_check(act.state("wing") == 0.0, "wing still stowed at %.0f km/h" % kmh)
				stage = "to_speed"
		"to_speed":
			car.input_throttle = 1.0
			if kmh > 130.0:
				stage = "high"
				t = 0.0
		"high":
			car.input_throttle = 0.4
			if t > 1.2:
				_check(act.mode == "high" and act.state("wing") == 1.0, "wing up in high downforce at %.0f km/h" % kmh)
				_check(_wing_out(1.0) and _at("wing_pivot", "open_deg"), "wing slid fully out and pitched for high downforce")
				var wing: Node3D = nodes["wing_pivot"]
				var lift := car.global_transform.affine_inverse() * wing.global_position - _wing_rest_global
				_check(lift.y > 0.15 and lift.z > 0.3, "wing slid up %.2f m and back %.2f m" % [lift.y, lift.z])
				_check(_at("flap_front_hinge", "open_deg"), "front flap open for downforce")
				_check(act.state("downforce") == 1.0, "skirts out for downforce")
				_check(_at("bargeboard_hinge_l", "open_deg") and _at("bargeboard_hinge_r", "open_deg"), "bargeboards out with the wing up")
				car.linear_velocity = -car.global_transform.basis.z * (235.0 / 3.6)
				for w in car.wheels:
					w.spin = (235.0 / 3.6) / w.radius
				stage = "low"
				t = 0.0
		"low":
			car.input_throttle = 1.0
			if t > 2.0:
				_check(act.mode == "low", "low drag on a straight at %.0f km/h" % kmh)
				_check(_wing_out(1.0) and _at("wing_pivot", "low_drag_deg"), "wing out and flat for low drag")
				_check(_at("flap_front_hinge", "") and act.state("downforce") == 0.0, "front flap and skirts in for low drag")
				_check(_at("bargeboard_hinge_l", "open_deg") and _at("bargeboard_hinge_r", "open_deg"), "bargeboards stay out at %.0f km/h" % kmh)
				stage = "brake"
				t = 0.0
		"brake":
			car.input_brake = 1.0
			if t > 0.6:
				_check(act.mode == "brake", "air brake under hard braking at %.0f km/h" % kmh)
				_check(_wing_out(1.0) and _at("wing_pivot", "air_brake_deg"), "wing tipped up to the air-brake angle")
				_check(_at("flap_front_hinge", "open_deg"), "front flap open under braking")
				_check(_drop("thruster_down_fl") < 1e-4 and _drop("thruster_down_rl") < 1e-4, "down-thrusters stay fixed under hard braking")
				stage = "stop"
				t = 0.0
		"stop":
			# The Roadster's fans can stop it before the wing, which starts down
			# below the aero speed, has finished travelling. So once stopped,
			# wait a full wing travel, holding the car with a light brake that
			# stays under the reverse threshold (holding the brake at a standstill
			# selects reverse).
			car.input_brake = 1.0 if absf(car.speed) >= 0.5 else 0.2
			if absf(car.speed) >= 0.5:
				t = 0.0
			elif t > CarActuators.TRAVEL["wing"] + 0.3:
				_check(act.state("wing") == 0.0 and _wing_out(0.0) and _at("wing_pivot", ""), "wing stowed again when stopped")
				_check(_at("flap_front_hinge", "") and _drop("thruster_down_fl") < 1e-4, "flap shut and thrusters in place when stopped")
				CarLights.on = true
				stage = "lights"
				t = 0.0
		"lights":
			if t > 1.0:
				_check(act.state("headlight") == 1.0 and not _at("headlight_hinge_l", ""), "headlight covers open with the headlights on")
				_check(not _lamp_glow_hidden(), "headlight glow shows with the covers open")
				CarLights.on = false
				stage = "lights_off"
				t = 0.0
		"lights_off":
			if t > 1.0:
				_check(act.state("headlight") == 0.0 and _at("headlight_hinge_l", ""), "headlight covers close again")
				_check(_lamp_glow_hidden(), "headlight glow hidden again once the covers close")
				var yoke: Dictionary = car._model.steering_wheel.get_meta("extras", {})
				_check(float(yoke.get("lock_to_lock_deg", 0.0)) == 180.0, "model carries the 180 degree yoke")
				stage = "yoke_still"
				t = 0.0
		"yoke_still":
			car.input_steer = 1.0
			if t > 1.0:
				var deg := _yoke_deg()
				_check(absf(deg - 90.0) < 1.0, "yoke at 90 deg with full input at a standstill (%.1f)" % deg)
				_check(car.steer_angle > 0.0, "road wheels steer the same way")
				car.input_steer = 0.0
				stage = "done"
		"done":
			print("actuator_test: %d failures" % failures.size())
			quit(1 if failures.size() > 0 else 0)
	if t > 60.0:
		_check(false, "timed out in stage " + stage)
		stage = "done"
	return false
