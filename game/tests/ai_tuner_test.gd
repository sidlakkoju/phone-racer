extends SceneTree

var drive: DriveScene
var t := 0.0
var phase := "setup"
var last_print := 0.0


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)


func _process(delta: float) -> bool:
	t += delta
	var tuner := drive.ai_tuner
	match phase:
		"setup":
			if t > 0.5:
				tuner.budget = float(OS.get_environment("BUDGET")) if OS.get_environment("BUDGET") != "" else 0.3
				drive.car.tuning.peak_torque = 620.0
				drive.car.tuning.mass = 1350.0
				drive.car.apply_tuning()
				print("changed car: peak torque 620, mass 1350; cache %s" % AiTuner.cache_path(drive.race.line, drive.car.tuning))
				phase = "wait"
				t = 0.0
		"wait":
			if t - last_print > 10.0:
				last_print = t
				print("t=%.0fs  %s" % [t, tuner.status_text()])
			if t > 4.0 and not tuner.running() and tuner.status_text() != "":
				print("FINISHED after %.0fs: %s" % [t, tuner.status_text()])
				var cached := AiTuner.cached_tune(drive.race.line, drive.car.tuning)
				print("cached tune: %s; race director using it: %s" % ["yes" if cached != null else "no", "yes" if cached != null and drive.race.tune != null and is_equal_approx(drive.race.tune.mu, cached.mu) else "no"])
				quit()
			if t > 600.0:
				print("TIMEOUT: %s" % tuner.status_text())
				quit(1)
	return false
