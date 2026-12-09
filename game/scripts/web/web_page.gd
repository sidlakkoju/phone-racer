class_name WebPage
extends RefCounted
## The page around the web build (web/shell.html): URL parameters, whether the
## visitor has a touchscreen, and tilt for steering. Godot's web build reads no
## motion sensors, so the page turns deviceorientation events into a gravity
## vector in window.phoneRacer.tilt. Everything here is inert off the web.

static var _page: JavaScriptObject
static var _tilt: JavaScriptObject
static var _touch := -1
static var _ready_sent := false


static func active() -> bool:
	return OS.has_feature("web")


## A URL parameter, "" when absent: ?GFX_TIER=low, ?touch=1.
static func param(name: String) -> String:
	if not active():
		return ""
	var value: Variant = JavaScriptBridge.eval("new URLSearchParams(location.search).get(%s) || ''" % JSON.stringify(name), true)
	return str(value) if value != null else ""


## A value from the page's config.js (written by tools/build_web.sh), "" when unset.
static func config(key: String) -> String:
	if not active():
		return ""
	var value: Variant = JavaScriptBridge.eval("String(((window.phoneRacerConfig || {})[%s]) || '')" % JSON.stringify(key), true)
	return str(value) if value != null else ""


## Shows a value on window.phoneRacer for tests and debugging.
static func publish(key: String, value: String) -> void:
	if active():
		JavaScriptBridge.eval("window.phoneRacer && (window.phoneRacer[%s] = %s)" % [JSON.stringify(key), JSON.stringify(value)], true)


## True on phones and tablets, where the game drives by touch and tilt
## instead of a keyboard or a paired phone. ?touch=1 or ?touch=0 overrides it.
static func touch() -> bool:
	if not active():
		return false
	if _touch < 0:
		var forced := param("touch")
		if forced != "":
			_touch = 1 if forced == "1" else 0
		else:
			_touch = 1 if JavaScriptBridge.eval("matchMedia('(pointer: coarse)').matches && navigator.maxTouchPoints > 0", true) else 0
	return _touch == 1


## Tells the page the game is drawing, so it can take its loading screen down.
static func ready() -> void:
	if _ready_sent or not active():
		return
	_ready_sent = true
	JavaScriptBridge.eval("window.phoneRacer && window.phoneRacer.onGameReady && window.phoneRacer.onGameReady()", true)


## The direction of gravity in the device's frame (x right, y up the screen
## in portrait, z out of it), like Input.get_gravity() on iOS; zero until the
## page has a reading.
static func gravity() -> Vector3:
	if not active() or not _bind():
		return Vector3.ZERO
	if not _tilt.ok:
		return Vector3.ZERO
	return Vector3(float(_tilt.x), float(_tilt.y), float(_tilt.z))


static func _bind() -> bool:
	if _tilt != null:
		return true
	_page = JavaScriptBridge.get_interface("phoneRacer")
	if _page == null:
		return false
	_tilt = _page.tilt
	return _tilt != null
