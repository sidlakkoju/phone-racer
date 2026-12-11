class_name MotionBlur
extends RefCounted
## Camera motion blur for the web build, drawn by View3D's post pass
## (web_post.gdshader) on the 3D's own pixels before the upscale. Native builds
## never build it: Forward+ and Mobile render exactly as before.
##
## Compatibility gives the post pass no depth or velocity buffer, so each pixel's
## depth comes from the road's tangent plane under the watched car: a ray that
## meets the plane within FAR metres blurs by where that ground point was on the
## last frame's screen; a ray above the horizon or beyond FAR blurs by the camera's
## turn alone. The car itself moves with the camera, so it is masked out (its
## screen box in the chase views, the bottom of the screen in the hood view; the
## cockpit view doesn't blur). The HUD is drawn above View3D, so it stays sharp.
##
## The logic is here as static functions (tests/motion_blur_test.gd); View3D owns
## one MotionBlur for the frame-to-frame state.

## How long the shutter is open, in seconds: blur covers this much of the motion
## whatever the frame rate.
const SHUTTER := 0.008
## The car's speed where blur starts, and where it is full, in km/h.
const FROM_KMH := 60.0
const FULL_KMH := 200.0
## The longest blur, as a fraction of the screen's height (desktop, touch).
const MAX_LENGTH := 0.03
const MAX_LENGTH_TOUCH := 0.02
## Taps along the blur (desktop, touch).
const TAPS := 8
const TAPS_TOUCH := 6
## Ground further than this, in metres, blurs by the camera's turn alone.
const FAR := 400.0
## The blur's strength while the lighting has its floodlights on. Night is the
## owner's reference look: its floodlights stand above the horizon, which only
## the camera's turn blurs, so they stay sharp on the straights; half strength
## keeps the road softer than by day and their streaks short in the bends.
## ?GFX_BLUR_NIGHT=<x> overrides it, for comparisons.
const NIGHT := 0.5
## The FrameGuard level from which there is no blur (FrameGuard.WEB_STEPS).
const GUARD_OFF := 4
## The camera moving against the car faster than this (m/s, rad/s) is a cut, a
## blend between views, or the player looking around: no blur until it settles.
const CUT_SPEED := 4.0
const CUT_TURN := 1.5
## The camera moving further in a frame than the car's speed explains, plus this
## many metres, is a cut (a reset, a rewind, watching another car).
const CUT_JUMP := 1.0
## Seconds the blur takes to come back after a cut.
const FADE_IN := 0.25
## The car's screen box is grown by this factor for the mask.
const CAR_MARGIN := 1.12
## Where the car starts at the bottom of the screen in the views from on it
## (ChaseCamera mode -> UV y of the hood's top edge). Nothing below it blurs. The
## bumper view shows none of the car; the cockpit doesn't blur (view_blurs).
const FLOOR := {2: 0.71}
## No car mask, no floor mask.
const NO_CAR := Vector4(0.5, 0.5, 0.0, 0.0)
const NO_FLOOR := 2.0

static var _forced := "?"
static var _reduced := -1
static var _night := -1.0

var _prev_view := Transform3D()
var _prev_proj := Projection()
var _prev_rel := Transform3D()
var _prev_cam := Transform3D()
var _has_prev := false
var _fade := 0.0
var _boxes := {}


## The strength at night: NIGHT, or ?GFX_BLUR_NIGHT.
static func night() -> float:
	if _night < 0.0:
		var v := Graphics.env("GFX_BLUR_NIGHT")
		_night = v.to_float() if v != "" else NIGHT
	return _night


## True on the web unless ?GFX_BLUR=0: View3D then builds the post pass, so the
## setting can turn blur on and off without compiling anything.
static func built() -> bool:
	return Graphics.web() and forced() != "0"


## ?GFX_BLUR=1 or =0 on the web (GFX_BLUR elsewhere), "" when not given.
static func forced() -> String:
	if _forced == "?":
		_forced = Graphics.env("GFX_BLUR")
	return _forced


## Whether the page asks for less motion (prefers-reduced-motion).
static func reduced_motion() -> bool:
	if _reduced < 0:
		_reduced = 0
		if WebPage.active():
			_reduced = 1 if JavaScriptBridge.eval("matchMedia('(prefers-reduced-motion: reduce)').matches", true) else 0
	return _reduced == 1


## Whether blur is on for the setting RaceSettings.motion_blur: 1 on, 0 off,
## below 0 not chosen yet (on unless the page asks for reduced motion).
## ?GFX_BLUR overrides it.
static func wanted(setting: float, reduced := false) -> bool:
	var f := forced()
	if f != "":
		return f == "1"
	if setting < 0.0:
		return not reduced
	return setting > 0.5


## True when the web build draws blur now (before the per-frame gates below).
static func active(setting: float) -> bool:
	return built() and wanted(setting, reduced_motion()) and Graphics.guard_blur


## The blur's strength at a speed in m/s.
static func strength(speed: float) -> float:
	return smoothstep(FROM_KMH / 3.6, FULL_KMH / 3.6, speed)


## The factor on one frame's screen motion that gives SHUTTER's worth of it.
static func shutter(delta: float) -> float:
	return SHUTTER / clampf(delta, 0.004, 0.1)


static func taps(touch: bool) -> int:
	return TAPS_TOUCH if touch else TAPS


static func max_length(touch: bool) -> float:
	return MAX_LENGTH_TOUCH if touch else MAX_LENGTH


## Whether a ChaseCamera view blurs. The cockpit doesn't: its pillars and mirror
## move with the camera, but the ground's plane behind them would smear them,
## and each car's cabin is shaped differently. The road it shows is near the
## horizon, where the blur would be small anyway. The overhead view looks down
## from far above.
static func view_blurs(mode: int) -> bool:
	return mode != ChaseCamera.COCKPIT and mode != ChaseCamera.OVERHEAD


## True when the camera's move from `prev` to `cur` in `delta` seconds isn't a
## camera following a car: `prev_rel` and `cur_rel` are the camera in the car's
## frame, `speed` the car's speed.
static func is_cut(prev: Transform3D, cur: Transform3D, prev_rel: Transform3D, cur_rel: Transform3D, speed: float, delta: float) -> bool:
	delta = maxf(delta, 0.001)
	if prev.origin.distance_to(cur.origin) > speed * delta * 1.5 + CUT_JUMP:
		return true
	if prev_rel.origin.distance_to(cur_rel.origin) > CUT_SPEED * delta:
		return true
	var a := prev_rel.basis.get_rotation_quaternion()
	var b := cur_rel.basis.get_rotation_quaternion()
	return a.angle_to(b) > CUT_TURN * delta


## The ground's plane under a car: through its grounded wheels' contacts, at
## the drawn (interpolated) car's place; its own floor when it is airborne.
static func ground_plane(car: Car) -> Plane:
	var xf := car.get_global_transform_interpolated()
	var n := Vector3.ZERO
	var c := Vector3.ZERO
	var k := 0
	for w in car.wheels:
		if w.grounded:
			n += w.normal
			c += w.contact
			k += 1
	if k == 0 or n.length_squared() < 0.01:
		var up := xf.basis.y.normalized()
		var drop := 0.0
		if car.tuning != null:
			drop = CarHull.floor_height(car.tuning)
		return Plane(up, up.dot(xf.origin) - drop)
	n = n.normalized()
	c /= k
	# The contacts are from the last physics tick; keep their height under the
	# drawn car.
	var h := n.dot(car.global_position - c)
	return Plane(n, n.dot(xf.origin) - h)


## A point's place on the screen (UV, y down) and its clip w, for a camera's
## projection and view (world to camera).
static func project(proj: Projection, view: Transform3D, p: Vector3) -> Vector3:
	var clip := _mul(proj, view * p, 1.0)
	if clip.w <= 0.0001:
		return Vector3(0.0, 0.0, clip.w)
	return Vector3(clip.x / clip.w * 0.5 + 0.5, 0.5 - clip.y / clip.w * 0.5, clip.w)


## The car's mask on the screen: its box's screen rectangle grown by CAR_MARGIN,
## as UV centre and half size (the shader rounds it into a superellipse);
## NO_CAR when part of the box is behind the camera.
static func car_mask(proj: Projection, view: Transform3D, car_xf: Transform3D, box: AABB) -> Vector4:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for i in 8:
		var s := project(proj, view, car_xf * box.get_endpoint(i))
		if s.z <= 0.0001:
			return NO_CAR
		lo = lo.min(Vector2(s.x, s.y))
		hi = hi.max(Vector2(s.x, s.y))
	return Vector4((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, (hi.x - lo.x) * 0.5 * CAR_MARGIN, (hi.y - lo.y) * 0.5 * CAR_MARGIN)


## The car's box in its own frame, from its collision shape.
static func car_box(car: Car) -> AABB:
	for n in car.get_children():
		var cs := n as CollisionShape3D
		if cs != null and cs.shape != null:
			var mesh := cs.shape.get_debug_mesh()
			if mesh != null:
				return cs.transform * mesh.get_aabb()
	return AABB(Vector3(-1.0, 0.0, -2.3), Vector3(2.0, 1.3, 4.6))


## The matrix taking a point in the current camera's space to the last frame's
## clip space: prev_proj * prev_view * inverse(cur_view).
static func reprojection(prev_proj: Projection, prev_view: Transform3D, cur_view: Transform3D) -> Projection:
	return prev_proj * Projection(prev_view * cur_view.affine_inverse())


## How far the pixel at `uv` moved on the screen since the last frame, in UV:
## the shader's motion(), here for the test.
static func screen_motion(uv: Vector2, inv_proj: Projection, reproject: Projection, plane: Plane, far := FAR) -> Vector2:
	var ndc := Vector2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0)
	var r := _mul(inv_proj, Vector3(ndc.x, ndc.y, 0.0), 1.0)
	var dir := Vector3(r.x, r.y, r.z) / r.w
	var p := Vector4(dir.x, dir.y, dir.z, 0.0)
	var denom := plane.normal.dot(dir)
	if absf(denom) > 0.00001:
		var t := plane.d / denom
		if t > 0.0 and t * dir.length() < far:
			p = Vector4(dir.x * t, dir.y * t, dir.z * t, 1.0)
	var prev := reproject * p
	if prev.w <= 0.00001:
		return Vector2.ZERO
	return (ndc - Vector2(prev.x, prev.y) / prev.w) * Vector2(0.5, -0.5)


static func _mul(m: Projection, v: Vector3, w: float) -> Vector4:
	return m * Vector4(v.x, v.y, v.z, w)


## Sets the post pass's blur uniforms for this frame. `on` is false where there
## is no blur (paused, rewinding, the menu, the overhead view, a guard level or
## the setting): the blur is then zero and the history starts over. `target` is
## the car the camera follows, `mode` the ChaseCamera mode.
func update(material: ShaderMaterial, camera: Camera3D, delta: float, on: bool, target: Car, mode: int, day: bool, touch: bool) -> void:
	var view := camera.global_transform.affine_inverse()
	var proj := camera.get_camera_projection()
	var scale := 0.0
	if on and target != null and is_instance_valid(target):
		var car_xf := target.get_global_transform_interpolated()
		var rel := car_xf.affine_inverse() * camera.global_transform
		var speed := target.linear_velocity.length()
		if not _has_prev or is_cut(_prev_cam, camera.global_transform, _prev_rel, rel, speed, delta):
			_fade = 0.0
		else:
			_fade = minf(_fade + delta / FADE_IN, 1.0)
		_prev_rel = rel
		scale = shutter(delta) * strength(speed) * smoothstep(0.0, 1.0, _fade) * (1.0 if day else night())
		if scale > 0.0:
			var plane := view * ground_plane(target)
			material.set_shader_parameter("blur_inv_proj", proj.inverse())
			material.set_shader_parameter("blur_reproject", reprojection(_prev_proj, _prev_view, view))
			material.set_shader_parameter("blur_plane", Vector4(plane.normal.x, plane.normal.y, plane.normal.z, plane.d))
			var mask := NO_CAR
			var floor_y: float = FLOOR.get(mode, NO_FLOOR)
			if floor_y >= NO_FLOOR:
				var id := target.get_instance_id()
				if not _boxes.has(id):
					_boxes[id] = car_box(target)
				mask = car_mask(proj, view, car_xf, _boxes[id])
			material.set_shader_parameter("blur_car", mask)
			material.set_shader_parameter("blur_floor", floor_y)
			material.set_shader_parameter("blur_taps", taps(touch))
			material.set_shader_parameter("blur_max", max_length(touch))
		_has_prev = true
	else:
		_has_prev = false
		_fade = 0.0
	material.set_shader_parameter("blur_scale", scale)
	_prev_view = view
	_prev_proj = proj
	_prev_cam = camera.global_transform
