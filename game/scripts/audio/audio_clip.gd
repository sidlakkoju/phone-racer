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
## The web build's baked clips arrive as FLAC (BakedSfx), decoded by unpack() into
## `bytes` the first time they're used. Empty everywhere else.
var flac := PackedByteArray()


func encode() -> void:
	var n := data.size()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32767.0))


## Decodes a baked clip's FLAC into the 16-bit samples it was made from, once.
## False if it didn't decode, and the clip is left empty for its bank to render.
func unpack() -> bool:
	if flac.is_empty():
		return true
	bytes = NativeFlac.decode(flac)
	flac = PackedByteArray()
	if bytes.size() != frames * (2 if stereo else 1) * 2:
		push_error("%s: baked FLAC decoded to %d bytes" % [name, bytes.size()])
		bytes = PackedByteArray()
		return false
	return true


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
