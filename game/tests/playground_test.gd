extends SceneTree

# Drives the Roadster at the playground's ramp: the lot loads with every piece
# and its collision, the car starts on the run-up, climbs the curl on its fans
# until it is upside down near the top, and a reset puts it back on a surface.
# Then the parked cars stand in their row, and a top speed run starts on the
# runway and stays on it at full throttle.

const CLIMB := 15.0
const RAMP_TIME := 25.0
const RUN_TIME := 30.0
const RUN_SPEED := 70.0
const WALL_START_Z := 38.0
const WALL_HOLD := 2.5

var drive: DriveScene
var t := 0.0
var stage := 0
var mark := 0.0
var failed := false
var top := 0.0
var inverted_high := false
var wall_y := 0.0
var home: Array = []
var closest := INF


func _initialize() -> void:
	drive = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 0
	get_root().add_child(drive)


func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failed = true


# Check the actual rendered footprints, including the grass fringe in the
# pavement shaders. Overlap can flash in the flyover even with a slight lift.
func _check_ground(pg: Playground) -> void:
	var paving: Array[Rect2] = []
	for part in ["Runway", "Taxiway", "Pad"]:
		var piece := pg.get_node(part) as MeshInstance3D
		var box := piece.global_transform * piece.get_aabb()
		var rect := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
		_check(box.position.y == 0.0 and not paving.any(func(r: Rect2) -> bool: return r.intersects(rect)),
				"%s lies flush without overlapping other pavement" % part)
		paving.append(rect)
	# Triangles of the flat grass, by the squares they touch.
	const SQUARE := 128.0
	var near := {}
	var land := drive.track.frontier
	var meadow := land.get_node("Meadow") as MeshInstance3D
	var faces := meadow.mesh.get_faces()
	var level := true
	for i in range(0, faces.size(), 3):
		var tri := PackedVector2Array()
		var box := Rect2(Vector2(faces[i].x, faces[i].z), Vector2.ZERO)
		for k in 3:
			level = level and faces[i + k].y == 0.0
			tri.append(Vector2(faces[i + k].x, faces[i + k].z))
			box = box.expand(tri[k])
		for x in range(floori(box.position.x / SQUARE), floori(box.end.x / SQUARE) + 1):
			for z in range(floori(box.position.y / SQUARE), floori(box.end.y / SQUARE) + 1):
				near.get_or_add(Vector2i(x, z), []).append(tri)
	_check(level and meadow.global_position == Vector3.ZERO, "the meadow is level")
	# Drop points over the world: one layer of grass or pavement, and solid ground up to the walls.
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var bare := 0
	var twice := 0
	var hollow := 0
	var count := 0
	var space := drive.get_world_3d().direct_space_state
	for i in 12000:
		var p := Vector2(rng.randf_range(-3700, 3700), rng.randf_range(-1100, 1300))
		var d := land.native.distance(p.x, p.y)
		if d < -30.0:
			var layers := 0
			for rect in paving:
				layers += int(rect.has_point(p))
			for tri: PackedVector2Array in near.get(Vector2i((p / SQUARE).floor()), []):
				layers += int(Geometry2D.point_is_inside_triangle(p, tri[0], tri[1], tri[2]))
			bare += int(layers == 0)
			twice += int(layers > 1)
			count += 1
		if d < land.native.edge_at(p.x, p.y):
			var ray := PhysicsRayQueryParameters3D.create(Vector3(p.x, 300, p.y), Vector3(p.x, -100, p.y), Car.GROUND_LAYER)
			hollow += int(space.intersect_ray(ray).is_empty())
	_check(count > 800 and bare == 0, "grass or pavement covers all the flat ground (%d of %d bare)" % [bare, count])
	_check(twice == 0, "no grass under the pavement or under other grass (%d of %d)" % [twice, count])
	_check(hollow == 0, "the ground is solid up to the walls (%d holes)" % hollow)
	var lot := Playground.CENTER
	var runway := lot.z + Playground.RUNWAY_Z
	var taxiway := lot.x + Playground.TAXIWAY_X
	for p: Vector3 in [lot, Playground.spawn_transform().origin, Playground.runway_start().origin, Vector3(3270, 0, runway),
			Vector3(taxiway, 0, lot.z - 195.0)]:
		_check(_surface(p) == RaceTrack.Surface.ROAD, "tarmac at %s" % p)
	for p: Vector3 in [lot + Vector3(185, 0, 0), Vector3(0, 0, runway - 35.0), Vector3(3290, 0, runway), Vector3(taxiway + 15.0, 0, lot.z - 195.0),
			lot + Vector3(-600, 0, 0)]:
		_check(_surface(p) == RaceTrack.Surface.GRASS, "grass at %s" % p)


func _surface(p: Vector3) -> int:
	return drive.track.surface_kind(p, drive.track.nearest(p, -1))


func _next() -> void:
	stage += 1
	mark = t


func _physics_process(delta: float) -> bool:
	t += delta
	var car := drive.car
	match stage:
		0:
			if t > 0.5:
				_check(TrackCatalog.index_of("playground") >= 0, "the playground is in the track list")
				_check(TrackCatalog.modes("playground") == ["free", "topspeed"], "the playground offers free drive and top speed")
				drive.race.settings.car = float(CarCatalog.index_of("roadster"))
				_next()
		1:
			if t - mark > 0.5:
				drive.start_mode("free", "playground")
				_next()
		2:
			if t - mark > 2.0:
				var pg := drive.playground
				_check_ground(pg)
				_check(drive.place == "playground", "free drive on the playground goes there (place %s)" % drive.place)
				_check(car.definition.id == "roadster", "driving the Roadster")
				_check(pg.pieces.size() == Playground.LAYOUT.size(), "every piece loaded (%d of %d)" % [pg.pieces.size(), Playground.LAYOUT.size()])
				for piece in pg.pieces:
					var ground := 0
					var wall := 0
					for child in piece.get_children():
						var body := child as StaticBody3D
						if body == null:
							continue
						if body.collision_layer == Car.GROUND_LAYER:
							ground += 1
						elif body.collision_layer == Car.WALL_LAYER:
							wall += 1
					_check(ground > 0 and wall > 0, "%s has ground (%d) and wall (%d) collision" % [piece.name, ground, wall])
				_check(pg.spots.size() >= 20, "%d spot lights on the pieces' fixtures" % pg.spots.size())
				# Every beam lands on a deck (ground collision) within its range.
				var space := car.get_world_3d().direct_space_state
				var missed: Array[String] = []
				for s in pg.spots:
					var from := s.global_position
					var q := PhysicsRayQueryParameters3D.create(from, from - s.global_basis.z * s.spot_range, Car.GROUND_LAYER)
					if space.intersect_ray(q).is_empty():
						missed.append(String(s.get_parent().name))
				_check(missed.is_empty(), "every spot light's beam lands on a deck (missed: %s)" % ", ".join(missed))
				_check(pg.spots.all(func(s: SpotLight3D) -> bool: return not s.visible), "the spot lights are off by day")
				var start := Playground.spawn_transform().origin
				var p := car.global_position
				_check(Vector2(p.x - start.x, p.z - start.z).length() < 1.0 and absf(p.y) < 1.0, "car waits at the start on the lot (%s)" % p)
				_check(car.wheels.all(func(w: Car.Wheel) -> bool: return w.grounded), "all four wheels on the ground")
				_key(KEY_W, true)
				_next()
		3:
			top = maxf(top, car.global_position.y)
			if car.global_position.y > CLIMB and car.global_transform.basis.y.y < -0.3:
				inverted_high = true
			var falling := top > CLIMB and car.global_position.y < top - 3.0
			if falling or t - mark > RAMP_TIME:
				_key(KEY_W, false)
				_check(top > CLIMB, "climbed the ramp to %.1f m" % top)
				_check(inverted_high, "hung upside down above %.0f m on the fans" % CLIMB)
				if drive.playground.pieces.is_empty():
					quit(1)
					return true
				# Flip the car onto its roof on the lot right under the ramp's
				# overhanging lip; a reset must put it back on the lot, not up on
				# the lip 20 m above.
				var ramp := drive.playground.pieces[0]
				var under_lip := ramp.global_transform * Vector3(0, 0.8, -1.0)
				car.reset_to(Transform3D(Basis(Vector3.FORWARD, PI), under_lip))
				_next()
		4:
			if t - mark > 0.3:
				drive._reset_car()
				_next()
		5:
			if t - mark > 2.0:
				var p := car.global_position
				var ground := drive.playground.ground_height(p.x, p.z, p.y + 1.5)
				_check(p.y < 1.5 and car.global_transform.basis.y.y > 0.9, "a reset under the lip puts the car upright on the lot (%.2f m, surface %.2f m)" % [p.y, ground])
				_check(car.linear_velocity.length() < 3.0, "and it stays there (%.1f m/s)" % car.linear_velocity.length())
				var pg := drive.playground
				_check(pg.lineup.size() == Playground.LINEUP.size(), "%d parked cars in the jump line" % pg.lineup.size())
				var ids := pg.lineup.map(func(c: Car) -> String: return c.definition.id)
				_check(ids.has("gt3rs") and ids.has("classic") and ids.count("roadster") >= 2, "the line has the GT3 RS, the Classic and Roadsters (%s)" % ", ".join(ids))
				_check(pg.lineup.all(func(c: Car) -> bool: return not c.freeze and c.can_process() and c.collision_layer & Car.CAR_LAYER), "the parked cars are simulated, solid cars")
				var settled := pg.lineup.all(func(c: Car) -> bool: return c.linear_velocity.length() < 0.2 and c.global_transform.basis.y.y > 0.99)
				_check(settled, "and they sit at rest on their wheels with the parking brake on")
				# Wall climb, as in Tesla's demo: from a standstill at the foot of the
				# ramp, drive up to the vertical, stop dead there on the brakes,
				# then drive on past vertical onto the overhang.
				var s0 := Playground.spawn_transform()
				car.reset_to(Transform3D(s0.basis, Playground.CENTER + Vector3(0, 0.5, WALL_START_Z)))
				_key(KEY_W, true)
				_next()
		6:
			if car.global_transform.basis.z.y < -0.97:
				_key(KEY_W, false)
				_key(KEY_S, true)
				_next()
			elif t - mark > 10.0:
				_key(KEY_W, false)
				_check(false, "drove up to the vertical (stuck at %.1f m, %d wheels down)" % [car.global_position.y, car.wheels.filter(func(w: Car.Wheel) -> bool: return w.grounded).size()])
				stage = 9
				mark = t
		7:
			if car.linear_velocity.length() < 0.3 or t - mark > 4.0:
				wall_y = car.global_position.y
				_next()
		8:
			if t - mark > WALL_HOLD:
				var slid := wall_y - car.global_position.y
				_check(slid < 0.5 and car.wheels.all(func(w: Car.Wheel) -> bool: return w.grounded), "stopped on the vertical wall %.1f m up and held there on the brakes (slid %.2f m in %.1f s)" % [wall_y, slid, WALL_HOLD])
				_check(car.gear >= 1, "holding the brake on the wall doesn't select reverse (gear %d)" % car.gear)
				_key(KEY_S, false)
				_key(KEY_W, true)
				_next()
		9:
			if car.global_transform.basis.y.y < -0.8 or t - mark > 6.0:
				_key(KEY_W, false)
				_check(car.global_transform.basis.y.y < -0.8 and car.global_position.y > wall_y + 3.0, "set off again and climbed onto the overhang upside down (%.1f m)" % car.global_position.y)
				# Drive into the side of the first parked car: it has to block
				# the player and be shoved, not let the player through.
				car.reset_to(Playground.lineup_start())
				home = drive.playground.lineup.map(func(c: Car) -> Vector3: return c.global_position)
				closest = INF
				_key(KEY_W, true)
				_next()
		10:
			var hit: Car = drive.playground.lineup[0]
			closest = minf(closest, Vector2(car.global_position.x - hit.global_position.x, car.global_position.z - hit.global_position.z).length())
			if t - mark > 3.0:
				_key(KEY_W, false)
				var moved := hit.global_position.distance_to(home[0])
				_check(closest > 1.2, "the player can't drive through a parked car (closest centres %.2f m)" % closest)
				_check(moved > 0.3, "and the hit car is shoved (moved %.2f m)" % moved)
				drive.start_mode("free", "playground")
				_next()
		11:
			if t - mark > 1.5:
				var back := true
				for k in drive.playground.lineup.size():
					back = back and drive.playground.lineup[k].global_position.distance_to(home[k]) < 0.3
				_check(back, "restarting puts the parked cars back in their row")
				drive.start_mode("topspeed", "playground")
				_next()
		12:
			if t - mark > 1.0:
				var start := Playground.runway_start().origin
				_check(drive.place == "runway", "top speed goes to the runway (place %s)" % drive.place)
				_check(car.global_position.distance_to(start) < 1.0, "car waits at the runway threshold")
				_key(KEY_W, true)
				_next()
		13:
			if not Playground.contains(car.global_position):
				_key(KEY_W, false)
				_check(false, "stayed on the runway (left it at %s after %.1f s)" % [car.global_position, t - mark])
				quit(1)
				return true
			if t - mark > RUN_TIME:
				_key(KEY_W, false)
				var gone := car.global_position.x - Playground.runway_start().origin.x
				_check(drive.run_top > RUN_SPEED, "top speed run reached %d km/h in %.0f s and %.0f m" % [roundi(drive.run_top * 3.6), RUN_TIME, gone])
				_check(gone < Playground.RUNWAY_LENGTH, "with runway to spare (%.0f of %.0f m)" % [gone, Playground.RUNWAY_LENGTH])
				print("playground_test: %s" % ("FAILED" if failed else "passed"))
				quit(1 if failed else 0)
				return true
	return false
