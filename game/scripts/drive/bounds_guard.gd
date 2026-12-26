class_name BoundsGuard
extends Node
## Watches one car. Nothing invisible holds it in: the land does. When it ends up where it
## can't drive on, afloat or sunk, down the gorge, up on the rocks, stuck or through the
## ground, the view fades to black, `respawn` puts the car back on the road and the view
## fades in again. Split screen can make one for each player.

enum { WATCH, CLOSING, RETURNING }

const FADE_OUT := 0.35
const FADE_IN := 0.45
## Metres past the edge of the land a car can drive that count as out, and that are too far
## for any grace. The ground is solid to 170 m.
const PAST_EDGE := 12.0
const FAR_PAST := 140.0
## The land closes nowhere nearer than this, as a frontier distance.
const EDGE_FROM := 40.0
## Seconds allowed: in the air past the edge, standing on the rocks there, afloat, under
## water or in the gorge, under the ground, and going nowhere.
const GRACE_OVER := 1.6
const GRACE_UP := 2.5
const GRACE_AFLOAT := 5.5
const GRACE_SUNK := 0.8
const GRACE_UNDER := 0.15
const GRACE_STUCK := 4.0
## Afloat: this much of the hull is wet and no wheel touches. Sunk: this deep, over the roof.
const AFLOAT := 0.3
const SUNK := 1.3
## How deep in the canyon there is no way back up.
const GORGE := -7.0
## Under the exact ground height by this much. The land's mesh is coarser than its height.
const UNDER := 3.0
const UNDER_LAND := 8.0
## Stuck, out in the country: on its side or roof, or slower than this (m/s) with a pedal down.
const CRAWL := 0.6
const TIPPED := 0.35
const LIMIT := Vector3(20000, 3000, 20000)
const TOP_SPEED := 1000.0
## A race rescue waits for a gap in the traffic. Show the picture again after this long.
const PATIENCE := 6.0
## Keep a respawned car this far from the others, and from the edge of the lot.
const CLEAR := 7.0
const LOT_INSET := 12.0
const SLIDE := 8.0

## The car is back on the road and the view is still black: snap the camera now.
signal returned

var car: Car
var track: RaceTrack
## Puts the car back on the road. It may take a while, as a race rescue does.
var respawn: Callable
## Whether the view the black covers follows the car. Unset means always.
var in_view: Callable

var _state := WATCH
var _out_for := 0.0
var _waited := 0.0
var _black := 0.0
var _cover: ColorRect
var _sane_pose := Transform3D()
## Buttons held since the car came back, which must be pressed again.
var _stale := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Before TimeControl saves the car and the race reads it.
	process_physics_priority = -31


## Where the black goes: a player's HUD, which it fills and lies under.
func cover(parent: Node) -> void:
	if _cover == null:
		_cover = ColorRect.new()
		_cover.name = "BoundsFade"
		_cover.color = Color.BLACK
		_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_cover.visible = false
		_cover.show_behind_parent = true
		parent.add_child(_cover)
	else:
		_cover.reparent(parent, false)
	parent.move_child(_cover, 0)
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Something else moved the car, or is about to: let go and fade back in.
func cancel() -> void:
	_state = WATCH
	_out_for = 0.0


## Fades out and returns the car, wherever it is.
func bring_back() -> void:
	if _state == WATCH:
		_state = CLOSING


## From the start of the fade out to the end of the fade in.
func busy() -> bool:
	return _state != WATCH or _black > 0.0


## Drops the buttons still held since the car came back from the ones held now.
func fresh_press(held: int) -> int:
	_stale &= held
	return held & ~_stale


## Whether the car is off the flat, drivable ground, or under it.
func outside() -> bool:
	if not _sane():
		return true
	var p := car.global_position
	if track.frontier != null and track.frontier.native.distance(p.x, p.z) > 0.0:
		return true
	return p.y < track.surface_height(p.x, p.z) - UNDER


func _sane() -> bool:
	var p := car.global_position
	return car.global_transform.is_finite() and car.linear_velocity.is_finite() and car.angular_velocity.is_finite() \
		and absf(p.x) < LIMIT.x and absf(p.y) < LIMIT.y and absf(p.z) < LIMIT.z \
		and car.linear_velocity.length_squared() < TOP_SPEED * TOP_SPEED


## Seconds the car may stay in a place like this one: forever where it belongs.
func _grace() -> float:
	var p := car.global_position
	var land: NativeFrontier = track.frontier.native if track.frontier != null else null
	var d := land.distance(p.x, p.z) if land != null else -1.0
	if d <= 0.0:
		return GRACE_UNDER if p.y < track.surface_height(p.x, p.z) - UNDER else INF
	if p.y < NativeFrontier.water_level() - SUNK:
		return GRACE_SUNK
	var touching := car.wheels.any(func(w: Car.Wheel) -> bool: return w.grounded)
	if car.afloat > AFLOAT and not touching:
		return GRACE_AFLOAT
	if p.y < GORGE and land.biomes(p.x, p.z)[Frontier.Biome.CANYON] > 0.5:
		return GRACE_SUNK
	if p.y < land.height(p.x, p.z) - UNDER_LAND:
		return GRACE_UNDER
	if d > EDGE_FROM:
		var past := d - land.edge_at(p.x, p.z)
		if past > FAR_PAST:
			return 0.0
		if past > PAST_EDGE and car.afloat <= 0.0:
			return GRACE_UP if touching else GRACE_OVER
	return GRACE_STUCK if _stuck() else INF


func _stuck() -> bool:
	if car.linear_velocity.length_squared() > CRAWL * CRAWL:
		return false
	return car.global_basis.y.y < TIPPED or (not car.hold and maxf(car.input_throttle, car.input_brake) > 0.4)


func _physics_process(delta: float) -> void:
	# Hidden while the menu is open or the AI drives a hot lap.
	if car == null or not car.visible:
		cancel()
		return
	if get_tree().paused:
		# Look again after the pause, or wherever a rewind ends.
		if _state == CLOSING:
			cancel()
		return
	if _sane():
		_sane_pose = car.global_transform
	else:
		# Nothing that reads the car this tick may see this.
		car.reset_to(_sane_pose)
		_black = 1.0
		bring_back()
	match _state:
		WATCH:
			var grace := _grace()
			# Bobbing off the bottom for a moment doesn't start the count again.
			_out_for = _out_for + delta if grace < INF else maxf(_out_for - delta * 4.0, 0.0)
			if _out_for > grace:
				_state = CLOSING
		CLOSING:
			if _black >= 1.0:
				_state = RETURNING
				_waited = 0.0
				respawn.call()
				_check_back(delta)
		RETURNING:
			_check_back(delta)


func _check_back(delta: float) -> void:
	_waited += delta
	if outside() and _waited < PATIENCE:
		return
	cancel()
	_stale = -1
	returned.emit()


func _process(delta: float) -> void:
	if car == null or not car.visible:
		_black = 0.0
	elif _state != WATCH and not get_tree().paused:
		_black = minf(_black + delta / FADE_OUT, 1.0)
	else:
		_black = maxf(_black - delta / FADE_IN, 0.0)
	if _cover != null:
		_cover.visible = _black > 0.0 and (not in_view.is_valid() or in_view.call())
		_cover.color.a = _black


## A place at rest on the road nearest `p`: the circuit's centreline, the runway or the
## lot's edge, facing inward. `racing` keeps to the circuit and its direction. `others` are
## cars to keep clear of.
static func road_pose(on: RaceTrack, p: Vector3, racing := false, others: Array = []) -> Transform3D:
	var i := _nearest_road(on, p, others)
	var spot := on.points[i]
	var facing := on.tangents[i]
	if racing:
		return _pose(spot, facing)
	var middle := on.bounds.get_center()
	if facing.dot(Vector3(middle.x, 0, middle.y) - spot) < 0.0:
		facing = -facing
	for strip: Array in [_runway_spot(p, others), _lot_spot(p, others)]:
		if _flat(strip[0], p) < _flat(spot, p):
			spot = strip[0]
			facing = strip[1]
	return _pose(spot, facing)


static func _pose(spot: Vector3, facing: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(facing, Vector3.UP), spot + Vector3.UP * 0.7)


## Leaves out bridges and tunnels, where a wall is close and two roads share the place.
static func _nearest_road(on: RaceTrack, p: Vector3, others: Array) -> int:
	var best := INF
	var found := 0
	var s := on.structures
	for i in on.points.size():
		var d := _flat(on.points[i], p)
		if d >= best or (s != null and (s.keep_clear[1][i] == 1 or s.keep_clear[-1][i] == 1 or s.flyover_blend[i] > 0.0)):
			continue
		if _clear(on.points[i], others):
			best = d
			found = i
	return found


## [place, facing] on the runway's centreline, back along it toward the middle.
static func _runway_spot(p: Vector3, others: Array) -> Array:
	var reach := Playground.RUNWAY_LENGTH * 0.5 - Playground.RUNWAY_START_IN
	var x := clampf(p.x - Playground.CENTER.x, -reach, reach)
	var inward := Vector3.LEFT if x > 0.0 else Vector3.RIGHT
	var spot := Playground.CENTER + Vector3(x, 0, Playground.RUNWAY_Z)
	while not _clear(spot, others):
		spot += inward * SLIDE
	return [spot, inward]


## [place, facing] just inside the edge of the lot, clear of its pieces and parked cars.
static func _lot_spot(p: Vector3, others: Array) -> Array:
	var half := Playground.PAD_SIZE * 0.5 - Vector2.ONE * LOT_INSET
	var at := (Vector2(p.x, p.z) - Playground.LOT).clamp(-half, half)
	var gap := half - at.abs()
	var side := Vector2(signf(at.x) if at.x != 0.0 else 1.0, 0) if gap.x < gap.y else Vector2(0, signf(at.y) if at.y != 0.0 else 1.0)
	at = Vector2(side.x * half.x, at.y) if side.x != 0.0 else Vector2(at.x, side.y * half.y)
	# Along the edge, toward its middle.
	var along := Vector2(-side.y, side.x).abs() * (-1.0 if at.dot(Vector2(-side.y, side.x).abs()) > 0.0 else 1.0)
	var spot := Playground.CENTER + Vector3(at.x, 0, at.y)
	while not _clear(spot, others):
		spot += Vector3(along.x, 0, along.y) * SLIDE
	return [spot, Vector3(-side.x, 0, -side.y)]


static func _clear(spot: Vector3, others: Array) -> bool:
	for c: Car in others:
		if c.global_position.distance_squared_to(spot) < CLEAR * CLEAR:
			return false
	return true


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
