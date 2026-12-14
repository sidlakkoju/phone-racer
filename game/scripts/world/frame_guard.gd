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

# The web build's ladder, one level per slow second. Each step is [MSAA cut,
# fraction of baseline resolution]. The first cut also removes the extra pixels
# on dense displays (Graphics.web_density). On desktop it draws MSAA at 2x, which turns
# on View3D's FXAA by day (Graphics.post_aa), then the 3D picture's resolution
# drops in 10% steps to 70% (the 3D is already drawn below the canvas's
# resolution, see Graphics.view_output, and lower gets soft). Phones draw 2x MSAA
# anyway and step down to 75% of the budgeted picture. The last automatic level also
# turns the motion blur off (MotionBlur.GUARD_OFF). Two more levels,
# the sun's shadow drawn to WEB_SHADOW_NEAR metres in one map and then no sun
# shadow, are only set by hand (?GFX_GUARD=<steps> and <steps + 1>): changing the
# shadow mode needs new shader variants for every lit material, which on the web
# compile mid-drive (tens of links and frames of several hundred ms), so the guard
# would cause the stutter it is there to stop. MSAA and resolution changes only
# resize buffers and compile nothing. A level is given back after
# WEB_RECOVER_AFTER good seconds; one taken back within WEB_RELAPSE of being given
# back doubles that wait, so a device on the edge doesn't flicker.
const WEB_STEPS := [[false, 1.0], [true, 1.0], [true, 0.9], [true, 0.8], [true, 0.7]]
const WEB_TOUCH_STEPS := [[false, 1.0], [false, 0.93], [false, 0.87], [false, 0.81], [false, 0.75]]
const WEB_SHADOW_NEAR := 60.0
const WEB_RECOVER_AFTER := 8.0
const WEB_RECOVER_MAX := 120.0
const WEB_RELAPSE := 15.0
const WEB_SETTLE := 2.0
const WEB_SETTLE_SHADOWS := 6.0
# A second is slow when a quarter of its frames miss the floor's frame time,
# so a lone hitch (a shader compiling) doesn't lower anything.
const WEB_SLOW_SHARE := 0.25
# A frame missed it when it took WEB_MISSED floor periods or more. A frame that
# misses vsync takes a whole extra display period (33 ms at 60 Hz, 25 ms on a
# 120 Hz screen drawing every second frame), while a frame on time varies by a
# millisecond or two around 16.7 ms: at 120 Hz, a quarter of on-time frames land
# over 17.5 ms, which kept a Mac that never missed a frame at 60% resolution.
const WEB_MISSED := 1.35

var viewport: Viewport
var drive: DriveScene
var cut := 0.0
var fps := 0.0
var tier_drops := 0
var web := Graphics.web()
## The web ladder's level: 0 is full quality.
var level := 0
var _t := 0.0
var _frames := 0
var _slow_frames := 0
var _good := 0.0
var _floor_windows := 0
var _settle := 0.0
var _recover_after := WEB_RECOVER_AFTER
var _since_recover := INF

# The web level outlives the scene, which the game rebuilds for each track.
static var _kept_level := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if web:
		var forced := Graphics.env("GFX_GUARD")
		if forced.is_valid_int():
			set_level(forced.to_int())
			set_process(false)
		else:
			set_level(_kept_level)
			# Let the first seconds' loading and compiling pass.
			_settle = 5.0


func _process(delta: float) -> void:
	if viewport == null or delta > MAX_FRAME:
		return
	_settle = maxf(_settle - delta, 0.0)
	_since_recover += delta
	if web and (_settle > 0.0 or _idle()):
		_t = 0.0
		_frames = 0
		_slow_frames = 0
		return
	_t += delta
	_frames += 1
	if web and delta > WEB_MISSED / floor_fps():
		_slow_frames += 1
	if _t < WINDOW:
		return
	if web:
		observe_web(float(_slow_frames) / _frames)
	else:
		observe(_frames / _t)
	_t = 0.0
	_frames = 0
	_slow_frames = 0


func observe(measured: float) -> void:
	fps = measured
	if _settle > 0.0 or _idle():
		return
	var top: float = Graphics.settings.scale
	var lowest := top if Graphics.mobile() else minf(MIN_SCALE, top)
	if fps < FLOOR_FPS * 0.95:
		_good = 0.0
		if top - cut > lowest + 0.001:
			cut = minf(cut + STEP, top - lowest)
			_floor_windows = 0
		else:
			_floor_windows += 1
			if _floor_windows >= STEP_DOWN_AFTER:
				_floor_windows = 0
				_drop_tier()
	elif fps >= FLOOR_FPS * 0.98:
		_floor_windows = 0
		_good += WINDOW
		if _good >= RECOVER_AFTER and cut > 0.0:
			cut = maxf(cut - STEP, 0.0)
			_good = 0.0
	viewport.scaling_3d_scale = maxf(Graphics.settings.scale - cut, minf(MIN_SCALE, Graphics.settings.scale))


## The frame rate the web ladder defends: 60, or the display's own rate when
## it is lower (iOS Low Power Mode runs the page at 30).
func floor_fps() -> float:
	var hz := WebPage.display_hz()
	return minf(FLOOR_FPS, float(hz)) if hz > 0 else FLOOR_FPS


## One second on the web: slow_share is the fraction of its frames that took
## longer than the floor allows.
func observe_web(slow_share: float) -> void:
	if slow_share >= WEB_SLOW_SHARE:
		_good = 0.0
		if level < auto_levels() - 1:
			if _since_recover < WEB_RELAPSE:
				_recover_after = minf(_recover_after * 2.0, WEB_RECOVER_MAX)
			set_level(level + 1)
	elif slow_share < 0.05:
		_good += WINDOW
		if _good >= _recover_after and level > 0:
			_good = 0.0
			_since_recover = 0.0
			set_level(level - 1)


## The web ladder's automatic steps for this device.
static func web_steps() -> Array:
	return WEB_TOUCH_STEPS if WebPage.touch() else WEB_STEPS


## The levels the guard steps through on its own; two shadow levels follow.
static func auto_levels() -> int:
	return web_steps().size()


static func levels() -> int:
	return auto_levels() + 2


func set_level(k: int) -> void:
	var steps := web_steps()
	k = clampi(k, 0, levels() - 1)
	var step: Array = steps[mini(k, steps.size() - 1)]
	var shadows := clampi(k - (steps.size() - 1), 0, 2)
	var was_shadows := Graphics.guard_shadows
	level = k
	_kept_level = k
	Graphics.guard_msaa = step[0]
	Graphics.guard_scale = step[1]
	Graphics.guard_shadows = shadows
	Graphics.guard_blur = k < MotionBlur.GUARD_OFF
	if viewport != null:
		viewport.msaa_3d = Graphics.msaa_mode()
	if drive != null and drive.view != null:
		drive.view.refresh()
	if shadows != was_shadows and drive != null:
		drive.lighting().refresh_graphics()
	_settle = WEB_SETTLE_SHADOWS if shadows != was_shadows else WEB_SETTLE
	WebPage.publish("guard", str(level))


## The menu, and a track building a slice a frame on the web, make slow frames
## that say nothing about the device's drawing.
func _idle() -> bool:
	return drive != null and ((drive.menu != null and drive.menu.active) or drive.track_building())


func _drop_tier() -> void:
	if drive == null:
		return
	var i := Graphics.tier_index()
	if i <= 0 or Graphics.mobile():
		return
	tier_drops += 1
	cut = 0.0
	_settle = SETTLE_AFTER_TIER
	drive.set_graphics(i - 1)
