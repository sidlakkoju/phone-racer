extends SceneTree

## BoundsGuard brings the car back from past every kind of natural boundary, in every mode,
## and leaves it alone everywhere else. bounds_drawn_test does the same on a drawn track.
## PHONE_RACER_PORT=0 godot --headless --fixed-fps 120 --path game --script res://tests/bounds_test.gd

const DT := 1.0 / 120.0
const BIOMES := ["coast", "sea cliff", "mountain", "forest", "lake", "canyon"]

var drive: DriveScene
var car: Car
var guard: BoundsGuard
var land: NativeFrontier
var returns := 0
var failures := 0
## The pose the car came back in, before it moved.
var back := Transform3D()
var camera_cut_black := true
## A place on the edge of the land in each biome, and the way out there.
var edges: Array[Vector3] = []
var ways: Array[Vector3] = []


func _initialize() -> void:
	OS.set_environment("PHONE_RACER_NO_SAVE", "1")
	setup()
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	root.add_child(drive)
	_run.call_deferred()


func setup() -> void:
	pass


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL ", what)


func _wait(ticks: int) -> void:
	for i in ticks:
		await physics_frame


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _run() -> void:
	car = drive.car
	guard = drive.guard
	land = drive.track.frontier.native
	guard.returned.connect(func() -> void:
		returns += 1
		back = car.global_transform
		camera_cut_black = camera_cut_black and guard._black >= 1.0
		# A race rescue happens a tick before it is seen.
		_check(car.linear_velocity.length() < 0.2, "at rest when it comes back"))
	drive.race.settings.car = float(CarCatalog.index_of("roadster"))
	drive.race.settings.opponents = 3
	await _wait(5)
	_find_edges()
	for part: Callable in [_nothing_invisible, _inside, _over_each_edge, _drive_at_each_edge, _sunk, _stuck, _roads, _fades, _modes, _race]:
		var t := Time.get_ticks_msec()
		var f := failures
		await part.call()
		print("%s %s, %.1f s" % ["ok  " if failures == f else "BAD ", part.get_method(), (Time.get_ticks_msec() - t) / 1000.0])
	_check(camera_cut_black, "every cut was behind black")
	print("RESULT %d failures" % failures)
	quit(1 if failures else 0)


func _past(p: Vector3) -> float:
	return land.distance(p.x, p.z) - land.edge_at(p.x, p.z)


func _out_from(p: Vector3) -> Vector3:
	var e := 4.0
	return Vector3(land.distance(p.x + e, p.z) - land.distance(p.x - e, p.z), 0, land.distance(p.x, p.z + e) - land.distance(p.x, p.z - e)).normalized()


func _find_edges() -> void:
	var best := PackedFloat32Array([0, 0, 0, 0, 0, 0])
	edges.resize(6)
	ways.resize(6)
	var b := drive.track.bounds.grow(RaceTrack.TERRAIN_MARGIN).merge(Playground.RUNWAY_RECT).grow(450)
	for x in range(int(b.position.x), int(b.end.x), 24):
		for z in range(int(b.position.y), int(b.end.y), 24):
			var p := Vector3(x, 0, z)
			if absf(_past(p)) > 16.0:
				continue
			var share := land.biomes(x, z)
			for k in 6:
				if share[k] > best[k]:
					best[k] = share[k]
					edges[k] = p
	for k in 6:
		_check(best[k] > 0.7, "found an edge in the %s (%.2f)" % [BIOMES[k], best[k]])
		ways[k] = _out_from(edges[k])
		edges[k] -= ways[k] * _past(edges[k])


func _put(p: Vector3, velocity := Vector3.ZERO) -> void:
	var to := Vector3(velocity.x, 0, velocity.z)
	car.reset_to(Transform3D(Basis.looking_at(to if to.length() > 0.1 else Vector3.FORWARD), p))
	car.linear_velocity = velocity


func _until_back(what: String, seconds := 3.0) -> bool:
	var before := returns
	for i in int(seconds / DT):
		await physics_frame
		if returns > before:
			return true
	_check(false, "%s: brought back within %.1f s, at %v" % [what, seconds, car.global_position])
	return false


func _road_ok(what: String, racing := false) -> void:
	var p := back.origin
	var facing := -back.basis.z
	_check(land.distance(p.x, p.z) < 0.0, "%s: back inside, at %v" % [what, p])
	var i := drive.track.nearest(p, -1)
	var on_road := absf(drive.track.lateral_offset(p, i)) < 6.5 and absf(p.y - 0.7 - drive.track.points[i].y) < 0.6
	var middle := drive.track.bounds.get_center()
	var inward := Vector3(middle.x, 0, middle.y) - p
	if Playground.contains(p):
		on_road = absf(p.y - 0.7) < 0.05
		inward = Playground.CENTER - p
	_check(on_road, "%s: back on a road, at %v" % [what, p])
	if racing:
		_check(facing.dot(drive.track.tangents[i]) > 0.95, "%s: faces the racing direction" % what)
	else:
		_check(facing.dot(inward) > 0.0, "%s: faces inward at %v" % [what, p])
	_check(not _blocked(back), "%s: nothing in the way at %v" % [what, p])
	for other in drive.playground.lineup:
		_check(other.global_position.distance_to(p) > 5.0, "%s: clear of the parked cars" % what)


func _blocked(pose: Transform3D) -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = BoxShape3D.new()
	(q.shape as BoxShape3D).size = Vector3(2.4, 1.0, 5.2)
	q.transform = pose.translated(Vector3.UP * 0.3)
	q.collision_mask = Car.WALL_LAYER | Car.CAR_LAYER
	q.exclude = [car.get_rid()]
	return not car.get_world_3d().direct_space_state.intersect_shape(q).is_empty()


## The places a car belongs, its jumps and flights included, are left alone.
func _inside() -> void:
	drive.goto("track")
	var before := returns
	var track := drive.track
	for i in range(0, track.points.size(), 3):
		for h: float in [0.35, 60.0]:
			car.reset_to(Transform3D(Basis(), track.points[i] + Vector3.UP * h))
			_check(guard._grace() == INF and not guard.outside(), "road point %d is inside" % i)
	for x in range(-3200, 3201, 400):
		_put(Vector3(x, 0.4, -690))
		_check(guard._grace() == INF and not guard.outside(), "the runway is inside at %d" % x)
	for x in range(-180, 181, 60):
		for z in range(-630, -269, 60):
			_put(Vector3(x, 0.4, z))
			_check(guard._grace() == INF and not guard.outside(), "the lot is inside at %d, %d" % [x, z])
	# High over the circuit, and a long jump along the runway.
	_put(track.points[0] + Vector3.UP * 400.0, Vector3(10, 5, 0))
	await _wait(200)
	_put(Vector3(-500, 1, -690), Vector3(60, 14, 0))
	await _wait(420)
	# Up to the edge and over it for a moment, coming straight back.
	for k in 6:
		_put(edges[k] + ways[k] * 12.0 + Vector3.UP * 130.0, -ways[k] * 40.0)
		await _wait(90)
		_put(edges[k] - ways[k] * 12.0 + Vector3.UP * 130.0, -ways[k] * 20.0)
		await _wait(60)
	drive.goto("playground")
	_key(KEY_J, true)
	await _wait(300)
	_key(KEY_J, false)
	_check(car.global_position.y > 8.0, "flying inside, at %.1f m" % car.global_position.y)
	await _wait(500)
	_check(returns == before and not guard.busy(), "nothing inside brings the car back (%d)" % (returns - before))


## Flown over the edge, still climbing away at 40 m/s with Fly and Boost held.
func _over_each_edge() -> void:
	drive.goto("track")
	for k in 6:
		var what: String = "over the %s" % BIOMES[k]
		_put(edges[k] - ways[k] * 10.0 + Vector3.UP * 100.0, ways[k] * 40.0 + Vector3.UP * 4.0)
		await physics_frame
		_key(KEY_J, true)
		_key(KEY_SPACE, true)
		var before := returns
		var most := 0.0
		for i in 480:
			await physics_frame
			if returns > before:
				break
			most = maxf(most, _past(car.global_position))
		_check(returns == before + 1, "%s: brought back" % what)
		_check(most > 5.0 and most < 230.0, "%s: got %.0f m past the edge" % [what, most])
		_road_ok(what)
		# Buttons still held must not launch it again.
		await _wait(120)
		_check(not car._core.jet_active() and car.fuel_percent() == 100, "%s: held buttons don't relaunch it" % what)
		_check(car.wheels.all(func(w: Car.Wheel) -> bool: return w.grounded) and car.global_basis.y.y > 0.9, "%s: settled on its wheels" % what)
		_check(not guard.busy() and not guard._cover.visible, "%s: the picture is back" % what)
		_key(KEY_SPACE, false)
		_key(KEY_J, false)
		await _wait(2)
		if k == 0:
			_key(KEY_J, true)
			await _wait(20)
			_check(car.pilot_mode() != 0, "a new press flies")
			_key(KEY_J, false)
			await _wait(2)


## Flat out at 60 m/s at the edge of every biome, from several sides. The land itself has
## to stop the car, or the water has to take it.
func _drive_at_each_edge() -> void:
	drive.goto("track")
	_key(KEY_W, true)
	for k in 6:
		var side := ways[k].cross(Vector3.UP)
		for along: float in [0.0, -45.0, 45.0]:
			var from := edges[k] + side * along
			while land.distance(from.x, from.z) > 5.0:
				from -= _out_from(from) * 4.0
			var way := (edges[k] + side * along - from).normalized()
			_put(from + Vector3.UP * (land.height(from.x, from.z) + 0.5), way * 60.0)
			var most := -INF
			var high := 0.0
			var before := returns
			var wheels_down := 0
			for i in 960:
				await physics_frame
				if returns > before:
					break
				var p := car.global_position
				if car.afloat <= 0.0:
					high = maxf(high, p.y)
					if _past(p) > most and car.wheels.any(func(w: Car.Wheel) -> bool: return w.grounded):
						most = _past(p)
					wheels_down += int(_past(p) > BoundsGuard.PAST_EDGE and car.wheels.all(func(w: Car.Wheel) -> bool: return w.grounded))
			_check(wheels_down < 60, "the %s stops a car at 60 m/s: %d ticks driving %.1f m past, at %v" % [BIOMES[k], wheels_down, most, car.global_position])
			_check(returns > before or car.linear_velocity.length() < 30.0, "the %s: still going at %.1f m/s" % [BIOMES[k], car.linear_velocity.length()])
			print("     %s%+.0f from %v: wheels %.1f m from the edge, up to %.0f m high, %s" % [BIOMES[k], along, from.round(), -most, high,
				"brought back" if returns > before else "at %v, %.1f m/s, up %.2f, afloat %.1f" % [car.global_position.round(), car.linear_velocity.length(), car.global_basis.y.y, car.afloat]])
	_key(KEY_W, false)


## Everything solid beyond the flat is something drawn: the ground, or a rock on it.
func _nothing_invisible() -> void:
	var space := car.get_world_3d().direct_space_state
	await physics_frame
	for body: Node in drive.track.frontier.find_children("*", "CollisionObject3D", true, false):
		_check(String(body.name).begins_with("FrontierGround") or String(body.name).begins_with("FrontierRocks"), "%s is ground or rock" % body.name)
	var rays := 0
	for k in 6:
		for along in range(-200, 201, 20):
			var at := edges[k] + ways[k].cross(Vector3.UP) * along
			for up: float in [1.5, 6.0, 25.0, 60.0]:
				var a := at - ways[k] * 90.0
				var b := at + ways[k] * 120.0
				a.y = maxf(land.height(at.x, at.z), NativeFrontier.water_level()) + up
				b.y = a.y
				if a.y < land.height(a.x, a.z) + 1.0:
					continue
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 0xffffffff, [car.get_rid()]))
				rays += 1
				if hit.is_empty() or String(hit.collider.name).begins_with("FrontierRocks"):
					continue
				var h: Vector3 = hit.position
				# The mesh cuts corners the exact height doesn't, on faces this steep by a cell.
				var near := INF
				for e: Vector3 in [Vector3.ZERO, ways[k] * 6.0, ways[k] * -6.0]:
					near = minf(near, h.y - land.height(h.x + e.x, h.z + e.z))
				_check(near < 1.0, "the %s: hit %s in the open air at %v, %.1f m up" % [BIOMES[k], hit.collider.name, h, near])
	_check(rays > 250, "looked along %d rays" % rays)


## On its roof, or going nowhere with the pedal down, a car comes back by itself.
func _stuck() -> void:
	drive.goto("track")
	var p := edges[2] - ways[2] * 45.0
	p.y = land.height(p.x, p.z) + 0.9
	var before := returns
	_put(p)
	await _wait(600)
	_check(returns == before, "a car parked out there is left alone")
	car.reset_to(Transform3D(Basis(Vector3.FORWARD, PI), p + Vector3.UP * 0.6))
	_check(guard._grace() == BoundsGuard.GRACE_STUCK, "on its roof it counts as stuck")
	# The Roadster's fans may push it along or right it first.
	before = returns
	var ok := false
	for i in 2160:
		await physics_frame
		ok = returns > before or (car.global_basis.y.y > 0.9 and car.wheels.all(func(w: Car.Wheel) -> bool: return w.grounded))
		if ok:
			break
	_check(ok, "on its roof: back on its wheels, at %v" % car.global_position)
	await _wait(60)
	var up := edges[2] - ways[2] * 6.0
	while _past(up) > -4.0:
		up -= ways[2]
	_put(Vector3(up.x, land.height(up.x, up.z) + 0.7, up.z), ways[2] * 1.0)
	_key(KEY_W, true)
	if await _until_back("pushing at a rock face", 12.0):
		_road_ok("from a rock face")
	_key(KEY_W, false)
	await _wait(60)


func _sunk() -> void:
	drive.goto("track")
	for k in [0, 1, 4]:
		var p := edges[k]
		while land.height(p.x, p.z) > -19.0:
			p += ways[k] * 4.0
		_put(Vector3(p.x, -14.0, p.z))
		if await _until_back("in the water off the %s" % BIOMES[k]):
			_road_ok("from the water off the %s" % BIOMES[k])
		await _wait(60)
		# Dropped on the water it floats for a while before the picture fades.
		var before := returns
		_put(Vector3(p.x, -8.5, p.z), ways[k] * 8.0)
		await _wait(300)
		_check(returns == before and car.afloat > 0.2 and car.global_position.y > -11.0, "afloat off the %s: %.2f at %.1f m" % [BIOMES[k], car.afloat, car.global_position.y])
		if await _until_back("afloat off the %s" % BIOMES[k], 9.0):
			_road_ok("from afloat off the %s" % BIOMES[k])
		await _wait(60)
	var gorge := edges[5]
	while land.height(gorge.x, gorge.z) > -12.0:
		gorge -= ways[5] * 3.0
	_put(Vector3(gorge.x, land.height(gorge.x, gorge.z) + 1.0, gorge.z))
	if await _until_back("in the gorge"):
		_road_ok("from the gorge")
	await _wait(60)
	for p: Vector3 in [drive.track.points[40] + Vector3.DOWN * 6.0, Vector3(0, -6, -450), Vector3(1000, -6, -690)]:
		_put(p)
		if await _until_back("under the ground", 1.5):
			_road_ok("from under the ground at %v" % p)
		await _wait(60)
	for bad: Array in [[Vector3(1e7, 5, 0), Vector3.ZERO], [Vector3(0, 9000, 0), Vector3.ZERO], [Vector3(0, 5, 0), Vector3(1e6, 0, 0)], [Vector3(0, 5, 0), Vector3(NAN, 0, 0)], [Vector3(NAN, 5, 0), Vector3.ZERO]]:
		var at := drive.track.points[100] + Vector3.UP * 0.6
		_put(at)
		await _wait(5)
		car.linear_velocity = bad[1]
		car.global_position = bad[0] if bad[0] != Vector3(0, 5, 0) else at
		if await _until_back("a position of %v, velocity %v" % bad, 1.5):
			_road_ok("from %v" % bad[0])
		await _wait(60)
		_check(car.global_transform.is_finite() and car.wheels.all(func(w: Car.Wheel) -> bool: return w.grounded), "drives on after %v, %v" % bad)


## Poses for places all round the world, against the real colliders.
func _roads() -> void:
	var b := drive.track.bounds.grow(RaceTrack.TERRAIN_MARGIN).merge(Playground.RUNWAY_RECT).grow(300)
	for k in 160:
		var u := k / 160.0 * TAU
		var p := Vector3(b.get_center().x + cos(u) * b.size.x * 0.5, 20.0, b.get_center().y + sin(u) * b.size.y * 0.5)
		back = BoundsGuard.road_pose(drive.track, p)
		_road_ok("a road for %v" % p)
		back = BoundsGuard.road_pose(drive.track, p, true)
		_road_ok("a racing road for %v" % p, true)
	for p: Vector3 in drive.playground.pieces.map(func(n: Node3D) -> Vector3: return n.global_position) + [drive.playground.lineup[0].global_position]:
		back = BoundsGuard.road_pose(drive.track, p)
		_road_ok("a road for the piece at %v" % p)
	var beside := BoundsGuard.road_pose(drive.track, drive.track.points[0], true)
	_check(range(8, 40).any(func(m: int) -> bool: return _blocked(beside.translated_local(Vector3(m, 0, 0)))), "a barrier beside the road would show")
	# Another car is standing there already.
	var spot := BoundsGuard.road_pose(drive.track, edges[4]).origin
	_put(spot)
	var other := BoundsGuard.road_pose(drive.track, edges[4], false, [car]).origin
	_check(other.distance_to(spot) >= 6.0 and other.distance_to(spot) < 20.0, "makes room for another car")
	await physics_frame


## Puts the car out over the mountains and waits until the fade is under way.
func _leave() -> void:
	_put(edges[2] + ways[2] * 20.0 + Vector3.UP * 110.0, ways[2] * 5.0)
	for i in 240:
		await physics_frame
		if guard._state == BoundsGuard.CLOSING and guard._black > 0.4:
			return
	_check(false, "the fade starts")


func _fades() -> void:
	drive.goto("track")
	await _wait(60)
	# Pause: the picture comes back, and one return follows once it runs again.
	var before := returns
	await _leave()
	drive.time.pause()
	await _wait(80)
	_check(not guard._cover.visible and returns == before, "a pause clears the picture")
	drive.time.resume()
	await _until_back("after a pause")
	await _wait(200)
	_check(returns == before + 1 and not guard.busy(), "once after a pause")
	# Pause with the car back and the picture still dark.
	await _leave()
	await _until_back("before a pause")
	drive.time.pause()
	await _wait(80)
	_check(not guard._cover.visible, "a pause on black clears the picture")
	drive.time.resume()
	await _wait(200)
	_check(returns == before + 2, "still once")

	# Rewind from mid fade to before it left, then drive on.
	drive.goto("track")
	await _wait(120)
	before = returns
	await _leave()
	drive.time.hold_rewind = true
	await _wait(400)
	drive.time.hold_rewind = false
	await _wait(5)
	_check(drive.time.frozen and not guard._cover.visible and not guard.outside(), "a rewind ends in a clear picture, inside")
	drive.time.resume()
	await _wait(240)
	_check(returns == before and not guard.busy(), "nothing to bring back after a rewind")

	# Reset pressed during the fade, while black and while it clears.
	await _leave()
	for i in 200:
		drive._reset_car()
		await physics_frame
	_check(returns == before + 1 and not guard.busy(), "R during a fade returns the car once (%d)" % (returns - before))

	# Going somewhere else mid fade.
	await _leave()
	drive.goto("runway")
	var start := car.global_position
	await _wait(240)
	_check(returns == before + 1 and not guard.busy() and car.global_position.distance_to(start) < 3.0, "goto during a fade wins")

	# Reset outside, on the mountain.
	drive.goto("track")
	var p := edges[2] - ways[2] * 40.0
	_put(Vector3(p.x, land.height(p.x, p.z) + 0.7, p.z))
	await _wait(30)
	_check(not guard.busy(), "standing inside the edge is allowed")
	drive._reset_car()
	if await _until_back("R on the mountain", 1.0):
		_road_ok("R on the mountain")
	await _wait(120)

	# The menu.
	before = returns
	await _leave()
	drive.menu.open("car")
	await _wait(3)
	_check(not guard._cover.visible and not guard.busy(), "the menu has a clear picture")
	await _wait(240)
	_check(returns == before and car.global_position.distance_to(DriveScene.PARK_SPAWN.origin) < 1.0, "nothing happens in the menu")
	drive.goto("track")
	await _wait(60)
	_check(not guard.busy() and car.visible, "and driving starts clear")


func _modes() -> void:
	# A solo hot lap keeps to the circuit and its direction, and drops the lap.
	drive.goto("solo")
	await _wait(5)
	drive._lap_start = 0.0
	_put(edges[0] + ways[0] * 20.0 + Vector3.UP * 120.0)
	await _until_back("on a hot lap")
	_road_ok("on a hot lap", true)
	await _wait(3)
	_check(drive._lap_start < 0.0 and drive.solo_hot_lap and not Playground.contains(back.origin), "the hot lap starts over")
	# Off the end of the runway.
	for side: float in [-1.0, 1.0]:
		drive.goto("runway")
		_put(Vector3(side * 3900.0, 120, -690), Vector3(side * 40.0, 0, 0))
		await _until_back("off the runway")
		_road_ok("off the runway")
		_check(absf(back.origin.z + 690.0) < 1.0 and -back.basis.z.x * side < -0.99, "back along the runway")
		_check(drive.run_top < 1.0, "the top speed run starts over")
	# The AI's hot lap leaves the player's car parked.
	var before := returns
	drive.goto("hotlap")
	car.global_position = edges[2] + ways[2] * 30.0 + Vector3.UP * 100.0
	await _wait(240)
	_check(returns == before and not guard.busy(), "a parked car is left alone")


func _race() -> void:
	drive.goto("race")
	for i in 900:
		await physics_frame
		if drive.race.racing:
			break
	await _wait(120)
	var player := drive.race.player
	var before := returns
	var resets := player.resets
	_put(edges[2] + ways[2] * 20.0 + Vector3.UP * 110.0, ways[2] * 20.0)
	await _until_back("in a race", 8.0)
	_road_ok("in a race", true)
	_check(player.resets == resets + 1, "one rescue in a race (%d)" % (player.resets - resets))
	await _wait(200)
	_check(returns == before + 1 and not guard.busy() and player.resets == resets + 1, "and only one")
	# Watching someone else: the car comes back without a fade over their view.
	drive.watch(1)
	_check(drive.watched != null, "watching another car")
	_put(edges[3] + ways[3] * 20.0 + Vector3.UP * 110.0, ways[3] * 5.0)
	var faded := false
	for i in 1000:
		await physics_frame
		faded = faded or guard._cover.visible
		if returns > before + 1:
			break
	_check(returns == before + 2 and not faded, "no fade over another car's view")
	drive.watch_own()
	# An opponent comes back by its own rescue.
	var ai := drive.race.competitors.filter(func(c: Competitor) -> bool: return not c.is_player)[0] as Competitor
	resets = ai.resets
	var p := edges[2] + ways[2] * 12.0
	ai.car.reset_to(Transform3D(Basis(), Vector3(p.x, land.height(p.x, p.z) + 1.0, p.z)))
	for i in 1200:
		await physics_frame
		if ai.resets > resets:
			break
	var at := ai.car.global_position
	_check(ai.resets > resets and land.distance(at.x, at.z) < 0.0, "an opponent outside is rescued")
	drive.goto("track")
	await _wait(10)
	_check(not guard.busy(), "leaving the race is clear")
