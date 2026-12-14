class_name RoadsterRadio
extends AudioStreamPlayer

## Three original looping synth pieces. One short pluck sample, pitched
## per note. No background playback until the driver presses Play.
const SONGS := ["Afterglow", "Night Circuit", "Low Orbit"]
const TEMPOS := [94, 120, 78]
const ROOTS := [[0, -5, -3, -7], [-2, -2, 1, 3], [-7, -3, 0, 2]]
const PATTERNS := [[0, 7, 12, 15, 14, 7, 10, 7], [12, 0, 7, 0, 10, 7, 12, 3], [7, 14, 19, 15, 12, 10, 7, 3]]
const STEPS := 256

var song := 0
var level := 5
var cursor := 0.0
var repeat := false
var _last := -1
var _note := AudioStreamWAV.new()
var _voices: AudioStreamPlaybackPolyphonic


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	stream = AudioStreamPolyphonic.new()
	_note.format = AudioStreamWAV.FORMAT_16_BITS
	_note.mix_rate = 22050
	var pcm := PackedByteArray()
	pcm.resize(_note.mix_rate * 2)
	for i in _note.mix_rate:
		var t := float(i) / _note.mix_rate
		var p := TAU * 220 * t
		var tone := sin(p) + 0.27 * sin(p * 2.001) + 0.12 * sin(p * 3)
		var envelope := minf(t * 90, 1) * exp(-5 * t) * (1.0 - t)
		pcm.encode_s16(i * 2, roundi(21000 * tone * envelope))
	_note.data = pcm
	set_level(level)


func set_level(value: int) -> void:
	level = clampi(value, 0, 10)
	volume_linear = level * 0.042


func select(index: int) -> void:
	song = posmod(index, SONGS.size())
	cursor = 0
	_last = -1
	play()
	_voices = get_stream_playback() as AudioStreamPlaybackPolyphonic


func toggle() -> void:
	if playing:
		stop()
	else:
		play()
		_voices = get_stream_playback() as AudioStreamPlaybackPolyphonic


func duration() -> float:
	return STEPS * 30.0 / TEMPOS[song]


func _process(delta: float) -> void:
	if not playing:
		return
	var drive := get_parent() as DriveScene
	if drive.menu.active or drive.car.definition.id != "roadster":
		stop()
		return
	cursor += delta
	if cursor >= duration():
		select(song if repeat else song + 1)
	var step := floori(cursor * TEMPOS[song] / 30.0)
	if step == _last or _voices == null:
		return
	_last = step
	var root: int = ROOTS[song][(step / 8) % 4]
	var note: int = PATTERNS[song][step % 8]
	if step % 4 == 0:
		_voices.play_stream(_note, 0, -2, pow(2, (root - 12) / 12.0))
	if step % 2 == 0 or (step / 32) % 2 == 1:
		_voices.play_stream(_note, 0, -7, pow(2, (root + note) / 12.0))


func _exit_tree() -> void:
	stop()
	_voices = null
