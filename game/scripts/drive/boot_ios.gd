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
	# Drive has now selected the graphics tier, including texture filtering.
	if not Graphics.software_gl():
		prewarm_rain()
	# Keep the logo over the first render while the lighting settles.
	await RenderingServer.frame_post_draw
	queue_free()


## Dynamically defined variants aren't in the export's Metal shader cache.
## Request their renderer handles before the first tap on Lighting.
static func prewarm_rain() -> void:
	for shader in TrackSurfaces.pavement_shaders(true, Graphics.far_shadow_define(not Graphics.flood)):
		shader.get_rid()
	Graphics.shader("res://scripts/rain/spray.gdshader", false, "PORTABLE_RAIN").get_rid()
	Graphics.shader("res://scripts/rain/droplets.gdshader", false, "PORTABLE_RAIN").get_rid()
	preload("res://scripts/rain/helmet.gdshader").get_rid()
	preload("res://scripts/rain/blade.gdshader").get_rid()
	preload("res://scripts/rain/gt3_blades.gdshader").get_rid()
