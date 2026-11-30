class_name RaceDirector
extends Node3D

const SETTINGS_PATH := "res://tuning/race.tres"
const ROWS := [
	["Race", "race", "ai_level", 0.25, 1.0, 5.0],
	["Race", "race", "opponents", 1.0, 0.0, 11.0],
	["Race", "race", "laps", 1.0, 1.0, 20.0],
]
const NAMES := ["Vega", "Kato", "Reyes", "Novak", "Lind", "Okafor", "Moreau", "Sato", "Brandt", "Ilic", "Costa"]
const COLORS := [
	Color(0.15, 0.45, 0.95), Color(0.95, 0.75, 0.1), Color(0.1, 0.7, 0.4), Color(0.6, 0.25, 0.85),
	Color(0.95, 0.45, 0.1), Color(0.1, 0.75, 0.85), Color(0.9, 0.9, 0.92), Color(0.2, 0.2, 0.25),
	Color(0.85, 0.3, 0.55), Color(0.55, 0.7, 0.15), Color(0.45, 0.3, 0.2),
]
const COUNTDOWN := 3.5
const GRID_FIRST := 8.0
const GRID_STEP := 7.5
const GRID_SIDE := 2.8
const PACE_SPREAD := 0.06
const COOLDOWN_TIME := 40.0
const DRAFT := 0.45
const DRAFT_RANGE := 40.0

enum State { PRACTICE, COUNTDOWN, RACING, DONE }

var track: RaceTrack
var line: RacingLine
var settings: RaceSettings
var competitors: Array[Competitor] = []
var player: Competitor
var player_car: Car
var state := State.PRACTICE
var clock := 0.0
var race_clock := 0.0
var laps := 3
var level := 3.0
var finish_order: Array[Competitor] = []
var racing := false
var lights := 0
var seed_value := 1
var finished_at := -1.0
var bot_level := 0
var draft_enabled := true
var tune: TrackTune

var _ai_cars: Array[Car] = []
var _prev_s := {}


func _ready() -> void:
	process_physics_priority = -8
	if settings == null:
		settings = load(SETTINGS_PATH) if ResourceLoader.exists(SETTINGS_PATH) else RaceSettings.new()


func build_line(tuning: CarTuning) -> void:
	var limits := CarLimits.new(tuning)
	if line == null:
		line = RacingLine.new(track, limits)
		line.build()
		tune = TrackTune.load_for(line)
		if tune != null:
			line.set_margins(tune.edge_margin, tune.curb_reach)
			line.line_d = tune.line_offsets
			line.refresh()
	else:
		line.limits = limits
		line.refresh()


func start_race(player_target: Car) -> void:
	end_race()
	player_car = player_target
	var base_tuning: CarTuning = player_car.tuning if player_car != null else CarTuning.new()
	build_line(base_tuning)
	laps = int(settings.laps)
	level = settings.ai_level
	var count := int(settings.opponents)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var ai: Array[Competitor] = []
	for i in count:
		var c := Competitor.new()
		c.name = NAMES[i % NAMES.size()]
		c.color = COLORS[i % COLORS.size()]
		var car := Car.new()
		car.tuning = base_tuning.duplicate()
		car.body_color = c.color
		car.track = track
		car.name = "AI_%s" % c.name
		add_child(car)
		_ai_cars.append(car)
		c.car = car
		var spread := PACE_SPREAD if count <= 1 else (float(i) / (count - 1) - 0.5) * 2.0 * PACE_SPREAD
		var driver := AiDriver.new()
		driver.name = "Driver_%s" % c.name
		add_child(driver)
		driver.setup(c, self, AiSkill.make(level, spread, tune), rng.randi())
		c.driver = driver
		ai.append(c)
	for i in range(ai.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := ai[i]
		ai[i] = ai[j]
		ai[j] = tmp
	var grid: Array[Competitor] = ai.duplicate()
	if player_car == null and bot_level > 0:
		var b := Competitor.new()
		b.name = "Bot"
		b.color = Color(0.85, 0.2, 0.15)
		b.is_player = true
		var bot_car := Car.new()
		bot_car.tuning = base_tuning.duplicate()
		bot_car.body_color = b.color
		bot_car.track = track
		add_child(bot_car)
		_ai_cars.append(bot_car)
		b.car = bot_car
		var bot_driver := AiDriver.new()
		add_child(bot_driver)
		var bot_skill := AiSkill.make(bot_level, 0.0, tune)
		bot_skill.racecraft = false
		bot_driver.setup(b, self, bot_skill, rng.randi())
		b.driver = bot_driver
		grid.insert(mini(grid.size(), (grid.size() + 1) / 2), b)
	if player_car != null:
		player = Competitor.new()
		player.name = "You"
		player.color = player_car.body_color
		player.car = player_car
		player.is_player = true
		var slot := mini(grid.size(), (grid.size() + 1) / 2)
		grid.insert(slot, player)
	competitors = grid
	for k in grid.size():
		_place(grid[k], k)
		grid[k].grid_slot = k
	state = State.COUNTDOWN
	race_clock = -COUNTDOWN
	racing = false
	lights = 0
	finish_order.clear()
	finished_at = -1.0
	for c in competitors:
		c.car.hold = true


func _place(c: Competitor, slot: int) -> void:
	var dist := GRID_FIRST + slot * GRID_STEP
	var s := wrapf(line.length - dist, 0.0, line.length)
	var idx := line.index_at(s)
	var lateral := -GRID_SIDE if slot % 2 == 0 else GRID_SIDE
	var p2 := line.point(idx, lateral)
	var t2 := line.tan2[idx]
	var basis := Basis.looking_at(Vector3(t2.x, 0, t2.y), Vector3.UP)
	c.car.reset_to(Transform3D(basis, Vector3(p2.x, 0.7, p2.y)))
	c.car.hold = true
	c.idx = idx
	c.s = line.s_of(c.car.global_position, idx)
	c.d = lateral
	c.crossings = 0
	c.progress = c.s - line.length
	c.finished = false
	c.lap_start = -1.0
	c.last_lap = -1.0
	c.best_lap = -1.0
	c.lap_times = PackedFloat32Array()
	c.off_track_count = 0
	c.resets = 0
	c.pace = 0.0
	c.rescue_pending = false
	_prev_s[c] = c.s


func end_race() -> void:
	for car in _ai_cars:
		car.queue_free()
	_ai_cars.clear()
	for c in competitors:
		if c.driver != null:
			c.driver.queue_free()
	if player_car != null:
		player_car.hold = false
	competitors.clear()
	player = null
	state = State.PRACTICE
	racing = false
	_prev_s.clear()


func in_race() -> bool:
	return state != State.PRACTICE


func _physics_process(delta: float) -> void:
	clock += delta
	if state == State.PRACTICE:
		return
	race_clock += delta
	if state == State.COUNTDOWN:
		lights = clampi(int((race_clock + COUNTDOWN) / 1.0), 0, 3)
		if race_clock >= 0.0:
			state = State.RACING
			racing = true
			lights = 4
			for c in competitors:
				c.car.hold = false
	for c in competitors:
		_track_state(c, delta)
		if c.rescue_pending:
			c.rescue_wait += delta
			_try_rescue(c)
	_rank()
	_update_draft()
	if state == State.RACING and finish_order.size() == competitors.size():
		state = State.DONE
	var waiting_for_player := player != null and not player.finished
	if finished_at >= 0.0 and race_clock - finished_at > COOLDOWN_TIME and not waiting_for_player:
		state = State.DONE


func _update_draft() -> void:
	for c in competitors:
		var best := 0.0
		if state == State.RACING and draft_enabled:
			for o in competitors:
				if o == c:
					continue
				var gap := line.ds(c.s, o.s)
				if gap > 4.5 and gap < DRAFT_RANGE and absf(o.d - c.d) < 1.8:
					best = maxf(best, DRAFT * (1.0 - (gap - 4.5) / (DRAFT_RANGE - 4.5)))
		c.car.draft = best


func _track_state(c: Competitor, delta: float) -> void:
	var car := c.car
	var pos := car.global_position
	c.idx = line.locate(pos, c.idx)
	var s := line.s_of(pos, c.idx)
	c.d = line.d_of(pos, c.idx)
	var v2 := Vector2(car.linear_velocity.x, car.linear_velocity.z)
	c.v_s = v2.dot(line.tan2[c.idx])
	c.v_d = v2.dot(line.side2[c.idx])
	if v2.length() > 2.0:
		c.heading_error = atan2(c.v_d, c.v_s)
	else:
		var f := Vector2(-car.global_transform.basis.z.x, -car.global_transform.basis.z.z)
		c.heading_error = atan2(f.dot(line.side2[c.idx]), f.dot(line.tan2[c.idx]))
	var ref := maxf(line.sample(line.line_v, s), 1.0)
	c.pace = lerpf(c.pace, c.v_s / ref, 1.0 - exp(-delta / 0.6))
	var prev: float = _prev_s.get(c, s)
	if prev > line.length * 0.8 and s < line.length * 0.2:
		c.crossings += 1
		if c.crossings >= 2 and c.lap_start >= 0.0 and not c.finished:
			c.last_lap = race_clock - c.lap_start
			c.lap_times.append(c.last_lap)
			c.best_lap = c.last_lap if c.best_lap < 0.0 else minf(c.best_lap, c.last_lap)
		c.lap_start = race_clock
		if (c.crossings > laps or not finish_order.is_empty()) and c.crossings >= 2 and not c.finished and state != State.COUNTDOWN:
			c.finished = true
			c.finish_time = race_clock
			finish_order.append(c)
			if finished_at < 0.0:
				finished_at = race_clock
			if c.driver != null:
				c.driver.mode = "cooldown"
	elif prev < line.length * 0.2 and s > line.length * 0.8:
		c.crossings -= 1
	_prev_s[c] = s
	c.s = s
	c.progress = (c.crossings - 1) * line.length + s
	var grass := 0
	for w in car.wheels:
		if w.grounded and w.surface < 0.7:
			grass += 1
	var off := grass >= 2
	if off and not c.off_track and not c.finished and race_clock - c.last_off_end > 1.5:
		c.off_track_count += 1
	if c.off_track and not off:
		c.last_off_end = race_clock
	c.off_track = off


func _rank() -> void:
	var order := competitors.duplicate()
	order.sort_custom(func(a: Competitor, b: Competitor) -> bool:
		if a.finished != b.finished:
			return a.finished
		if a.finished:
			return a.finish_time < b.finish_time
		return a.progress > b.progress)
	for i in order.size():
		order[i].position = i + 1


func standings() -> Array[Competitor]:
	var order: Array[Competitor] = competitors.duplicate()
	order.sort_custom(func(a: Competitor, b: Competitor) -> bool: return a.position < b.position)
	return order


func gap_seconds(ahead: Competitor, behind: Competitor) -> float:
	if ahead.finished and behind.finished:
		return behind.finish_time - ahead.finish_time
	var dist := ahead.progress - behind.progress
	var laps_down := floorf(dist / line.length)
	var t := laps_down * line.lap_time
	var t_ahead := line.time_at(ahead.s)
	var t_behind := line.time_at(behind.s)
	var dt := t_ahead - t_behind
	if dt < 0.0 and dist - laps_down * line.length > 0.0:
		dt += line.lap_time
	return (t + dt) / maxf(behind.pace, 0.6)


func rescue(c: Competitor) -> void:
	if not c.rescue_pending:
		c.rescue_wait = 0.0
	c.rescue_pending = true
	_try_rescue(c)


func _try_rescue(c: Competitor) -> void:
	var s := c.s
	var relax := clampf(1.0 - c.rescue_wait / 6.0, 0.35, 1.0)
	for o in competitors:
		if o == c:
			continue
		var gap := line.ds(o.s, s)
		if absf(gap) < 14.0 * relax or (gap > 0.0 and gap / maxf(o.v_s, 5.0) < 2.5 * relax):
			return
	c.rescue_pending = false
	var idx := line.index_at(s)
	var lateral: float = line.line_d[idx]
	var p2 := line.point(idx, lateral)
	var t2 := line.tan2[idx]
	var crossings := c.crossings
	var held := c.car.hold
	c.car.reset_to(Transform3D(Basis.looking_at(Vector3(t2.x, 0, t2.y), Vector3.UP), Vector3(p2.x, 0.7, p2.y)))
	c.car.hold = held
	c.crossings = crossings
	c.idx = idx
	c.s = line.s_of(c.car.global_position, idx)
	_prev_s[c] = c.s
	c.resets += 1
