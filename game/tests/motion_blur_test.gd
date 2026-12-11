extends SceneTree
## The web motion blur's logic (MotionBlur): its strength and shutter, the
## setting, cuts, the car's mask and the reprojection the post shader does.
## PHONE_RACER_PORT=0 godot --headless --path game --script res://tests/motion_blur_test.gd

var failures := 0


func _check(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		failures += 1


func _initialize() -> void:
	_strength()
	_setting()
	_cuts()
	_reprojection()
	_car_mask()
	await process_frame
	_car_box()
	_guard()
	print("motion_blur_test: %d failures" % failures)
	quit(1 if failures > 0 else 0)


func _strength() -> void:
	_check(MotionBlur.strength(0.0) == 0.0 and MotionBlur.strength(59.0 / 3.6) == 0.0, "no blur at a standstill or below 60 km/h")
	_check(is_equal_approx(MotionBlur.strength(130.0 / 3.6), 0.5), "half strength at 130 km/h")
	_check(MotionBlur.strength(200.0 / 3.6) == 1.0 and MotionBlur.strength(300.0 / 3.6) == 1.0, "full strength from 200 km/h")
	_check(is_equal_approx(MotionBlur.shutter(1.0 / 60.0), 0.48) and is_equal_approx(MotionBlur.shutter(1.0 / 120.0), 0.96), "the shutter is 8 ms whatever the frame rate")
	_check(MotionBlur.taps(false) == 8 and MotionBlur.taps(true) == 6, "8 taps on the desktop, 6 on touch")
	_check(MotionBlur.max_length(false) == 0.03 and MotionBlur.max_length(true) == 0.02, "blur is at most 3% of the height on the desktop, 2% on touch")


func _setting() -> void:
	_check(MotionBlur.wanted(-1.0, false) and not MotionBlur.wanted(-1.0, true), "unset, blur is on unless the browser asks for reduced motion")
	_check(MotionBlur.wanted(1.0, true) and not MotionBlur.wanted(0.0, false), "the player's choice wins over reduced motion")
	_check(not MotionBlur.built() and not MotionBlur.active(1.0), "native builds never build or draw the blur")
	var s := RaceSettings.new()
	_check(s.motion_blur < 0.0, "a new settings file hasn't chosen yet")


func _cuts() -> void:
	var rel := Transform3D(Basis(), Vector3(0, 2, 6))
	var dt := 1.0 / 60.0
	var speed := 50.0
	var car := Transform3D()
	var moved := car.translated(Vector3(0, 0, -speed * dt))
	_check(not MotionBlur.is_cut(car * rel, moved * rel, speed, dt, false), "a camera following the car at speed isn't a cut")
	_check(MotionBlur.is_cut(car * rel, moved.translated(Vector3(30, 0, 0)) * rel, speed, dt, false), "the camera jumping (a reset, a rewind) is a cut")
	_check(MotionBlur.is_cut(car * rel, moved * rel, speed, dt, true), "the camera's own cut signal (a snap, a blend, looking back) is a cut")
	# A main-thread block: the car went on for the long frame, and the chase
	# camera's lag behind it changed, since it follows by 1 - exp(-18 dt) a frame
	# (steady lag v dt e^(-18 dt) / (1 - e^(-18 dt))). The relative motion this
	# made counted as a cut before, so the blur pulsed sharp after a hitch.
	var lag := func(step: float) -> float: return speed * step * exp(-18.0 * step) / (1.0 - exp(-18.0 * step))
	for long: float in [0.04, 0.12, 0.4]:
		var far := car.translated(Vector3(0, 0, -speed * long))
		var lagged := Transform3D(Basis(Vector3.UP, 0.05), rel.origin + Vector3(0.2, 0.0, lag.call(long) - lag.call(dt)))
		_check(not MotionBlur.is_cut(car * rel, far * lagged, speed, long, false), "a %d ms frame isn't a cut" % roundi(long * 1000.0))
	_check(is_equal_approx(MotionBlur.shutter(0.12) * 0.12, MotionBlur.SHUTTER), "after a long frame the blur is still 8 ms of motion")
	_check(MotionBlur.view_blurs(ChaseCamera.CHASE) and MotionBlur.view_blurs(ChaseCamera.CHASE, true), "the chase view blurs, orbiting too")
	_check(not MotionBlur.view_blurs(ChaseCamera.CHASE, false, true) and not MotionBlur.view_blurs(ChaseCamera.HOOD, true), "not while looking back, or looking around from the hood")


func _camera(pos: Vector3, yaw := 0.0) -> Array:
	var xf := Transform3D(Basis(Vector3.UP, yaw), pos)
	var proj := Projection.create_perspective(70.0, 16.0 / 9.0, 0.05, 4000.0)
	return [xf.affine_inverse(), proj]


func _reprojection() -> void:
	var ground := Plane(Vector3.UP, 0.0)
	var a := _camera(Vector3(0, 2, 0))
	var b := _camera(Vector3(0, 2, -1))
	var view: Transform3D = b[0]
	var proj: Projection = b[1]
	var re := MotionBlur.reprojection(a[1], a[0], view)
	var inv := proj.inverse()
	var plane := view * ground
	# A point on the road ahead, seen from both cameras.
	var p := Vector3(1.0, 0.0, -8.0)
	var now := MotionBlur.project(proj, view, p)
	var then := MotionBlur.project(a[1], a[0], p)
	var v := MotionBlur.screen_motion(Vector2(now.x, now.y), inv, re, plane)
	var want := Vector2(now.x - then.x, now.y - then.y)
	_check(v.distance_to(want) < 0.0005 and v.y > 0.0, "driving forward, the road moves down the screen by its reprojection (%s vs %s)" % [v, want])
	var sky := MotionBlur.screen_motion(Vector2(0.3, 0.2), inv, re, plane)
	_check(sky.length() < 0.00001, "above the horizon, driving straight doesn't blur")
	var far := MotionBlur.project(proj, view, Vector3(0.0, 0.0, -1000.0))
	_check(MotionBlur.screen_motion(Vector2(far.x, far.y), inv, re, plane).length() < 0.00001, "the road beyond %d m blurs by the camera's turn alone" % MotionBlur.FAR)
	var turned := _camera(Vector3(0, 2, 0), 0.02)
	var re_turn := MotionBlur.reprojection(a[1], a[0], turned[0])
	var spin := MotionBlur.screen_motion(Vector2(0.5, 0.2), (turned[1] as Projection).inverse(), re_turn, (turned[0] as Transform3D) * ground)
	_check(spin.x > 0.005 and absf(spin.y) < 0.001, "turning left moves the sky right (%s)" % spin)
	var still := MotionBlur.reprojection(a[1], a[0], a[0])
	_check(MotionBlur.screen_motion(Vector2(0.4, 0.8), (a[1] as Projection).inverse(), still, (a[0] as Transform3D) * ground).length() < 0.00001, "a camera standing still doesn't blur")


func _car_mask() -> void:
	var cam := _camera(Vector3(0, 2, 6))
	var box := AABB(Vector3(-1, 0, -2.3), Vector3(2, 1.3, 4.6))
	var m := MotionBlur.car_mask(cam[1], cam[0], Transform3D(), box)
	_check(absf(m.x - 0.5) < 0.01 and m.y > 0.5 and m.z > 0.05 and m.w > 0.05, "the chase view's car mask sits low in the middle (%s)" % m)
	var inside := _camera(Vector3(0, 1.1, 0))
	_check(MotionBlur.car_mask(inside[1], inside[0], Transform3D(), box) == MotionBlur.NO_CAR, "from inside the car there is no box mask")
	var bumper := _camera(Vector3(0, 0.4, -2.4))
	_check(MotionBlur.car_mask(bumper[1], bumper[0], Transform3D(), box) == MotionBlur.NO_CAR, "the bumper view shows none of the car")
	# A rival wheel to wheel with the followed car, and one alongside the camera
	# with its tail behind it.
	var beside := MotionBlur.car_mask(cam[1], cam[0], Transform3D(Basis(), Vector3(2.4, 0, 0)), box)
	_check(beside.x > 0.6 and beside.z > 0.05, "a car alongside gets its own mask (%s)" % beside)
	var by_eye := MotionBlur.car_mask(cam[1], cam[0], Transform3D(Basis(), Vector3(2.4, 0, 5.0)), box)
	_check(by_eye.z > 0.2 and by_eye.x + by_eye.z > 1.0, "a car reaching behind the camera is cut at the near plane, and covers the screen's side (%s)" % by_eye)
	var behind := MotionBlur.car_mask(cam[1], cam[0], Transform3D(Basis(), Vector3(0, 0, 20)), box)
	_check(behind == MotionBlur.NO_CAR, "a car behind the camera has no mask")
	var off := MotionBlur.car_mask(cam[1], cam[0], Transform3D(Basis(), Vector3(60, 0, -10)), box)
	_check(off == MotionBlur.NO_CAR, "a car off the screen has no mask")
	# A rival passing the chase camera (1.8 m up, tilted 12 degrees down), and one
	# alongside the bumper view's eye (0.4 m up), each with its tail behind the eye.
	var chase_eye := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-12.0)), Vector3(0, 1.8, 0))
	var bumper_eye := Transform3D(Basis(), Vector3(0, 0.4, 0))
	var lens := Projection.create_perspective(75.0, 16.0 / 9.0, 0.05, 4000.0)
	_straddle([chase_eye.affine_inverse(), lens], box, Transform3D(Basis(Vector3.UP, 0.25), Vector3(2.3, 0, 0.6)), "chase")
	_straddle([bumper_eye.affine_inverse(), lens], box, Transform3D(Basis(Vector3.UP, -0.25), Vector3(-2.3, 0, 0.6)), "bumper")
	# The exact test agrees with the box: a ray through its middle is masked, one
	# just past its side isn't.
	var rows := MotionBlur.box_space(cam[0], Transform3D(), box)
	_check(MotionBlur.chord(rows, 0, (Vector3(0, 0.6, 0) - Vector3(0, 2, 6)).normalized()) > 4.0, "a ray through the box's middle runs through its length")
	_check(MotionBlur.chord(rows, 0, (Vector3(1.1, 0.6, 2.3) - Vector3(0, 2, 6)).normalized()) <= 0.0, "a ray past its side misses it")
	var masks := MotionBlur.padded(PackedVector4Array([m]))
	_check(masks.size() == MotionBlur.MAX_CARS and masks[1] == MotionBlur.NO_CAR, "the masks fill the shader's array")
	# The hood: 0.736 of the height at the standing lens; the lens widens with
	# speed and takes the edge up the screen (0.687 at 204 km/h).
	var stand := Projection.create_perspective(68.0, 16.0 / 9.0, 0.05, 4000.0)
	var fast := Projection.create_perspective(81.0, 16.0 / 9.0, 0.05, 4000.0)
	var f0 := MotionBlur.hood_floor(stand, "roadster") + MotionBlur.HOOD_MARGIN
	var f1 := MotionBlur.hood_floor(fast, "roadster") + MotionBlur.HOOD_MARGIN
	_check(absf(f0 - 0.736) < 0.003 and absf(f1 - 0.687) < 0.003, "the Roadster's hood edge follows the lens (%.3f, %.3f)" % [f0, f1])
	_check(absf(MotionBlur.hood_floor(stand, "classic") + MotionBlur.HOOD_MARGIN - 0.716) < 0.003 and absf(MotionBlur.hood_floor(stand, "gt3rs") + MotionBlur.HOOD_MARGIN - 0.743) < 0.003, "the Classic's and the GT3 RS's too")
	_check(MotionBlur.hood_floor(stand, "unknown") <= MotionBlur.hood_floor(stand, "classic"), "a car without a value gets the highest edge")


# A car straddling the camera's plane: its screen bounds run to the screen's
# edge, but its mask covers only the pixels whose rays pass through the box.
func _straddle(cam: Array, box: AABB, xf: Transform3D, name: String) -> void:
	var rect := MotionBlur.car_mask(cam[1], cam[0], xf, box)
	var rows := MotionBlur.box_space(cam[0], xf, box)
	var inv: Projection = cam[1].inverse()
	var in_rect := 0
	var on := 0
	var stray := 0
	var n := 64
	for y in n:
		for x in n:
			var uv := Vector2((x + 0.5) / n, (y + 0.5) / n)
			var q := (uv - Vector2(rect.x, rect.y)).abs()
			if q.x < rect.z and q.y < rect.w:
				in_rect += 1
			var m := MotionBlur.masked(uv, inv, PackedVector4Array([rect]), rows)
			if m > 0.0:
				on += 1
				# Every masked pixel's ray passes within reach of the box.
				var r := MotionBlur._mul(inv, Vector3(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0), 1.0)
				var dir := (Vector3(r.x, r.y, r.z) / r.w).normalized()
				var p := (cam[0] as Transform3D).affine_inverse()
				var hit := false
				for k in 400:
					var at: Vector3 = xf.affine_inverse() * (p * (dir * (0.05 + k * 0.05)))
					if box.grow(0.01).has_point(at):
						hit = true
						break
				if not hit:
					stray += 1
	var share := float(on) / (n * n)
	var bound := float(in_rect) / (n * n)
	_check(share < bound * 0.9 and share > 0.05 and stray == 0, "%s view, a car straddling the camera's plane: its mask covers %.0f%% of the screen, its bounds %.0f%%, and no pixel off the box (%d)" % [name, share * 100.0, bound * 100.0, stray])


# Each car's box takes in its bodywork past the collision shape (a rear wing),
# but no further than BODY_REACH.
func _car_box() -> void:
	var world := Node3D.new()
	get_root().add_child(world)
	var grew := []
	for i in CarCatalog.count():
		var car := Car.new()
		car.definition = CarCatalog.get_car(i)
		world.add_child(car)
		car.global_position = Vector3(i * 10.0, 0.0, 0.0)
		var box := MotionBlur.car_box(car)
		var shape := AABB()
		for n in car.get_children():
			if n is CollisionShape3D and n.shape != null:
				shape = n.transform * n.shape.get_debug_mesh().get_aabb()
		_check(box.encloses(shape) and shape.grow(MotionBlur.BODY_REACH + 0.001).encloses(box), "%s's box holds its collision shape, within reach (%s)" % [car.definition.id, box])
		if box.size.length() > shape.size.length() + 0.05:
			grew.append(car.definition.id)
	_check(not grew.is_empty(), "some cars' bodywork reaches past the collision shape (%s)" % [grew])
	world.free()


func _guard() -> void:
	var g := FrameGuard.new()
	g.web = true
	get_root().add_child(g)
	g.set_level(MotionBlur.GUARD_OFF - 1)
	_check(Graphics.guard_blur, "the guard keeps the blur through level %d" % (MotionBlur.GUARD_OFF - 1))
	g.set_level(MotionBlur.GUARD_OFF)
	_check(not Graphics.guard_blur, "the guard's level %d turns the blur off" % MotionBlur.GUARD_OFF)
	g.set_level(0)
	_check(Graphics.guard_blur, "level 0 gives it back")
	g.queue_free()
