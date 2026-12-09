class_name FrameGuard
extends Node

const FLOOR_FPS := 60.0
const MIN_SCALE := 0.5
const STEP := 0.05
const WINDOW := 1.0
const RECOVER_AFTER := 8.0
const STEP_DOWN_AFTER := 3
const SETTLE_AFTER_TIER := 10.0
const MAX_FRAME := 0.25
const LOW_RATE := 30

var viewport: Viewport
var drive: DriveScene
var cut := 0.0
var fps := 0.0
var tier_drops := 0
var _t := 0.0
var _frames := 0
var _good := 0.0
var _floor_windows := 0
var _settle := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	if viewport == null or delta > MAX_FRAME:
		return
	_settle = maxf(_settle - delta, 0.0)
	_t += delta
	_frames += 1
	if _t < WINDOW:
		return
	observe(_frames / _t)
	_t = 0.0
	_frames = 0


func observe(measured: float) -> void:
	fps = measured
	if _settle > 0.0 or _idle():
		return
	var top: float = Graphics.settings.scale
	var lowest := minf(MIN_SCALE, top)
	var floor_fps := FLOOR_FPS if drive == null or drive.display_cap <= 0 else minf(FLOOR_FPS, drive.display_cap)
	if fps < floor_fps * 0.95:
		_good = 0.0
		if top - cut > lowest + 0.001:
			cut = minf(cut + STEP, top - lowest)
			_floor_windows = 0
		else:
			_floor_windows += 1
			if _floor_windows >= STEP_DOWN_AFTER:
				_floor_windows = 0
				_drop_tier()
	elif fps >= floor_fps * 0.98:
		_floor_windows = 0
		_good += WINDOW
		if _good >= RECOVER_AFTER and cut > 0.0:
			cut = maxf(cut - STEP, 0.0)
			_good = 0.0
	viewport.scaling_3d_scale = maxf(Graphics.settings.scale - cut, minf(MIN_SCALE, Graphics.settings.scale))


func _idle() -> bool:
	return drive != null and drive.menu != null and drive.menu.active


func _drop_tier() -> void:
	if drive == null:
		return
	var i := Graphics.tier_index()
	if drive.display_cap <= 0 or drive.display_cap > LOW_RATE:
		cut = 0.0
		_settle = SETTLE_AFTER_TIER
		drive.cap_display(LOW_RATE)
		return
	if i <= 0 or Graphics.mobile():
		return
	tier_drops += 1
	cut = 0.0
	_settle = SETTLE_AFTER_TIER
	drive.set_graphics(i - 1)
