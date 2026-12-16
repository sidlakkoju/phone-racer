extends SceneTree

# Drives the Roadster on the proving ground and checks that its active parts
# follow the car:
# - the wing stays stowed when slow, goes to high downforce at speed, to low
#   drag on a fast straight and to the air brake under hard braking
# - the end seals lift at speed, the side seals stay down, the bargeboards stay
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
var _high_lift := Vector3.ZERO
var _pin_error := 0.0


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


func _wing_at(key: String) -> bool:
	for name in ["wing_link_front", "wing_link_rear", "wing_carrier", "wing_pivot"]:
		if not _at(name, key):
			return false
	return true


func _wing_lift() -> Vector3:
	return car.to_local((nodes["wing_pivot"] as Node3D).global_position) - _wing_rest_global


# The unparented end of each parallelogram must stay on its pin even
# between poses. Measure in the model frame to avoid track-scale error.
func _check_linkage() -> void:
	var front: Node3D = nodes["wing_link_front"]
	var rear: Node3D = nodes["wing_link_rear"]
	var carrier: Node3D = nodes["wing_carrier"]
	var spacing := rear.position - front.position
	var pin := (rests["wing_carrier"] as Transform3D).origin
	var joint := front.transform * carrier.transform * spacing
	_pin_error = maxf(_pin_error, joint.distance_to(rear.transform * pin))


func _seals_at_speed() -> bool:
	return (act.state("skirt") == 1.0 and act.state("skirt_end") == 0.0
		and _drop("skirt_side_l") > .04 and _drop("skirt_side_r") > .04
		and _drop("skirt_front") < .001 and _drop("skirt_rear") < .001)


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


func _check_reverse() -> void:
	# Feed reverse motion above the air-brake threshold, with the
	# brake pedal held as it is when powering backwards.
	car.speed = -120.0 / 3.6
	car.input_brake = 1.0
	act.update(car, CarActuators.TRAVEL["wing"])
	_check(_wing_at("") and act.mode != "brake", "wing stays stowed in reverse")
	_check(_at("flap_front_hinge", "") and act.state("bargeboard") == 0.0, "flap and bargeboards stay closed in reverse")
	_check(_seals_at_speed(), "end seals still retract at speed in reverse")


func _physics_process(delta: float) -> bool:
	t += delta
	var kmh := car.speed * 3.6
	car.input_throttle = 0.0
	car.input_brake = 0.0
	if stage != "setup":
		_check_linkage()
	match stage:
		"setup":
			car.reset_to(Transform3D(Basis(), Vector3(0, 0.7, 1900.0)))
			act = car._model.actuators
			for name in [
				"wing_link_front", "wing_link_rear", "wing_carrier", "wing_pivot",
				"flap_front_hinge", "bargeboard_hinge_l", "bargeboard_hinge_r",
				"headlight_hinge_l", "headlight_hinge_r", "thruster_down_fl", "thruster_down_rl",
				"skirt_front", "skirt_rear", "skirt_side_l", "skirt_side_r",
				"fan_1", "fan_2", "fan_3", "fan_4",
			]:
				var n: Node3D = car._model.scene.find_child(name, true, false)
				nodes[name] = n
				rests[name] = n.transform
				extras[name] = n.get_meta("extras", {})
			stage = "launch"
			t = 0.0
		"launch":
			if _wing_rest_global == Vector3.ZERO:
				_wing_rest_global = car.global_transform.affine_inverse() * (nodes["wing_pivot"] as Node3D).global_position
			if t > 0.85:
				for seal in ["skirt_front", "skirt_rear", "skirt_side_l", "skirt_side_r"]:
					var panel := nodes[seal] as MeshInstance3D
					var bottom := INF
					for v in panel.mesh.get_faces():
						bottom = minf(bottom, (panel.global_transform * v).y)
					_check(_drop(seal) > .05 and bottom > 0.0 and bottom < .015, "%s seals at rest (%.3f m)" % [seal, bottom])
				for index in range(1, 5):
					var name := "fan_%d" % index
					var axis := CarActuators.blender_axis(extras[name]["spin_axis_blender"])
					var rest: Transform3D = rests[name]
					var fan: Node3D = nodes[name]
					_check(not _at(name, "") and (fan.transform * axis).is_equal_approx(rest * axis), "%s spins on its shaft" % name)
				_check(act.state("wing") == 0.0 and _wing_at(""), "wing stowed at rest")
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
				_check(_wing_at("open_deg"), "wing raised and pitched for high downforce")
				_high_lift = _wing_lift()
				_check(_high_lift.y > .13 and _high_lift.z > .25, "wing up %.3f m and back %.3f m" % [_high_lift.y, _high_lift.z])
				var hinge: Node3D = nodes["flap_front_hinge"]
				var rear_edge := Vector3(0, .03, .15)
				var rise := (hinge.transform * rear_edge - (rests["flap_front_hinge"] as Transform3D) * rear_edge).y
				_check(rise > .055 and rise < .090, "cowl's trailing edge rises %.3f m" % rise)
				_check(_at("flap_front_hinge", "open_deg"), "front flap open for downforce")
				_check(_seals_at_speed(), "only the side seals stay down at speed")
				_check(_at("bargeboard_hinge_l", "open_deg") and _at("bargeboard_hinge_r", "open_deg"), "bargeboards out with the wing up")
				for side in ["l", "r"]:
					var h: Node3D = nodes["bargeboard_hinge_" + side]
					var swing := (h.basis * Vector3(0, 0, .26)).x
					_check(swing * (-1 if side == "l" else 1) > .05, "bargeboard %s swings outboard" % side)
				car.linear_velocity = -car.global_transform.basis.z * (235.0 / 3.6)
				for w in car.wheels:
					w.spin = (235.0 / 3.6) / w.radius
				stage = "low"
				t = 0.0
		"low":
			car.input_throttle = 1.0
			if t > 2.0:
				_check(act.mode == "low", "low drag on a straight at %.0f km/h" % kmh)
				_check(_wing_at("low_drag_deg"), "wing out and flat for low drag")
				var low := _wing_lift()
				_check(low.y > .04 and low.y < _high_lift.y - .035 and low.z > .26, "low drag stays aft and lower than high downforce")
				_check(_at("flap_front_hinge", "") and _seals_at_speed(), "flap shuts, side seals stay down in low drag")
				_check(_at("bargeboard_hinge_l", "open_deg") and _at("bargeboard_hinge_r", "open_deg"), "bargeboards stay out at %.0f km/h" % kmh)
				stage = "brake"
				t = 0.0
		"brake":
			car.input_brake = 1.0
			if t > 0.6:
				_check(act.mode == "brake", "air brake under hard braking at %.0f km/h" % kmh)
				_check(_wing_at("air_brake_deg"), "wing tipped up to the air-brake angle")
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
				_check(act.state("wing") == 0.0 and _wing_at(""), "wing stowed again when stopped")
				_check(_at("flap_front_hinge", "") and _drop("thruster_down_fl") < 1e-4, "flap shut and thrusters in place when stopped")
				_check(_pin_error < .0001, "maximum rear link pin error %.6f m" % _pin_error)
				_check(act.state("skirt_end") == 1.0, "end seals drop again at low speed")
				CarLights.on = true
				stage = "lights"
				t = 0.0
		"lights":
			if t > 1.0:
				_check(act.state("headlight") == 1.0 and _at("headlight_hinge_l", "open_deg") and _at("headlight_hinge_r", "open_deg"), "headlight covers open with the headlights on")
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
				_check_reverse()
				stage = "done"
		"done":
			print("actuator_test: %d failures" % failures.size())
			quit(1 if failures.size() > 0 else 0)
	if t > 60.0:
		_check(false, "timed out in stage " + stage)
		stage = "done"
	return false
