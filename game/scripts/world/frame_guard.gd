class_name FrameGuard
extends Node

const FLOOR_FPS := 60.0
const MIN_SCALE := 0.5
const STEP := 0.05
const WINDOW := 1.0
const RECOVER_AFTER := 8.0
const MAX_FRAME := 0.25

var viewport: Viewport
var cut := 0.0
var fps := 0.0
var _t := 0.0
var _frames := 0
var _good := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	if viewport == null or delta > MAX_FRAME:
		return
	_t += delta
	_frames += 1
	if _t < WINDOW:
		return
	fps = _frames / _t
	_t = 0.0
	_frames = 0
	var top: float = Graphics.settings.scale
	if fps < FLOOR_FPS * 0.95:
		cut = minf(cut + STEP, maxf(top - MIN_SCALE, 0.0))
		_good = 0.0
	elif fps >= FLOOR_FPS * 0.98:
		_good += WINDOW
		if _good >= RECOVER_AFTER and cut > 0.0:
			cut = maxf(cut - STEP, 0.0)
			_good = 0.0
	viewport.scaling_3d_scale = maxf(top - cut, minf(MIN_SCALE, top))
