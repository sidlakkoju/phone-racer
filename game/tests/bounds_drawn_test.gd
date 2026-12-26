extends "res://tests/bounds_test.gd"

## bounds_test on a drawn figure eight, which has a crossing.


func setup() -> void:
	RaceTrack.sketch_stroke = preload("res://tests/user_tracks_test.gd").figure_eight()
