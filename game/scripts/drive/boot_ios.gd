extends CanvasLayer

## Godot Mobile learns that scaled 3D needs a separate post pass on the first
## render. Draw a tiny empty world behind the splash first, so loading the
## course doesn't compile pipelines for an unscaled pass we never use.
func _ready() -> void:
	await RenderingServer.frame_post_draw
	# Pay the procedural mesh cost while the splash is up, before a tap
	# in Lighting or the first camera cut needs the driver.
	preload("res://scripts/rain/driver.gd").prewarm()
	await get_tree().process_frame
	# Enter before this frame's process tick so the menu camera and UI are
	# in place on the first visible frame.
	var tree := get_tree()
	var drive: DriveScene = load("res://scenes/drive.tscn").instantiate()
	drive.open_menu = 1
	tree.root.add_child(drive)
	tree.current_scene = drive
	# Keep the logo over the first render while the lighting settles.
	await RenderingServer.frame_post_draw
	queue_free()
