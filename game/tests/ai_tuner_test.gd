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
				var line := drive.race.line
				var copy: RacingLineData = load(AiTuner.unpack_line(line.cache_path))
				if copy.signature != line.signature() or copy.offsets != load(line.cache_path).offsets:
					print("FAIL the line copied out of an exported pack differs from the packed one")
				tuner.budget = float(OS.get_environment("BUDGET")) if OS.get_environment("BUDGET") != "" else 0.3
				drive.car.tuning.peak_torque = 620.0
				drive.car.tuning.mass = 1350.0
				drive.car.apply_tuning()
				# An earlier run's tune for this made-up car would leave nothing to do.
				var cache := AiTuner.cache_path(drive.race.line, drive.car.tuning)
				DirAccess.remove_absolute(cache)
				print("changed car: peak torque 620, mass 1350; cache %s" % cache)
				phase = "wait"
				t = 0.0
		"wait":
			if t - last_print > 10.0:
				last_print = t
				print("t=%.0fs  %s" % [t, tuner.status_text()])
			if t > 4.0 and not tuner.running() and tuner.status_text() != "":
				print("FINISHED after %.0fs: %s" % [t, tuner.status_text()])
				phase = "apply"
				t = 0.0
			if t > 600.0:
				print("TIMEOUT: %s" % tuner.status_text())
				quit(1)
		"apply":
			if t > 0.5:
				var cached := AiTuner.cached_tune(drive.race.line, drive.car.tuning)
				var used := cached != null and drive.race.tune != null and is_equal_approx(drive.race.tune.mu, cached.mu)
				print("%s the tune is cached and the race director uses it" % ("PASS" if used else "FAIL"))
				quit(0 if used else 1)
	return false
