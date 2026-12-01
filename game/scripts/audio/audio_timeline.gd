class_name AudioTimeline
extends RefCounted

var ticks := 0
var gains := PackedFloat32Array()
var pitches := PackedFloat32Array()
var pans := PackedFloat32Array()
var cutoffs := PackedFloat32Array()
var engine := PackedFloat32Array()
var events: Array = []


func push(director: AudioDirector, first_event: int) -> void:
	gains.append_array(director.gain)
	pitches.append_array(director.pitch)
	pans.append(director.surface_pan)
	cutoffs.append(director.tire_cutoff)
	engine.append_array(PackedFloat32Array([director.rpm, director.load_mix, director.engine_throttle, director.limit, director.engine_gain, maxf(director.hood, 0.45 * director.bumper), director.cabin]))
	for i in range(first_event, director.events.size()):
		var e: Array = director.events[i]
		events.append([ticks, e[0], e[1], e[2], e[3]])
	ticks += 1
