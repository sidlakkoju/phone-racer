class_name AudioClip
extends RefCounted

var name := ""
var rate := 32000
var stereo := false
var loop := true
var frames := 0
var anchor := 1.0
var data := PackedFloat32Array()
var bytes := PackedByteArray()


func encode() -> void:
	var n := data.size()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32767.0))


func to_stream() -> AudioStreamWAV:
	if bytes.is_empty():
		encode()
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = stereo
	s.data = bytes
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = frames
	return s
