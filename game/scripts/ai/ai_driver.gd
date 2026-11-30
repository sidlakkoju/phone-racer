class_name AiDriver
extends RefCounted

enum Plan { D, V, K }

var me: Competitor
var race: RaceDirector
var skill: AiSkill
var active := true

var plan_lane := 5
var target_speed := 0.0
var lateral_error := 0.0
var following: Competitor
var defend_side := 0
var mode := "race"
var evading := 0.0
var mistake_zone := -1
var attack_target: Competitor
var pass_side := 0
var free_pace := 1.0
var passes_tried := 0
var passes_done := 0
var passes_aborted := 0
var mistakes_made := 0


func setup(competitor: Competitor, director: RaceDirector, ai_skill: AiSkill) -> void:
	me = competitor
	race = director
	skill = ai_skill


func plan_at(kind: Plan, s: float, fallback: float = NAN) -> float:
	return race.native.plan_at(me.id, kind, s, fallback)


func planned_d(s: float) -> float:
	return plan_at(Plan.D, s)
