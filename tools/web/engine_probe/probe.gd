extends Node


func _ready() -> void:
	var names := Array(ClassDB.get_class_list())
	names.sort()
	print("ENGINE_CLASSES " + ",".join(names))
