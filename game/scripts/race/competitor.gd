class_name Competitor
extends RefCounted

var id := -1
var car: Car
var driver: AiDriver
var name := ""
var color := Color.WHITE
var is_player := false

var idx := -1
var s := 0.0
var d := 0.0
var v_s := 0.0
var v_d := 0.0
var pace := 0.0
var crossings := 0
var progress := 0.0
var position := 1
var finished := false
var finish_time := 0.0
var lap_start := -1.0
var last_lap := -1.0
var best_lap := -1.0
var off_track := false
var off_track_count := 0
var resets := 0
var heading_error := 0.0
var rescue_pending := false
var rescue_wait := 0.0
var last_off_end := -100.0
var grid_slot := 0
var lap_times := PackedFloat32Array()
var spins := 0


func lap_number(total: int) -> int:
	return clampi(crossings, 1, total)
