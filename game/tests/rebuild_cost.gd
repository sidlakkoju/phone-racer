extends SceneTree

var drive: DriveScene
var f := 0


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	get_root().add_child(drive)


func _ms(t0: int) -> String:
	return "%.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0)


func _process(_d: float) -> bool:
	f += 1
	if f != 10:
		return false
	var race := drive.race
	var tuning := drive.car.tuning
	var t0 := Time.get_ticks_usec()
	race.build_line(tuning)
	print("build_line total %s" % _ms(t0))
	t0 = Time.get_ticks_usec()
	var tune := TrackTune.load_for_grip(race.line, tuning.tire_grip, tuning.car_id)
	print("  load_for_grip %s" % _ms(t0))
	t0 = Time.get_ticks_usec()
	race.line.refresh()
	print("  GDScript line.refresh %s" % _ms(t0))
	t0 = Time.get_ticks_usec()
	race.native.build(race.track.native, tuning, race.line.line_d, race.line.edge_margin, race.line.curb_reach, tune)
	print("  native build %s" % _ms(t0))
	t0 = Time.get_ticks_usec()
	drive.line_view._rebuild()
	print("  line view refresh %s" % _ms(t0))
	t0 = Time.get_ticks_usec()
	for i in 100:
		AiTuner.tuning_key(tuning)
	print("  tuning_key per call %.3f ms" % ((Time.get_ticks_usec() - t0) / 100000.0))
	t0 = Time.get_ticks_usec()
	AiTuner.covered(tuning, race.line)
	print("  covered check %s" % _ms(t0))
	quit()
	return false
