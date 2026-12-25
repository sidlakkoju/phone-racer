extends CanvasLayer
## The desktop main scene. Loading the game used to hold the engine's still splash
## until the first garage frame, several seconds that looked like a hang. This draws
## the same picture with a spinner, builds the circuit on a worker the way a track
## change does (DriveScene.rebuild_for_track), then hands over to the game.
##
## Keep game classes out of the types here. Naming one compiles its scripts before
## this scene can draw its first frame.

const DRIVE := "res://scenes/drive.tscn"

@onready var _status: Control = $Status


func _ready() -> void:
	var tree := get_tree()
	if DisplayServer.get_name() == "headless":
		# Nothing to watch. Let scripted starts reach the game in a frame.
		await tree.process_frame
		_enter(_new_drive(load(DRIVE)))
		return
	await RenderingServer.frame_post_draw
	ResourceLoader.load_threaded_request(DRIVE)
	while ResourceLoader.load_threaded_get_status(DRIVE) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await tree.process_frame
	var drive := _new_drive(ResourceLoader.load_threaded_get(DRIVE))
	await drive.prebuild()
	await tree.process_frame
	_enter(drive)
	# Stay up over the first two garage draws, which compile its shaders.
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	queue_free()


func _new_drive(scene: PackedScene) -> Node:
	var drive := scene.instantiate()
	drive.open_menu = 1
	return drive


func _enter(drive: Node) -> void:
	var tree := get_tree()
	tree.root.add_child(drive)
	tree.current_scene = drive
	if DisplayServer.get_name() == "headless":
		queue_free()
