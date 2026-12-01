extends SceneTree

const STATIC_RPM := [0.0, 950.0, 3000.0, 5000.0, 6000.0, 9000.0, 10000.0]

var drive: DriveScene
var out_dir := ""
var cam: Camera3D
var frame := 0
var phase := "settle"
var shot := 0
var wait := 0
var run_t := 0.0
var log_rows := PackedStringArray()
var limiter_shot := false
var six_shot := false
var max_lag := 0.0
var lim_rpm := Vector2(INF, -INF)
var lim_needle := Vector2(INF, -INF)


func _initialize() -> void:
	out_dir = OS.get_environment("OUT")
	if out_dir == "":
		out_dir = ProjectSettings.globalize_path("res://../logs/camera")
	DirAccess.make_dir_recursive_absolute(out_dir)
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)


func _model() -> CarModel:
	return drive.car._model


func _aim() -> void:
	var needle := _model().tach_needle
	var parent := needle.get_parent() as Node3D
	var center := needle.global_position
	var axis := (parent.global_basis * _model()._tach_axis).normalized()
	cam.global_position = center + axis * 0.2
	cam.look_at(center, drive.car.global_basis.y)


func _process(delta: float) -> bool:
	frame += 1
	match phase:
		"settle":
			if frame == 60:
				drive.goto("ground")
				drive.set_physics_process(false)
				drive.get_node("UI").visible = false
			if frame == 240:
				cam = Camera3D.new()
				cam.fov = 32.0
				cam.near = 0.01
				get_root().add_child(cam)
				cam.current = true
				drive.car.set_physics_process(false)
				drive.camera.set_mode(ChaseCamera.COCKPIT)
				phase = "static"
		"static":
			if wait > 0:
				wait -= 1
				_aim()
				if wait == 0:
					get_root().get_texture().get_image().save_png("%s/tach_static_%05d.png" % [out_dir, int(STATIC_RPM[shot])])
					print("TACH static %5d rpm  needle %.0f" % [STATIC_RPM[shot], _model().needle_rpm])
					shot += 1
				return false
			if shot >= STATIC_RPM.size():
				drive.car.set_physics_process(true)
				var tuning := drive.car.tuning.duplicate() as CarTuning
				tuning.shift_up_rpm = 9800.0
				drive.car.tuning = tuning
				drive.car.apply_tuning()
				drive.camera.set_mode(ChaseCamera.COCKPIT)
				phase = "run"
				return false
			_model()._update_needle(STATIC_RPM[shot], 0.0)
			_aim()
			wait = 40 if shot == 0 else 12
		"run":
			run_t += delta
			_aim()
			if run_t > 9.0:
				_report()
				quit()
	return false


func _physics_process(delta: float) -> bool:
	if phase != "run":
		return false
	var car := drive.car
	car.input_steer = 0.0
	car.input_brake = 0.0
	car.input_throttle = 1.0 if run_t > 1.0 else 0.0
	var m := _model()
	var row := "%.4f,%.1f,%.1f,%d,%d" % [run_t, car.engine_rpm, m.needle_rpm, car.gear, 1 if car.limiter else 0]
	log_rows.append(row)
	if run_t > 1.5 and absf(car.engine_rpm - m.needle_rpm) > max_lag and not car.limiter and car.shifting <= 0.0:
		max_lag = absf(car.engine_rpm - m.needle_rpm)
	if car.limiter:
		lim_rpm = Vector2(minf(lim_rpm.x, car.engine_rpm), maxf(lim_rpm.y, car.engine_rpm))
		lim_needle = Vector2(minf(lim_needle.x, m.needle_rpm), maxf(lim_needle.y, m.needle_rpm))
	if not six_shot and run_t > 1.0 and m.needle_rpm > 5950.0:
		six_shot = true
		_save_later("tach_live_6000")
	if not limiter_shot and car.limiter and run_t > 2.0:
		limiter_shot = true
		_save_later("tach_live_limiter")
	return false


func _save_later(name: String) -> void:
	await process_frame
	await process_frame
	var m := _model()
	get_root().get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])
	print("TACH live shot %s  engine %.0f  needle %.0f" % [name, drive.car.engine_rpm, m.needle_rpm])


func _report() -> void:
	var f := FileAccess.open(out_dir + "/tach_run.csv", FileAccess.WRITE)
	f.store_line("t,engine_rpm,needle_rpm,gear,limiter")
	for r in log_rows:
		f.store_line(r)
	print("TACH run: max |engine-needle| outside limiter/shifts %.0f rpm" % max_lag)
	print("TACH limiter: engine %.0f..%.0f  needle %.0f..%.0f" % [lim_rpm.x, lim_rpm.y, lim_needle.x, lim_needle.y])
