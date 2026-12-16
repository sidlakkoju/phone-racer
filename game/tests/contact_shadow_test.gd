extends SceneTree

# Cars get contact shadows by default on every renderer. A reset between
# two places at different heights must not leave the tyres' shadows at the old height:
# the wheels' contacts describe the old place until the car's next tick. Then the
# shadow shows on the ground, fades with the car in the air, and comes back on landing.

const SETTLE := 1.5
const WATCH := 0.6
const NEAR := 0.15

var drive: DriveScene
var shadow: CarContactShadow
var t := 0.0
var stage := 0
var mark := 0.0
var failed := false
var low := Transform3D()
var high := Transform3D()
var worst := 0.0
var faded_checked := false


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed = true


func _next() -> void:
	stage += 1
	mark = t
	worst = 0.0


func _spot(i: int) -> Transform3D:
	var tr := drive.track
	var p: Vector3 = tr.points[i]
	return Transform3D(Basis.looking_at(tr.tangents[i], Vector3.UP), Vector3(p.x, tr.surface_height(p.x, p.z) + 0.7, p.z))


func _tyre_heights() -> float:
	var m := 0.0
	for i in 4:
		m = maxf(m, absf(shadow._ground[i]))
		m = maxf(m, absf(shadow._ground_shown[i]))
		m = maxf(m, absf(shadow._look[i + 1].x))
	return m


func _alpha(i: int) -> float:
	return shadow._look[i].y


func _physics_process(delta: float) -> bool:
	t += delta
	var car := drive.car
	match stage:
		0:
			if t > 1.0:
				shadow = car._shadow
				_check(shadow != null, "the car has a contact shadow by default")
				if shadow == null:
					_finish()
					return false
				var pts := drive.track.points
				var lo := 0
				var hi := 0
				for i in pts.size():
					if pts[i].y < pts[lo].y:
						lo = i
					if pts[i].y > pts[hi].y:
						hi = i
				low = _spot(lo)
				high = _spot(hi)
				print("heights %.2f m and %.2f m" % [low.origin.y, high.origin.y])
				_check(high.origin.y - low.origin.y > 2.0, "the track has two places more than 2 m apart in height")
				drive.set_physics_process(false)
				car.reset_to(low)
				car.hold = true
				_next()
		1:
			if t - mark > SETTLE:
				_check(_alpha(0) > 0.3 and _alpha(1) > 0.5, "the shadow shows under a car at rest (body %.2f, tyre %.2f)" % [_alpha(0), _alpha(1)])
				for i in 4:
					var hub := shadow.to_local(car.wheels[i].pivot.global_position)
					var patch := shadow._shape[i + 1]
					_check(Vector2(hub.x, hub.z).distance_to(Vector2(patch.x, patch.y)) < 0.01, "tyre %d shadow sits directly under its hub" % i)
				CarPicker.for_car(car)
				_check(not shadow.has_node("Pick"), "the contact shadow never intercepts a car click")
				car.reset_to(high)
				car.hold = true
				_next()
		2, 4:
			worst = maxf(worst, _tyre_heights())
			if t - mark > WATCH:
				_check(worst < NEAR, "after a reset %s, the tyres' shadows stay on the ground (worst %.3f m)" % ["up" if stage == 2 else "down", worst])
				if stage == 2:
					car.reset_to(low)
					car.hold = true
				else:
					var xf := low
					xf.origin.y += 1.5
					car.reset_to(xf)
				_next()
		3:
			if t - mark > SETTLE:
				_next()
		5:
			if t - mark > 0.15 and not faded_checked:
				faded_checked = true
				_check(_alpha(0) < 0.05 and _alpha(1) < 0.05, "the shadow fades out with the car in the air (body %.2f, tyre %.2f)" % [_alpha(0), _alpha(1)])
			if t - mark > SETTLE:
				_check(_alpha(0) > 0.3 and _alpha(1) > 0.5, "the shadow comes back when the car lands")
				# Lose the surface without a reset, as when leaving the lip of a jump.
				shadow._ray.collision_mask = 0
				_next()
		6:
			if t - mark > 0.1:
				_check(not shadow.visible, "no shadow hangs on the last road plane after a drop")
				shadow._ray.collision_mask = Car.GROUND_LAYER
				_next()
		7:
			if t - mark > 0.1:
				_check(shadow.visible, "a new ground hit restores the shadow")
				_finish()
	return false


func _process(_delta: float) -> bool:
	if stage == 2 or stage == 4:
		worst = maxf(worst, _tyre_heights())
	return false


func _finish() -> void:
	stage = 99
	print("contact_shadow_test: %s" % ("FAILED" if failed else "passed"))
	quit(1 if failed else 0)
