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
## turn alone. The cars aren't road, so they are masked out: the followed car by
## its screen box in the chase views and the bottom of the screen in the hood
## view (the cockpit view doesn't blur), and the nearest other cars by their
## screen boxes. The HUD is drawn above View3D, so it stays sharp.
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
## The camera moving further in a frame than the car's speed explains, plus this
## many metres, is a cut (a reset, a rewind) even without ChaseCamera.snap. A long
## frame isn't: the camera only moved as far as the car did.
const CUT_JUMP := 1.0
## Seconds the blur takes to come back after a cut.
const FADE_IN := 0.25
## Meters the car's box is grown by for its mask.
const BOX_MARGIN := 0.08
## How far a pixel's ray runs inside a car's box before the mask is full, in
## meters: the mask's soft edge (web_post.gdshader's car_mask).
const MASK_SOFT := 0.3
## Meters past the collision shape a car's bodywork may reach and still count
## in its mask (rear wings, mirrors); anything further, like light cones, doesn't.
const BODY_REACH := 0.6
## How many cars' boxes the shader masks (web_post.gdshader's blur_cars): the
## followed car and the nearest others on the screen.
const MAX_CARS := 6
## The hood's front edge as seen from the hood view, per car: the tangent of its
## angle below the camera's axis (measured on the screen: 0.736, 0.716 and 0.743
## of the height at the standing lens of 68 degrees). Each frame projects it
## through the camera's lens, which widens with speed, and nothing below it,
## less HOOD_MARGIN, blurs. A car not listed gets the highest edge.
const HOOD_EDGE := {"roadster": -0.318, "classic": -0.291, "gt3rs": -0.328}
const HOOD_EDGE_DEFAULT := -0.29
## How far above the hood's edge the mask is full, in UV: taps above the edge
## don't reach the bodywork.
const HOOD_MARGIN := 0.012
## No car mask, no floor mask.
const NO_CAR := Vector4(0.5, 0.5, 0.0, 0.0)
const NO_FLOOR := 2.0

static var _forced := "?"
static var _reduced := -1
static var _night := -1.0

var _prev_view := Transform3D()
var _prev_proj := Projection()
var _prev_cam := Transform3D()
var _prev_cuts := 0
var _prev_back := false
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
## below 0 not chosen yet (on for desktop without reduced motion).
## ?GFX_BLUR overrides it.
static func wanted(setting: float, reduced := false) -> bool:
	var f := forced()
	if f != "":
		return f == "1"
	if setting < 0.0:
		return not reduced and not WebPage.touch()
	return setting > 0.5


## True when the web build draws blur now (before the per-frame gates below).
static func active(setting: float) -> bool:
	return built() and wanted(setting, reduced_motion()) and Graphics.guard_blur


## The blur's strength at a speed in m/s.
static func strength(speed: float) -> float:
	return smoothstep(FROM_KMH / 3.6, FULL_KMH / 3.6, speed)


## The factor on one frame's screen motion that gives SHUTTER's worth of it.
## A long frame's motion is longer, so the blur stays the same length.
static func shutter(delta: float) -> float:
	return SHUTTER / maxf(delta, 0.004)


static func taps(touch: bool) -> int:
	return TAPS_TOUCH if touch else TAPS


static func max_length(touch: bool) -> float:
	return MAX_LENGTH_TOUCH if touch else MAX_LENGTH


## Whether a ChaseCamera view blurs. The cockpit doesn't: its pillars and mirror
## move with the camera, but the ground's plane behind them would smear them,
## and each car's cabin is shaped differently. The road it shows is near the
## horizon, where the blur would be small anyway. The overhead view looks down
## from far above. Looking around from the hood or the bumper, or looking back,
## turns the car's own bodywork into view where no mask is.
static func view_blurs(mode: int, looking := false, looking_back := false) -> bool:
	if mode == ChaseCamera.COCKPIT or mode == ChaseCamera.OVERHEAD or looking_back:
		return false
	return not (looking and (mode == ChaseCamera.HOOD or mode == ChaseCamera.BUMPER))


## True when the camera's move from `prev` to `cur` in `delta` seconds is a cut:
## `signalled` when the camera says so (ChaseCamera.snap, a blend between views,
## looking back or forward again), or a jump further than the car, at `speed`,
## went. A long frame isn't one: the camera moved as far as the car did.
static func is_cut(prev: Transform3D, cur: Transform3D, speed: float, delta: float, signalled: bool) -> bool:
	if signalled:
		return true
	return prev.origin.distance_to(cur.origin) > speed * maxf(delta, 0.001) * 1.5 + CUT_JUMP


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


## The bounds of the car's box on the screen, as UV centre and half size: the
## shader's quick test before it tests each pixel's ray against the box itself.
## A box reaching behind the camera (a car alongside it) is cut at the near
## plane first. NO_CAR from inside the box, or when the box is off the screen.
static func car_mask(proj: Projection, view: Transform3D, car_xf: Transform3D, box: AABB) -> Vector4:
	var eye := car_xf.affine_inverse() * view.affine_inverse().origin
	if box.grow(0.05).has_point(eye):
		return NO_CAR
	var near := 0.05
	var corners: Array[Vector3] = []
	for i in 8:
		corners.append(view * (car_xf * box.get_endpoint(i)))
	var points: Array[Vector3] = []
	for i in 8:
		var a := corners[i]
		if a.z < -near:
			points.append(a)
		# The box's edges run between corners one bit apart; one end in front of
		# the near plane and one behind gives a point on it.
		for bit: int in [1, 2, 4]:
			if i & bit:
				continue
			var b := corners[i | bit]
			if (a.z < -near) != (b.z < -near):
				points.append(a.lerp(b, (-near - a.z) / (b.z - a.z)))
	if points.is_empty():
		return NO_CAR
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for v in points:
		var clip := _mul(proj, v, 1.0)
		var s := Vector2(clip.x / clip.w * 0.5 + 0.5, 0.5 - clip.y / clip.w * 0.5)
		lo = lo.min(s)
		hi = hi.max(s)
	if hi.x < 0.0 or hi.y < 0.0 or lo.x > 1.0 or lo.y > 1.0:
		return NO_CAR
	lo = lo.clamp(Vector2(-1.0, -1.0), Vector2(2.0, 2.0))
	hi = hi.clamp(Vector2(-1.0, -1.0), Vector2(2.0, 2.0))
	return Vector4((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, (hi.x - lo.x) * 0.51, (hi.y - lo.y) * 0.51)


## The map from the camera's space to the car's box, where the box is [-1, 1] on
## each axis, as the three rows the shader reads (blur_boxes).
static func box_space(view: Transform3D, car_xf: Transform3D, box: AABB) -> PackedVector4Array:
	var h := box.size * 0.5
	var to_box := Transform3D(Basis.from_scale(Vector3.ONE / h), -(box.position + h) / h)
	var m := to_box * car_xf.affine_inverse() * view.affine_inverse()
	var rows := PackedVector4Array()
	for r in 3:
		rows.append(Vector4(m.basis[0][r], m.basis[1][r], m.basis[2][r], m.origin[r]))
	return rows


## How far the unit ray `dir` from the eye runs inside a box, in meters; 0 or
## less misses it. `rows` from box_space(), from index `at`: the shader's chord().
static func chord(rows: PackedVector4Array, at: int, dir: Vector3) -> float:
	var lo := 0.0
	var hi := INF
	for r in 3:
		var row := rows[at + r]
		var o := row.w
		var d := row.x * dir.x + row.y * dir.y + row.z * dir.z
		if absf(d) < 0.000001:
			d = 0.000001 if d >= 0.0 else -0.000001
		var t0 := (-1.0 - o) / d
		var t1 := (1.0 - o) / d
		lo = maxf(lo, minf(t0, t1))
		hi = minf(hi, maxf(t0, t1))
	return hi - lo


## How much the pixel at `uv` is kept sharp by the cars' masks: the shader's
## car_mask() without the hood's floor.
static func masked(uv: Vector2, inv_proj: Projection, rects: PackedVector4Array, rows: PackedVector4Array) -> float:
	var m := 0.0
	for i in rects.size():
		var q := (uv - Vector2(rects[i].x, rects[i].y)).abs() - Vector2(rects[i].z, rects[i].w)
		if q.x < 0.0 and q.y < 0.0:
			var r := _mul(inv_proj, Vector3(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0), 1.0)
			var dir := (Vector3(r.x, r.y, r.z) / r.w).normalized()
			m = maxf(m, smoothstep(0.0, MASK_SOFT, chord(rows, i * 3, dir)))
	return m


## The top of the hood view's mask, in UV: the hood's edge for car `id` through
## the camera's projection, less HOOD_MARGIN.
static func hood_floor(proj: Projection, id: String) -> float:
	var clip := _mul(proj, Vector3(0.0, float(HOOD_EDGE.get(id, HOOD_EDGE_DEFAULT)), -1.0), 1.0)
	return 0.5 - clip.y / clip.w * 0.5 - HOOD_MARGIN


## The car's box in its own frame, from its collision shape.
static func car_box(car: Car) -> AABB:
	var box := AABB(Vector3(-1.0, 0.0, -2.3), Vector3(2.0, 1.3, 4.6))
	for n in car.get_children():
		var cs := n as CollisionShape3D
		if cs != null and cs.shape != null:
			var mesh := cs.shape.get_debug_mesh()
			if mesh != null:
				box = cs.transform * mesh.get_aabb()
				break
	# Bodywork past the collision shape (wings, mirrors), within BODY_REACH of it.
	var reach := box.grow(BODY_REACH)
	for m in car.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.visible and mi.mesh != null:
			var xf := Transform3D()
			var n: Node = mi
			while n != car and n is Node3D:
				xf = (n as Node3D).transform * xf
				n = n.get_parent()
			var b := xf * mi.get_aabb()
			if reach.encloses(b):
				box = box.merge(b)
	return box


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
## is no blur (paused, rewinding, the menu, a guard level or the setting): the
## blur is then zero and the history starts over. `chase` is the driving camera,
## `cars` every car on the track.
func update(material: ShaderMaterial, camera: Camera3D, delta: float, on: bool, chase: ChaseCamera, cars: Array, day: bool, touch: bool) -> void:
	var view := camera.global_transform.affine_inverse()
	var proj := camera.get_camera_projection()
	var scale := 0.0
	var target: Car = chase.target if chase != null else null
	if on and target != null and is_instance_valid(target) and view_blurs(chase.mode, chase.looking, chase.looking_back):
		var speed := target.linear_velocity.length()
		var signalled := chase.cuts != _prev_cuts or chase.blending() or chase.looking_back != _prev_back
		if not _has_prev or is_cut(_prev_cam, camera.global_transform, speed, delta, signalled):
			_fade = 0.0
		else:
			_fade = minf(_fade + delta / FADE_IN, 1.0)
		scale = shutter(delta) * strength(speed) * smoothstep(0.0, 1.0, _fade) * (1.0 if day else night())
		if scale > 0.0:
			var plane := view * ground_plane(target)
			material.set_shader_parameter("blur_inv_proj", proj.inverse())
			material.set_shader_parameter("blur_reproject", reprojection(_prev_proj, _prev_view, view))
			material.set_shader_parameter("blur_plane", Vector4(plane.normal.x, plane.normal.y, plane.normal.z, plane.d))
			var floor_y := NO_FLOOR
			if chase.mode == ChaseCamera.HOOD:
				floor_y = hood_floor(proj, target.definition.id if target.definition != null else "")
			var masks := _masks(proj, view, camera.global_position, cars, target, chase.mode)
			material.set_shader_parameter("blur_cars", padded(masks[0], MAX_CARS, NO_CAR))
			material.set_shader_parameter("blur_boxes", padded(masks[1], MAX_CARS * 3, Vector4()))
			material.set_shader_parameter("blur_car_count", masks[0].size())
			material.set_shader_parameter("blur_floor", floor_y)
			material.set_shader_parameter("blur_taps", taps(touch))
			material.set_shader_parameter("blur_max", max_length(touch))
		_has_prev = true
	else:
		_has_prev = false
		_fade = 0.0
	if chase != null:
		_prev_cuts = chase.cuts
		_prev_back = chase.looking_back
	material.set_shader_parameter("blur_scale", scale)
	_prev_view = view
	_prev_proj = proj
	_prev_cam = camera.global_transform


# The followed car's box in the chase views, then the nearest other cars' on
# the screen, up to MAX_CARS: [their screen bounds, their box_space() rows].
func _masks(proj: Projection, view: Transform3D, eye: Vector3, cars: Array, target: Car, mode: int) -> Array:
	var rects := PackedVector4Array()
	var rows := PackedVector4Array()
	var order: Array = []
	if mode in [ChaseCamera.DYNAMIC_CHASE, ChaseCamera.CHASE, ChaseCamera.FAR_CHASE]:
		order.append(target)
	var near: Array = []
	for c: Car in cars:
		if c != target and is_instance_valid(c) and c.visible:
			near.append([eye.distance_squared_to(c.global_position), c])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for entry: Array in near:
		order.append(entry[1])
	for car: Car in order:
		if rects.size() >= MAX_CARS:
			break
		var box := _box_of(car)
		var xf := car.get_global_transform_interpolated()
		var rect := car_mask(proj, view, xf, box)
		if rect.z > 0.0:
			rects.append(rect)
			rows.append_array(box_space(view, xf, box))
	return [rects, rows]


## `masks` padded to `size` with `fill`, for the shader's fixed arrays.
static func padded(masks: PackedVector4Array, size := MAX_CARS, fill := NO_CAR) -> PackedVector4Array:
	var out := masks.duplicate()
	while out.size() < size:
		out.append(fill)
	return out


# A car's box grown by BOX_MARGIN, cached per car and model (the menu swaps a
# car's model in place).
func _box_of(car: Car) -> AABB:
	var key := "%d|%s" % [car.get_instance_id(), car.definition.id if car.definition != null else ""]
	if not _boxes.has(key):
		if _boxes.size() > 64:
			_boxes.clear()
		_boxes[key] = car_box(car).grow(BOX_MARGIN)
	return _boxes[key]
