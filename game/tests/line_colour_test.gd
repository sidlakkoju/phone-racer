extends SceneTree

var drive: DriveScene
var t := 0.0
var phase := "setup"
var braking := false
var log_timer := 0.0
var changes := 0
var flips := 0
var last_cat := ""


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)


func _name(c: Color) -> String:
	if c.is_equal_approx(RacingLineView.GO):
		return "green"
	if c.is_equal_approx(RacingLineView.EASE):
		return "yellow"
	if c.r > 0.9 and c.g < 0.3:
		return "red"
	if c.r > 0.9 and c.g < 0.6:
		return "orange"
	return "yellow-orange"


func _physics_process(delta: float) -> bool:
	t += delta
	var lv := drive.line_view
	if phase == "setup":
		if t > 0.2:
			var tr := drive.track
			drive.set_physics_process(false)
			var k := int(OS.get_environment("START")) if OS.get_environment("START") != "" else 200
			var tan: Vector3 = tr.tangents[k]
			var p: Vector3 = tr.points[k]
			drive.car.reset_to(Transform3D(Basis.looking_at(tan, Vector3.UP), Vector3(p.x, tr.surface_height(p.x, p.z) + 0.55, p.z)))
			var v0 := float(OS.get_environment("V0")) if OS.get_environment("V0") != "" else 20.0
			drive.car.linear_velocity = tan * v0
			for w in drive.car.wheels:
				w.spin = v0 / w.radius
			# The Roadster has only one forward ratio.
			drive.car.gear = mini(3, drive.car.tuning.gear_ratios.size())
			phase = "drive"
			t = 0.0
		return false
	var idx: int = lv._idx
	if idx < 0:
		return false
	var n: int = lv._pos.size()
	var colors: PackedColorArray = lv.project(idx, maxf(drive.car.speed, 0.0), 250)
	var first_red := -1
	for k in colors.size():
		if _name(colors[k]) == "red":
			first_red = k
			break
	var shown: Color = lv.blended(0)
	var under := _name(shown)
	var level := clampf((0.85 - shown.g) / 0.67, 0.0, 1.0)
	if under != last_cat:
		flips += 1
		last_cat = under
	if OS.get_environment("DEBUG") != "" and t < 0.6:
		print("DBG t=%.3f idx=%d raw=%s shown=%s" % [t, idx, colors[0], shown])
	braking = level > 0.3
	var target: Vector3 = lv._pos[(idx + 12) % n]
	var to := target - drive.car.global_position
	var fwd := -drive.car.global_transform.basis.z
	var err := atan2(fwd.cross(to).y, fwd.dot(to))
	drive.car.input_steer = clampf(-err * 2.0, -1.0, 1.0)
	drive.car.input_throttle = 0.0 if level > 0.15 else (1.0 if level < 0.05 else 0.3)
	drive.car.input_brake = level if braking else 0.0
	log_timer += delta
	if log_timer >= 0.25:
		log_timer = 0.0
		print("t=%.2f v=%5.1f env=%5.1f shown=%-13s brake=%.2f first_red=%s" % [t, drive.car.speed, lv._speed[idx], under, drive.car.input_brake, str(first_red) + " m" if first_red >= 0 else "none"])
	var limit := float(OS.get_environment("RUN_SECONDS")) if OS.get_environment("RUN_SECONDS") != "" else 12.0
	if t > limit:
		print("END t=%.2f v=%.1f env=%.1f  colour category changes %d (%.1f per s)" % [t, drive.car.speed, lv._speed[idx], flips, flips / t])
		quit()
	return false
