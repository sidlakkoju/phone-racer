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
	var car := Transform3D(Basis(), Vector3(0, 0, 0))
	var rel := Transform3D(Basis(), Vector3(0, 2, 6))
	var dt := 1.0 / 60.0
	var speed := 50.0
	var moved := car.translated(Vector3(0, 0, -speed * dt))
	_check(not MotionBlur.is_cut(car * rel, moved * rel, rel, rel, speed, dt), "a camera following the car at speed isn't a cut")
	_check(MotionBlur.is_cut(car * rel, moved.translated(Vector3(30, 0, 0)) * rel, rel, rel, speed, dt), "the camera jumping (a reset, a rewind) is a cut")
	var hood := Transform3D(Basis(), Vector3(0, 1.1, -0.5))
	_check(MotionBlur.is_cut(car * rel, moved * hood, rel, hood, speed, dt), "a change of view is a cut")
	var looked := Transform3D(Basis(Vector3.UP, 0.2), rel.origin)
	_check(MotionBlur.is_cut(car * rel, moved * looked, rel, looked, speed, dt), "the camera swinging round the car is a cut")
	var lag := Transform3D(Basis(Vector3.UP, 0.01), Vector3(0.03, 2, 6))
	_check(not MotionBlur.is_cut(car * rel, moved * lag, rel, lag, speed, dt), "the chase camera's lag in a bend isn't")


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
	_check(MotionBlur.FLOOR.has(ChaseCamera.HOOD), "the hood view masks the bottom of the screen")
	_check(not MotionBlur.view_blurs(ChaseCamera.COCKPIT) and not MotionBlur.view_blurs(ChaseCamera.OVERHEAD), "the cockpit and overhead views don't blur")
	_check(MotionBlur.view_blurs(ChaseCamera.CHASE) and MotionBlur.view_blurs(ChaseCamera.FAR_CHASE) and MotionBlur.view_blurs(ChaseCamera.HOOD) and MotionBlur.view_blurs(ChaseCamera.BUMPER), "the chase, hood and bumper views do")
	var bumper := _camera(Vector3(0, 0.4, -2.4))
	_check(not MotionBlur.FLOOR.has(ChaseCamera.BUMPER) and MotionBlur.car_mask(bumper[1], bumper[0], Transform3D(), box) == MotionBlur.NO_CAR, "the bumper view shows none of the car and masks nothing")
	_check(not MotionBlur.FLOOR.has(ChaseCamera.CHASE) and not MotionBlur.FLOOR.has(ChaseCamera.FAR_CHASE), "the chase views mask the car instead")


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
