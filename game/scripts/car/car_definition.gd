class_name CarDefinition
extends Resource

@export var id := ""
@export var display_name := ""
@export var plain_name := ""
@export var factory_tuning: CarTuning
@export var model: PackedScene
@export var detailed_model_path := ""
@export var show_branding := true
@export var paints: Array[Color] = []
@export var paint_names: PackedStringArray = []


func model_scene() -> PackedScene:
	if detailed_model_path != "" and ResourceLoader.exists(detailed_model_path):
		var detailed := load(detailed_model_path) as PackedScene
		if detailed != null:
			return detailed
	return model


func name_shown() -> String:
	return display_name if show_branding or plain_name == "" else plain_name


func tuning_path() -> String:
	return "res://tuning/%s.tres" % id


func load_tuning() -> CarTuning:
	var path := tuning_path()
	if ResourceLoader.exists(path):
		var saved := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as CarTuning
		if saved != null and saved.car_id == id:
			return saved
	return factory_tuning.duplicate()


func paint(i: int) -> Color:
	return paints[posmod(i, paints.size())] if not paints.is_empty() else Color(0.75, 0.76, 0.78)


func paint_name(i: int) -> String:
	return paint_names[posmod(i, paint_names.size())] if not paint_names.is_empty() else ""
