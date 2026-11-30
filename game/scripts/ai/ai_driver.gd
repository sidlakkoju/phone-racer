class_name AiDriver
extends Node

const WHEELBASE := 2.7
const CAR_LENGTH := 4.4
const CAR_WIDTH := 1.9
const HORIZON_TIME := 3.0
const MIN_HORIZON := 70.0
const MAX_HORIZON := 190.0
const EXTEND := 30
const COLLIDE_COST := 6.0
const CORE_COST := 60.0
const LAT_COST := 0.012
const KEEP_COST := 0.03
const DEFEND_COST := 0.05
const STUCK_TIME := 3.0
const ATTACK_BONUS := 0.05
const YIELD_COST := 0.06
const BLEND_TIME := 0.3
const PUSH := 1.02
const PASS_BONUS := 0.25
const TRAFFIC_MARGIN := 0.97
const FIRST_LAP_GRIP := 0.97
const FIRST_LAP_BRAKE := 1.0

var me: Competitor
var race: RaceDirector
var line: RacingLine
var skill: AiSkill
var rng := RandomNumberGenerator.new()
var active := true

var plan_i0 := -1
var plan_len := 0
var plan_d := PackedFloat32Array()
var plan_v := PackedFloat32Array()
var plan_k := PackedFloat32Array()
var plan_p := PackedVector2Array()
var plan_lane := 5
var target_speed := 0.0
var lateral_error := 0.0
var following: Competitor
var defend_side := 0
var defend_apex := -1
var mode := "race"
var evading := 0.0

var _replan_timer := 0.0
var _steer := 0.0
var _corner_mod := PackedFloat32Array()
var _mistake_zone := -1
var _mistake_kind := 0
var _rolled_zone := -1
var mistakes_made := 0
var _stuck := 0.0
var _limits: CarLimits
var _cost := PackedFloat32Array()
var _from := PackedInt32Array()
var _node_d := PackedFloat32Array()
var _node_ok := PackedByteArray()
var _st_idx := PackedInt32Array()
var _st_s := PackedFloat32Array()
var _start_slope := NAN
var attack_target: Competitor
var _behind_time := 0.0
var _defend_rolled := -1
var _last_resets := 0
var _last_crossings := 0
var _braking := false
var _evade_lift := false
var _blend := 1.0
var _old_i0 := -1
var _old_len := 0
var _old_d := PackedFloat32Array()
var _old_v := PackedFloat32Array()
var _old_k := PackedFloat32Array()
var _wref := 14.0
var _kr := 0.12
var _vcap := 0.0
var free_pace := 1.0
var pass_side := 0
var pass_apex := -1
var passes_tried := 0
var passes_done := 0
var passes_aborted := 0
var _pass_cooldown := 0.0


func setup(competitor: Competitor, director: RaceDirector, ai_skill: AiSkill, seed_value: int, own_line: RacingLine = null) -> void:
	me = competitor
	race = director
	line = own_line if own_line != null else director.line
	skill = ai_skill
	rng.seed = seed_value
	_limits = line.limits
	_corner_mod.resize(line.apexes.size())
	reroll_corners()
	plan_i0 = -1
	_replan_timer = rng.randf() * skill.replan
	free_pace = sqrt(skill.mu)
	_wref = float(OS.get_environment("AI_WREF")) if OS.get_environment("AI_WREF") != "" else 14.0
	_kr = float(OS.get_environment("AI_KR")) if OS.get_environment("AI_KR") != "" else skill.kr
	_vcap = float(OS.get_environment("AI_VCAP")) / 3.6 if OS.get_environment("AI_VCAP") != "" else 0.0
	_last_resets = me.resets
	_last_crossings = me.crossings


func reroll_corners() -> void:
	for a in _corner_mod.size():
		var base := skill.corner_speed[a] if a < skill.corner_speed.size() else 1.0
		_corner_mod[a] = base * (1.0 + rng.randfn(0.0, skill.noise))
	_mistake_zone = -1


func _ready() -> void:
	process_physics_priority = -5


func _physics_process(delta: float) -> void:
	if me == null or not active or me.idx < 0:
		return
	var car := me.car
	if me.resets != _last_resets:
		_last_resets = me.resets
		plan_i0 = -1
		_old_i0 = -1
	if me.crossings != _last_crossings:
		_last_crossings = me.crossings
		reroll_corners()
	_blend = minf(_blend + delta / BLEND_TIME, 1.0)
	_track_free_pace(delta)
	_replan_timer -= delta
	if _replan_timer <= 0.0 or plan_i0 < 0:
		_replan_timer += skill.replan
		_update_attack(skill.replan)
		_plan()
	if not _recover(delta, car):
		_drive(delta, car)
	_watch_stuck(delta, car)


func planned_d(s: float) -> float:
	if plan_i0 < 0:
		return NAN
	var i := line.index_at(s)
	var k := (i - plan_i0 + line.n) % line.n
	if k >= plan_len - 1:
		return NAN
	var u := clampf((wrapf(s, 0.0, line.length) - line.s_at[i]) / maxf(line.seg[i], 0.01), 0.0, 1.0)
	return lerpf(plan_d[k], plan_d[k + 1], u)


func _plan_value(arr: PackedFloat32Array, s: float, fallback: float) -> float:
	if plan_i0 < 0:
		return fallback
	var i := line.index_at(s)
	var k := (i - plan_i0 + line.n) % line.n
	if k >= plan_len - 1:
		return fallback
	var u := clampf((wrapf(s, 0.0, line.length) - line.s_at[i]) / maxf(line.seg[i], 0.01), 0.0, 1.0)
	return lerpf(arr[k], arr[k + 1], u)


func _pv(arr: PackedFloat32Array, old: PackedFloat32Array, s: float, fallback: float) -> float:
	var now := _plan_value(arr, s, fallback)
	if _blend >= 1.0 or _old_i0 < 0 or old.size() < _old_len:
		return now
	var i := line.index_at(s)
	var k := (i - _old_i0 + line.n) % line.n
	if k >= _old_len - 1:
		return now
	var u := clampf((wrapf(s, 0.0, line.length) - line.s_at[i]) / maxf(line.seg[i], 0.01), 0.0, 1.0)
	return lerpf(lerpf(old[k], old[k + 1], u), now, _blend)


var _track_e := 0.0
var _track_psi := 0.0
var _track_k := -1


func _track_plan(pos: Vector2, vel: Vector2, s: float) -> bool:
	if plan_i0 < 0 or plan_p.size() < 3:
		return false
	var guess := (line.index_at(s) - plan_i0 + line.n) % line.n
	if guess >= plan_len - 1:
		return false
	var lo := maxi(guess - 10, 0)
	var hi := mini(guess + 10, plan_p.size() - 2)
	var best := INF
	var best_k := -1
	var best_u := 0.0
	for k in range(lo, hi + 1):
		var a := plan_p[k]
		var b := plan_p[k + 1]
		var ab := b - a
		var len2 := ab.length_squared()
		if len2 < 1e-6:
			continue
		var u := clampf((pos - a).dot(ab) / len2, 0.0, 1.0)
		var dist := pos.distance_squared_to(a + ab * u)
		if dist < best:
			best = dist
			best_k = k
			best_u = u
	if best_k < 0 or best > 64.0:
		return false
	var last := plan_p.size() - 1
	var t0 := (plan_p[best_k + 1] - plan_p[maxi(best_k - 1, 0)]).normalized()
	var t1 := (plan_p[mini(best_k + 2, last)] - plan_p[best_k]).normalized()
	var t := t0.lerp(t1, best_u).normalized()
	var right := Vector2(-t.y, t.x)
	var foot := plan_p[best_k].lerp(plan_p[best_k + 1], best_u)
	_track_e = (pos - foot).dot(right)
	_track_psi = atan2(vel.dot(right), maxf(vel.dot(t), 0.5)) if vel.length() > 1.0 else 0.0
	_track_k = best_k
	return true


func _speed_now() -> float:
	return maxf(me.car.linear_velocity.length(), 0.0)


func _plan() -> void:
	var n := line.n
	var v := _speed_now()
	var i_car := (me.idx - 2 + n) % n
	var s_car := me.s
	var d_car := me.d
	_start_slope = NAN
	if plan_i0 >= 0:
		var held := planned_d(s_car)
		if not is_nan(held):
			var w := clampf((absf(held - d_car) - 0.4) / 1.2, 0.0, 1.0)
			var ahead := planned_d(s_car + 2.0)
			if not is_nan(ahead) and w < 0.5:
				_start_slope = (ahead - held) / 2.0
			d_car = lerpf(held, d_car, w)
	var lead := maxi(3, ceili(v * 0.4 / 2.2))
	var first_station := ceili(float(i_car + lead) / RacingLine.STATION)
	var horizon := clampf(v * HORIZON_TIME, MIN_HORIZON, MAX_HORIZON)
	var count := 0
	_st_idx.resize(0)
	_st_s.resize(0)
	var st := first_station
	while true:
		var idx := (st * RacingLine.STATION) % n
		var dist := line.ds(s_car, line.s_at[idx])
		if dist < 0.0:
			dist += line.length
		if count > 0 and dist > horizon:
			break
		_st_idx.append(idx)
		_st_s.append(line.s_at[idx])
		count += 1
		st += 1
		if count >= 24:
			break
	var lanes := RacingLine.DELTAS.size()
	_node_d.resize(count * lanes)
	_node_ok.resize(count * lanes)
	_cost.resize(count * lanes)
	_from.resize(count * lanes)
	for k in count:
		var idx := _st_idx[k]
		for j in lanes:
			var raw: float = line.lane_d[j][idx]
			_node_d[k * lanes + j] = raw
			_node_ok[k * lanes + j] = line.lane_ok[j][idx]
	var node_cost := PackedFloat32Array()
	node_cost.resize(count * lanes)
	for k in count:
		var station := (_st_idx[k] / RacingLine.STATION) % line.stations
		for j in lanes:
			var xo := absf(_node_d[k * lanes + j] - line.line_d[_st_idx[k]])
			node_cost[k * lanes + j] = maxf(line.station_loss[j][station], 0.0) + xo * 0.004 + (xo * 0.02 if k == count - 1 else 0.0)
	var rho_now := v / maxf(line.sample(line.line_v, s_car), 1.0)
	var rho_self := clampf(lerpf(rho_now, free_pace, 0.5), 0.25, 1.2)
	if attack_target != null:
		rho_self = clampf(maxf(rho_now, free_pace), 0.25, 1.2)
	var t_car := line.time_at(s_car)
	var arrival := PackedFloat32Array()
	arrival.resize(count)
	for k in count:
		var dt := line.time_at(_st_s[k]) - t_car
		if dt < 0.0:
			dt += line.lap_time
		arrival[k] = dt / rho_self
	var braking_zone := _in_braking_zone(v)
	var b_now := _limits.braking(v) * skill.brake * 0.85
	for k in count:
		var dist := line.ds(s_car, _st_s[k])
		if dist < 0.0:
			dist += line.length
		var reach := v * v - 2.0 * b_now * dist
		var v_line: float = line.lane_v[RacingLine.ZERO_LANE][_st_idx[k]]
		for j in lanes:
			var vn: float = line.lane_v[j][_st_idx[k]] * free_pace
			if vn < v_line * free_pace and reach > vn * vn:
				node_cost[k * lanes + j] += 1.5 * minf((reach - vn * vn) / maxf(vn * vn, 1.0), 1.0)
	if skill.racecraft:
		_opponent_costs(node_cost, count, lanes, arrival, v)
		_attack_costs(node_cost, count, lanes)
		_yield_costs(node_cost, count, lanes)
	_defend_costs(node_cost, count, lanes, v)
	var slope := clampf(3.2 / maxf(v, 1.0), 0.06, 0.35) * (0.5 if _first_corner() else 1.0)
	var prev_ok := plan_i0 >= 0
	for k in count:
		var dist := line.ds(s_car, _st_s[k]) if k == 0 else line.ds(_st_s[k - 1], _st_s[k])
		dist = absf(dist)
		var max_step := slope * dist + (0.6 if k == 0 else 0.0)
		for j in lanes:
			var id := k * lanes + j
			_cost[id] = INF
			_from[id] = -1
			if _node_ok[id] == 0:
				continue
			var dj := _node_d[id]
			var keep := 0.0
			if prev_ok:
				var old := _plan_value(plan_d, _st_s[k], dj)
				keep = KEEP_COST * (10.0 if braking_zone or _first_corner() else 1.0) * absf(dj - old) * (1.0 - float(k) / count)
			var base := node_cost[id] + keep
			var xj: float = dj - line.line_d[_st_idx[k]]
			if k == 0:
				var step := absf(xj - (d_car - line.sample(line.line_d, s_car)))
				if step <= max_step or j == _closest_lane(0, d_car, lanes):
					_cost[id] = base + LAT_COST * step + maxf(step - max_step, 0.0) * 2.0
				continue
			var best := INF
			var best_from := -1
			for i in lanes:
				var pid := (k - 1) * lanes + i
				var pc := _cost[pid]
				if pc == INF:
					continue
				var step := absf(xj - (_node_d[pid] - line.line_d[_st_idx[k - 1]]))
				if step > max_step:
					continue
				var c := pc + LAT_COST * step
				if c < best:
					best = c
					best_from = i
			if best_from >= 0:
				_cost[id] = best + base
				_from[id] = best_from
	var end_j := -1
	var end_cost := INF
	for back in count:
		var k := count - 1 - back
		for j in lanes:
			if _cost[k * lanes + j] < end_cost:
				end_cost = _cost[k * lanes + j]
				end_j = j
		if end_j >= 0:
			count = k + 1
			break
	if end_j < 0:
		_fallback_plan(i_car, d_car)
		return
	var chosen := PackedFloat32Array()
	chosen.resize(count)
	var j := end_j
	for back in count:
		var k := count - 1 - back
		chosen[k] = _node_d[k * lanes + j]
		if k > 0:
			j = _from[k * lanes + j]
	plan_lane = end_j
	_build_path(i_car, s_car, d_car, chosen, count, end_j, v)


func _first_corner() -> bool:
	if me.crossings > 1 or race.race_clock > 40.0 or line.apexes.is_empty():
		return false
	if me.crossings < 1:
		return true
	return me.s < line.s_at[line.apexes[0]] + 40.0


func _in_braking_zone(v: float) -> bool:
	if plan_i0 < 0:
		return false
	var ahead := _plan_value(plan_v, me.s + maxf(v * 1.5, 20.0), v)
	return ahead < v - 3.0


func _track_free_pace(delta: float) -> void:
	if race.race_clock < 20.0 or me.pace <= 0.0:
		return
	for o: Competitor in race.competitors:
		if o != me and o.idx >= 0:
			var gap := line.ds(me.s, o.s)
			if gap > 0.0 and gap < 45.0:
				return
	free_pace = lerpf(free_pace, me.pace, 1.0 - exp(-delta / 8.0))


func _update_attack(dt: float) -> void:
	if race.race_clock < 20.0 or _first_corner():
		attack_target = null
		_behind_time = 0.0
		return
	var v := _speed_now()
	var nearest: Competitor = null
	var nearest_gap := INF
	for o: Competitor in race.competitors:
		if o == me or o.idx < 0 or o.finished:
			continue
		var gap := line.ds(me.s, o.s)
		if gap <= 0.0 or gap > maxf(v * 0.9, 14.0):
			continue
		if absf(o.d - me.d) > 3.2:
			continue
		if gap < nearest_gap:
			nearest_gap = gap
			nearest = o
	if nearest == null:
		_behind_time = maxf(_behind_time - dt * 2.0, 0.0)
		if _behind_time <= 0.0:
			attack_target = null
		return
	var faster := free_pace > nearest.pace + 0.004 or target_speed > v + 1.5 or nearest_gap < v * 0.6
	_behind_time = _behind_time + dt if faster else maxf(_behind_time - dt, 0.0)
	if _behind_time > lerpf(3.0, 1.0, skill.aggression):
		attack_target = nearest
	elif attack_target != null and attack_target != nearest:
		attack_target = null


func _attack_costs(node_cost: PackedFloat32Array, count: int, lanes: int) -> void:
	if attack_target == null or line.apexes.is_empty():
		pass_side = 0
		return
	var o := attack_target
	var v := _speed_now()
	var gap := line.ds(me.s, o.s)
	var zone := line.zone_of[o.idx]
	var apex := line.apexes[zone]
	if line.ds(o.s, line.s_at[apex]) < 10.0:
		apex = line.apexes[(zone + 1) % line.apexes.size()]
	var to_apex := line.ds(me.s, line.s_at[apex])
	if to_apex < 0.0:
		to_apex += line.length
	var inside := -1.0 if line.line_kappa[apex] > 0.0 else 1.0
	_pass_cooldown = maxf(_pass_cooldown - skill.replan, 0.0)
	var closing := me.v_s - o.v_s
	var run := closing > 0.5 and gap < 3.0 + 0.35 * v
	if pass_side == 0 and _pass_cooldown <= 0.0 and race.race_clock > 25.0 and gap > 0.0 and to_apex > 60.0 and run:
		var room_inside := line.wmax - o.d * inside
		pass_side = int(inside) if room_inside > CAR_WIDTH + 1.4 else -int(inside)
		pass_apex = apex
		passes_tried += 1
		if OS.has_environment("PASSLOG"):
			print("COMMIT %s->%s gap=%.1f v=%.0f closing=%.1f to_apex=%.0f t=%.0f s=%.0f" % [me.name, o.name, gap, v * 3.6, closing, to_apex, race.race_clock, me.s])
	if pass_side == 0:
		return
	var braking_point := to_apex < 45.0 + v * 0.9
	if gap < -CAR_LENGTH - 1.0:
		pass_side = 0
		passes_done += 1
		return
	if gap > maxf(v * 1.2, 25.0) or (braking_point and gap > CAR_LENGTH * 0.9) or pass_apex != apex:
		if OS.has_environment("PASSLOG"):
			print("ABORT %s->%s gap=%.1f v=%.0f closing=%.1f braking=%s apexchg=%s t=%.0f s=%.0f" % [me.name, o.name, gap, v * 3.6, me.v_s - o.v_s, str(braking_point), str(pass_apex != apex), race.race_clock, me.s])
		pass_side = 0
		_pass_cooldown = 2.5
		passes_aborted += 1
		return
	var side := float(pass_side)
	var to_brake := to_apex - (45.0 + v * 0.9)
	var pull_out := to_brake < maxf(v * 1.2, 40.0) or gap - CAR_LENGTH < maxf(closing, 0.0) * 1.2 + 1.5
	if gap > CAR_LENGTH:
		var room_inside := line.wmax - o.d * inside
		var room_other := line.wmax + o.d * inside
		var want_side := int(inside) if room_inside > CAR_WIDTH + 1.4 else -int(inside)
		if room_inside > CAR_WIDTH + 1.4 and room_other > room_inside + 2.0:
			want_side = -int(inside)
		pass_side = want_side
	for k in count:
		var dss := line.ds(o.s, _st_s[k])
		if dss > 80.0:
			break
		for j in lanes:
			var id := k * lanes + j
			var off := (_node_d[id] - o.d) * side
			if not pull_out:
				if absf(_node_d[id] - o.d) < 1.2 and dss < 0.0:
					node_cost[id] -= PASS_BONUS * 0.4 * skill.aggression
				continue
			if off > CAR_WIDTH + 0.9:
				node_cost[id] -= PASS_BONUS * skill.aggression
			elif absf(_node_d[id] - o.d) < CAR_WIDTH + 0.6 and dss > -CAR_LENGTH:
				node_cost[id] += PASS_BONUS * 0.6 * skill.aggression


func _yield_costs(node_cost: PackedFloat32Array, count: int, lanes: int) -> void:
	for o: Competitor in race.competitors:
		if o == me or o.idx < 0:
			continue
		var gap := line.ds(me.s, o.s)
		if gap > -2.0 or gap < -45.0 or o.progress - me.progress < line.length * 0.5:
			continue
		for k in mini(count, 8):
			for j in lanes:
				if absf(_node_d[k * lanes + j] - line.line_d[_st_idx[k]]) < 2.5:
					node_cost[k * lanes + j] += YIELD_COST


func _closest_lane(k: int, d: float, lanes: int) -> int:
	var best := -1
	var best_d := INF
	for j in lanes:
		var id := k * lanes + j
		if _node_ok[id] == 0:
			continue
		var dd := absf(_node_d[id] - d)
		if dd < best_d:
			best_d = dd
			best = j
	return best


func _opponent_costs(node_cost: PackedFloat32Array, count: int, lanes: int, arrival: PackedFloat32Array, v: float) -> void:
	var horizon_s := line.ds(me.s, _st_s[count - 1])
	if horizon_s < 0.0:
		horizon_s += line.length
	for o: Competitor in race.competitors:
		if o == me or o.idx < 0:
			continue
		var gap := line.ds(me.s, o.s)
		if gap < -CAR_LENGTH - 1.5 or gap > horizon_s + 40.0:
			continue
		var overlapping := absf(gap) < CAR_LENGTH + 1.0
		var behind := gap < 0.0 and not overlapping
		if behind:
			continue
		var rho := clampf(o.pace, 0.0, 1.3)
		var respect := (1.25 if o.is_player else 1.0) * (1.2 if race.race_clock < 20.0 else 1.0)
		for k in count:
			var t := arrival[k]
			var s_pred := line.s_after(o.s, rho * t) if rho > 0.02 else o.s
			var dss := line.ds(_st_s[k], s_pred)
			var stopped := o.pace < 0.1 and o.v_s < 2.0
			var l_env := (CAR_LENGTH + 1.2 + v * 0.03) * respect + (6.0 if stopped else 0.0)
			if absf(dss) > l_env:
				continue
			var d_pred := _predict_d(o, s_pred, t, overlapping)
			var w_env := (CAR_WIDTH + 1.3 + minf(0.15 + 0.3 * t, 1.0)) * respect * lerpf(1.1, 0.92, skill.aggression) * (1.25 if stopped else 1.0)
			var fs := 1.0 - (dss / l_env) * (dss / l_env)
			for j in lanes:
				var id := k * lanes + j
				var dd := absf(_node_d[id] - d_pred)
				if dd >= w_env:
					continue
				var fd := 1.0 - (dd / w_env) * (dd / w_env)
				node_cost[id] += COLLIDE_COST * fs * fd
				if dd < (CAR_WIDTH + 0.7) * respect and absf(dss) < CAR_LENGTH + 0.8:
					node_cost[id] += CORE_COST


func _predict_d(o: Competitor, s_pred: float, t: float, overlapping: bool) -> float:
	if o.driver != null and o.driver.active:
		var planned := o.driver.planned_d(s_pred)
		if not is_nan(planned):
			return planned
	var hold := o.d + o.v_d * minf(t, 0.4)
	if overlapping:
		return clampf(hold, -RaceTrack.HALF_WIDTH, RaceTrack.HALF_WIDTH)
	var toward := line.sample(line.line_d, s_pred)
	return lerpf(hold, toward, 1.0 - exp(-t / 1.2))


func _defend_costs(node_cost: PackedFloat32Array, count: int, lanes: int, v: float) -> void:
	if skill.defend <= 0.0 or not skill.racecraft or line.apexes.is_empty() or race.race_clock < 30.0 or _first_corner():
		defend_side = 0
		return
	var zone := line.zone_of[me.idx]
	var apex := line.apexes[zone]
	var to_apex := line.ds(me.s, line.s_at[apex])
	if to_apex < 0.0:
		zone = (zone + 1) % line.apexes.size()
		apex = line.apexes[zone]
		to_apex = line.ds(me.s, line.s_at[apex])
		if to_apex < 0.0:
			to_apex += line.length
	if defend_apex >= 0 and defend_apex != apex:
		defend_side = 0
		defend_apex = -1
	var threat := false
	for o: Competitor in race.competitors:
		if o == me or o.idx < 0:
			continue
		var gap := line.ds(me.s, o.s)
		var lapping := o.progress - me.progress > line.length * 0.5
		var attacking := o.driver != null and o.driver.active and o.driver.attack_target == me and o.driver.pass_side != 0
		var human_run := (o.driver == null or not o.driver.skill.racecraft) and o.v_s > me.v_s + 0.8 and gap > -8.0
		if gap < -CAR_LENGTH and gap > -12.0 and (attacking or human_run) and not lapping:
			threat = true
	if defend_side == 0 and threat and _defend_rolled != apex and to_apex < 200.0 and to_apex > 60.0 and not _in_braking_zone(v) and me.car.input_brake < 0.1:
		_defend_rolled = apex
		if rng.randf() < skill.defend:
			defend_side = -1 if line.line_kappa[apex] > 0.0 else 1
			defend_apex = apex
	if defend_side == 0:
		return
	if to_apex < 30.0 + v * 0.5:
		return
	var inside_edge := (line.wmax - CAR_WIDTH * 0.5 - 0.6) * defend_side
	for k in count:
		var dist := line.ds(_st_s[k], line.s_at[apex])
		if dist < 30.0 + v * 0.5:
			continue
		for j in lanes:
			var id := k * lanes + j
			var gap_inside := absf(inside_edge - _node_d[id])
			node_cost[id] += DEFEND_COST * maxf(gap_inside - 2.6, 0.0)


func _fallback_plan(i_car: int, d_car: float) -> void:
	var chosen := PackedFloat32Array()
	chosen.resize(1)
	chosen[0] = clampf(d_car, -line.wmax, line.wmax)
	_build_path(i_car, me.s, d_car, chosen, 1, RacingLine.ZERO_LANE, _speed_now())


func _build_path(i_car: int, s_car: float, d_car: float, chosen: PackedFloat32Array, count: int, end_lane: int, v: float) -> void:
	var n := line.n
	var last_idx := _st_idx[count - 1] if _st_idx.size() >= count else (i_car + 20) % n
	var span := (last_idx - i_car + n) % n
	var total := span + EXTEND
	if plan_i0 >= 0:
		_old_i0 = plan_i0
		_old_len = plan_len
		_old_d = plan_d.duplicate()
		_old_v = plan_v.duplicate()
		_old_k = plan_k.duplicate()
		_blend = 0.0
	plan_d.resize(total)
	plan_v.resize(total)
	var knots_k := PackedInt32Array()
	var knots_x := PackedFloat32Array()
	knots_k.append(0)
	knots_x.append(d_car - line.sample(line.line_d, s_car))
	for k in count:
		var off := (_st_idx[k] - i_car + n) % n if _st_idx.size() > k else span
		if off <= knots_k[knots_k.size() - 1]:
			continue
		knots_k.append(off)
		knots_x.append(chosen[k] - line.line_d[_st_idx[k]])
	var last_k := knots_k[knots_k.size() - 1]
	var shift := knots_x[knots_x.size() - 1]
	var line_slope := (line.line_d[(i_car + 1) % n] - line.line_d[i_car]) / maxf(line.seg[i_car], 0.5)
	var start_slope := tan(clampf(me.heading_error, -0.7, 0.7)) if is_nan(_start_slope) else _start_slope
	var m0 := clampf(start_slope - line_slope, -0.6, 0.6)
	var x := PackedFloat32Array()
	x.resize(total)
	var seg := 0
	for k in total:
		if k >= last_k:
			x[k] = shift
			continue
		while seg < knots_k.size() - 2 and k >= knots_k[seg + 1]:
			seg += 1
		var k0 := knots_k[seg]
		var k1 := knots_k[seg + 1]
		var y0 := knots_x[seg]
		var y1 := knots_x[seg + 1]
		var u := float(k - k0) / float(k1 - k0)
		var h := u * u * (3.0 - 2.0 * u)
		x[k] = lerpf(y0, y1, h)
		if seg == 0:
			var len0 := float(k1 - k0) * 2.2
			x[k] += m0 * len0 * (u * (1.0 - u) * (1.0 - u))
	for it in 3:
		var prev := x[0]
		for k in range(1, total - 1):
			var cur := x[k]
			if k > 1:
				x[k] = (prev + 2.0 * cur + x[k + 1]) * 0.25
			prev = cur
	for k in total:
		var idx := (i_car + k) % n
		plan_d[k] = clampf(line.line_d[idx] + x[k], -RaceTrack.HALF_WIDTH - 30.0, RaceTrack.HALF_WIDTH + 30.0)
		if k >= 2:
			var wk: float = line.wmax_at[idx]
			plan_d[k] = clampf(plan_d[k], minf(-wk, plan_d[0]), maxf(wk, plan_d[0]))
	if _mistake_zone >= 0 and _mistake_kind == 0 and _mistake_zone < line.apexes.size():
		var apex := line.apexes[_mistake_zone]
		var outward := 1.0 if line.line_kappa[apex] > 0.0 else -1.0
		for k in range(2, total):
			var off := line.ds(line.s_at[apex], line.s_at[(i_car + k) % n])
			if off > -25.0 and off < 60.0:
				var w := sin(clampf((off + 25.0) / 85.0, 0.0, 1.0) * PI)
				plan_d[k] = clampf(plan_d[k] + outward * 1.8 * w, -RaceTrack.HALF_WIDTH - 0.6, RaceTrack.HALF_WIDTH + 0.6)
	plan_p.resize(total)
	for k in total:
		plan_p[k] = line.point((i_car + k) % n, plan_d[k])
	plan_k.resize(total)
	var xs := PackedFloat32Array()
	xs.resize(total)
	for k in total:
		xs[k] = plan_d[k] - line.line_d[(i_car + k) % n]
	for k in total:
		var idx := (i_car + k) % n
		var kl: float = line.line_kappa[idx]
		var a := xs[maxi(k - 2, 0)]
		var c := xs[mini(k + 2, total - 1)]
		var h := 2.0 * line.seg[idx]
		var second := (a - 2.0 * xs[k] + c) / (h * h) if k >= 2 and k < total - 2 else 0.0
		plan_k[k] = kl / maxf(1.0 + kl * xs[k], 0.3) - second
	var raw_k := plan_k.duplicate()
	for k in total:
		var acc := 0.0
		var cnt := 0
		for j in range(maxi(k - 3, 0), mini(k + 4, total)):
			acc += raw_k[j]
			cnt += 1
		plan_k[k] = acc / cnt
	var end_idx := (i_car + total - 1) % n
	var v_end: float = line.lane_v[end_lane][end_idx] * sqrt(skill.mu)
	var off_grip := 1.0
	for w in me.car.wheels:
		if w.grounded:
			off_grip = minf(off_grip, w.surface)
	for k in total:
		var idx := (i_car + k) % n
		var zone := line.zone_of[idx]
		var mod := _corner_mod[zone] if zone < _corner_mod.size() else 1.0
		if zone == _mistake_zone and _mistake_kind == 0:
			mod = maxf(mod, 1.06 / skill.mu)
		elif zone == _mistake_zone and _mistake_kind == 2:
			mod *= 0.86
		var caution := minf(FIRST_LAP_GRIP, 0.90 / skill.mu) if race.race_clock < 20.0 else (minf(PUSH, maxf(0.995 / skill.mu, 1.0)) if attack_target != null else 1.0)
		var edge := skill.edge_grip if absf(plan_d[k]) > RaceTrack.HALF_WIDTH - 0.3 else 1.0
		edge *= lerpf(1.0, TRAFFIC_MARGIN, clampf((absf(xs[k]) - 0.2) / 0.8, 0.0, 1.0))
		var grip := skill.mu * mod * caution * edge * (off_grip if k < 15 else 1.0) * (lerpf(1.0, 0.55, clampf((race.race_clock - me.finish_time - 7.0) / 6.0, 0.0, 1.0)) if mode == "cooldown" else 1.0)
		plan_v[k] = _limits.corner_speed(plan_k[k], grip)
	plan_v[total - 1] = minf(plan_v[total - 1], v_end)
	for back in range(1, total):
		var k := total - 1 - back
		var idx := (i_car + k) % n
		var bz := line.zone_of[idx]
		var b := _limits.braking(plan_v[k]) * skill.brake * (skill.corner_brake[bz] if bz < skill.corner_brake.size() else 1.0) * (minf(FIRST_LAP_BRAKE, 0.90 / skill.brake) if race.race_clock < 20.0 else 1.0)
		var lat := _limits.lateral(plan_v[k]) * skill.mu
		var u := clampf(plan_v[k] * plan_v[k] * absf(plan_k[k]) / lat, 0.0, 1.0)
		b *= sqrt(1.0 - u * u) * 0.9 + 0.1
		plan_v[k] = minf(plan_v[k], sqrt(plan_v[k + 1] * plan_v[k + 1] + 2.0 * b * line.seg[idx]))
	plan_i0 = i_car
	plan_len = total
	_roll_mistake()


func _roll_mistake() -> void:
	if skill.mistakes <= 0.0 or line.apexes.is_empty():
		return
	var zone := line.zone_of[me.idx]
	var next := (zone + 1) % line.apexes.size()
	if _mistake_zone == next or _mistake_zone == zone:
		return
	var to_next := line.ds(me.s, line.s_at[line.apexes[next]])
	if to_next < 0.0:
		to_next += line.length
	if to_next < 170.0 and _rolled_zone != next:
		_rolled_zone = next
		if rng.randf() < skill.mistakes / float(line.apexes.size()):
			_mistake_zone = next
			_mistake_kind = rng.randi() % 3
			mistakes_made += 1


func _drive(delta: float, car: Car) -> void:
	var t := car.tuning
	var basis := car.global_transform.basis
	var fwd := -basis.z
	var right := basis.x
	var vel := car.linear_velocity
	var v := vel.length()
	var vf := vel.dot(fwd)
	var s := me.s
	evading = _evade(car) if skill.racecraft else 0.0
	var e := 0.0
	var psi := 0.0
	var track_ok := _track_plan(Vector2(car.global_position.x, car.global_position.z), Vector2(vel.x, vel.z), s)
	if track_ok:
		e = _track_e
		psi = _track_psi
	else:
		var path_d := _pv(plan_d, _old_d, s, me.d)
		var path_d_ahead := _pv(plan_d, _old_d, s + 2.0, path_d)
		e = me.d - path_d
		psi = me.heading_error - atan((path_d_ahead - path_d) / 2.0)
	var corner_load := clampf(absf(car.angular_velocity.y * v) / _limits.lateral(maxf(v, 1.0)), 0.0, 1.0)
	if evading != 0.0:
		var shift := lerpf(0.5, 0.2, clampf((corner_load - 0.4) / 0.4, 0.0, 1.0))
		var target_d := clampf(me.d + evading * shift, -line.wmax - 0.5, line.wmax + 0.5)
		e = lerpf(e, me.d - target_d, 1.0 - 0.6 * clampf((corner_load - 0.4) / 0.4, 0.0, 1.0))
		psi = lerpf(psi, me.heading_error, 0.5)
	lateral_error = e
	var preview := s + clampf(v * 0.12, 0.5, 8.0)
	var kappa := _pv(plan_k, _old_k, preview, line.sample(line.line_kappa, preview))
	var v_eff := maxf(v, 6.0)
	var w := skill.omega * clampf(_wref / v_eff, 0.6, 1.0)
	var k_e := w * w / (v_eff * v_eff)
	var k_psi := 2.0 * 1.0 * w / v_eff
	var kappa_des := kappa + clampf(k_e * e, -0.15, 0.15) + clampf(k_psi * psi, -0.25, 0.25)
	var yaw := car.angular_velocity.y
	var delta_left := atan(WHEELBASE * kappa_des) + 0.0012 * v * v * kappa_des + _kr * (v * kappa_des - yaw)
	var steer := -delta_left
	if v > 6.0 and vf > 0.0:
		var com := car.global_transform * car.center_of_mass
		var front_pos := car.global_transform * Vector3(0, 0, Car.AXLE_FRONT)
		var v_front := vel + car.angular_velocity.cross(front_pos - com)
		var theta_f := atan2(v_front.dot(right), maxf(v_front.dot(fwd), 0.5))
		var alpha := deg_to_rad(t.peak_slip_angle_deg) * skill.front_alpha
		steer = clampf(steer, theta_f - alpha, theta_f + alpha)
	var spd := v
	var lock := deg_to_rad(lerpf(t.max_steer_deg, t.high_speed_steer_deg, clampf(spd / t.steer_speed_ref, 0.0, 1.0)))
	var assist := 0.0
	if vf > 0.0:
		assist = t.countersteer_assist * clampf((spd - 5.0) / 10.0, 0.0, 1.0) * car.body_slip
	var want := clampf((steer - assist) / maxf(lock, 0.01), -1.0, 1.0)
	var sliding := absf(car.body_slip) > deg_to_rad(4.0) and signf(want - _steer) == signf(car.body_slip)
	_steer = move_toward(_steer, want, skill.steer_rate * delta * (2.0 if sliding else 1.0))
	car.input_steer = _steer
	var v_t := _pv(plan_v, _old_v, s, 10.0)
	if _vcap > 0.0:
		v_t = minf(v_t, _vcap)
	var look := maxf(v * 0.3, 3.0)
	var v_ahead := _pv(plan_v, _old_v, s + look, v_t)
	if _vcap > 0.0:
		v_ahead = minf(v_ahead, _vcap)
	var a_req := (v_ahead * v_ahead - v * v) / (2.0 * look) + 1.2 * (v_t - v)
	following = null
	car_yaw_rate = yaw
	if skill.follows:
		a_req = minf(a_req, _follow_accel(v, s))
	if _evade_lift and v > 8.0:
		a_req = minf(a_req, -2.5 * (1.0 - clampf((corner_load - 0.5) / 0.4, 0.0, 0.8)))
	target_speed = v_t
	var res := _limits.drag_k * v * v + _limits.rolling
	var throttle := 0.0
	var brake := 0.0
	var lat_demand := minf(absf(yaw * v), v * v * absf(kappa) + 2.0)
	var lat_load := clampf(absf(yaw * v) / _limits.lateral(v), 0.0, 1.0)
	var brake_gate := 0.9 + 3.0 * clampf((lat_load - 0.45) / 0.4, 0.0, 1.0)
	_braking = a_req < -res - (0.2 if _braking else brake_gate)
	if not _braking:
		var gear_ratio: float = t.gear_ratios[clampi(car.gear - 1, 0, t.gear_ratios.size() - 1)]
		var force := Car.torque_at(t, car.engine_rpm) * gear_ratio * t.final_drive * t.drivetrain_efficiency / Car.WHEEL_RADIUS
		var lat_now := clampf(absf(yaw * v) / (_limits.lateral(v) * skill.mu), 0.0, 1.0)
		var budget := _limits.accel(v) * sqrt(maxf(1.0 - lat_now * lat_now, 0.0)) + res + 0.4
		throttle = clampf(minf(a_req + res, budget) / maxf(force / car.mass, 0.5), 0.0, 1.0) * skill.accel
	else:
		brake = clampf((-a_req - res) / _limits.brake_full, 0.0, 1.0)
		var lat_use := clampf(lat_demand / _limits.lateral(v), 0.0, 1.0)
		var cap := _limits.braking(v) * maxf(1.0 - lat_use * lat_use, 0.0) * (1.0 - 0.3 * lat_use) / _limits.brake_full * 1.05
		brake = minf(brake, cap)
		if lat_load > 0.55:
			brake = minf(brake, 0.12 + (1.0 - lat_load) * 0.6)
	var peak_tan := tan(deg_to_rad(t.peak_slip_angle_deg))
	var rear := 0.0
	for i in [2, 3]:
		var wh: Car.Wheel = car.wheels[i]
		if wh.grounded:
			rear = maxf(rear, absf(tan(wh.slip_angle)) / peak_tan)
	if rear > skill.slip_ok:
		throttle *= clampf(1.0 - (rear - skill.slip_ok) * 3.0, 0.15, 1.0)
	if _mistake_kind == 1 and line.zone_of[me.idx] == _mistake_zone and line.ds(line.s_at[line.apexes[_mistake_zone]], me.s) > 0.0:
		throttle *= 0.45
	if rear > 0.75:
		brake *= clampf(1.0 - (rear - 0.75) * 2.5, 0.0, 1.0)
	var spin := maxf(car.wheels[2].slip_ratio, car.wheels[3].slip_ratio) / t.peak_slip_ratio
	if spin > 1.6:
		throttle *= clampf(1.0 - (spin - 1.6) * 0.5, 0.3, 1.0)
	if absf(car.speed) < 1.5 and brake > 0.0:
		brake = 0.0
	if car.gear < 0:
		throttle = 0.6
		brake = 0.0
	if car.hold:
		throttle = 0.35
		brake = 0.0
	car.input_throttle = throttle
	car.input_brake = brake


var car_yaw_rate := 0.0


func _follow_accel(v: float, s: float) -> float:
	var best := INF
	var nearest_gap := INF
	for o: Competitor in race.competitors:
		if o == me or o.idx < 0:
			continue
		var gap := line.ds(s, o.s)
		if gap <= 0.0 or gap > 70.0:
			continue
		var my_d := _plan_value(plan_d, o.s, me.d)
		var lat := absf(o.d - my_d)
		var lat_now := absf(o.d - me.d)
		if lat > CAR_WIDTH + 0.7 and lat_now > CAR_WIDTH + 0.7:
			continue
		var clear := gap - CAR_LENGTH
		if lat > CAR_WIDTH + 0.9 and o.v_s < 5.0:
			var creep := 3.0 + maxf(clear, 0.0) * 0.7
			best = minf(best, 1.5 * (creep - v))
			continue
		var v_o := maxf(o.v_s, 0.0)
		var v_o_future := v_o
		if o.driver != null and o.driver.active:
			v_o_future = minf(v_o, minf(o.driver.target_speed, o.driver._plan_value(o.driver.plan_v, o.s + v * 0.5, o.driver.target_speed)))
		else:
			v_o_future = minf(v_o, line.sample(line.line_v, o.s + v_o * 0.8) * maxf(o.pace, 0.5))
		var early := race.race_clock < 20.0
		var headway := (0.34 if o.is_player else 0.26) + (0.22 if early else 0.0)
		if o == attack_target and not early and not _in_braking_zone(v):
			headway = 0.14 if o.is_player else 0.08
		var cornering := clampf(absf(car_yaw_rate) * v / _limits.lateral(v), 0.0, 1.0)
		headway += (0.05 if o == attack_target else 0.18) * cornering
		var want_gap := 1.8 + v * headway
		if o.v_s < 2.0:
			want_gap = maxf(want_gap, 6.0)
			var v_cap := clampf((clear - 6.0) * 0.7, 0.0, 8.0 + maxf(clear - 20.0, 0.0) * 0.5)
			best = minf(best, 2.0 * (v_cap - v))
		var a := 1.2 * (clear - want_gap) + 1.6 * (v_o - v)
		var b := _limits.braking(v) * minf(skill.brake, 1.0) * 0.8
		v_o = v_o_future
		var v_safe := sqrt(maxf(v_o * v_o + 2.0 * b * maxf(clear - 1.0, 0.0), 0.0))
		if v > v_safe:
			a = minf(a, -(v * v - v_safe * v_safe) / (2.0 * maxf(clear, 1.0)) - 1.0)
		if gap < nearest_gap:
			nearest_gap = gap
			following = o
		best = minf(best, a)
	return best


func _evade(car: Car) -> float:
	for o: Competitor in race.competitors:
		if o == me or o.idx < 0:
			continue
		var gap := line.ds(me.s, o.s)
		if gap < -CAR_LENGTH or gap > CAR_LENGTH + 0.6:
			continue
		var lat := o.d - me.d
		var closing := -(o.v_d - me.v_d) * signf(lat)
		var room := absf(lat) - CAR_WIDTH
		if room > 3.0:
			continue
		var mine := -me.v_d * signf(lat)
		if (closing > 0.3 and room / closing < 1.0 and mine > 0.0) or room < 0.5:
			_evade_lift = gap > 0.5
			return -signf(lat)
	_evade_lift = false
	return 0.0


func _body_heading_error(car: Car) -> float:
	var f := Vector2(-car.global_transform.basis.z.x, -car.global_transform.basis.z.z)
	return atan2(f.dot(line.side2[me.idx]), f.dot(line.tan2[me.idx]))


func _recover(delta: float, car: Car) -> bool:
	if car.hold:
		return false
	var h := _body_heading_error(car)
	var v := _speed_now()
	if absf(h) < deg_to_rad(65.0) or v > 14.0:
		return false
	car.input_steer = move_toward(car.input_steer, -signf(h), skill.steer_rate * 2.0 * delta)
	if absf(h) > deg_to_rad(110.0):
		car.input_throttle = 0.0
		car.input_brake = 1.0 if absf(car.speed) > 1.5 else 0.0
	else:
		car.input_throttle = 0.35 if car.gear >= 0 else 0.6
		car.input_brake = 0.0
	plan_i0 = -1
	return true


func _watch_stuck(delta: float, car: Car) -> void:
	if car.hold or not race.racing:
		_stuck = 0.0
		return
	var facing_back := absf(_body_heading_error(car)) > deg_to_rad(110.0)
	var bad := _speed_now() < 2.0 or facing_back or absf(me.d) > RaceTrack.HALF_WIDTH + 18.0
	_stuck = _stuck + delta * (2.0 if facing_back else 1.0) if bad else maxf(_stuck - delta * 2.0, 0.0)
	if _stuck > STUCK_TIME:
		_stuck = 0.0
		race.rescue(me)
		plan_i0 = -1
