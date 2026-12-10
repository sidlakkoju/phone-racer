extends SceneTree
## Writes the web version's home-screen icons from the iOS app icon (tools/build_web.sh):
##   godot --headless --script web_icons.gd -- <icon_ios.png> <out dir>
## index.apple-touch-icon.png (180 px, which iOS uses for Add to Home Screen) replaces
## the one the export makes from the macOS icon, whose own rounded square and margin
## would sit inside iOS's. icon-192.png and icon-512.png are for manifest.webmanifest.


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var source := Image.load_from_file(args[0])
	if source == null:
		push_error("web_icons: can't read %s" % args[0])
		quit(1)
		return
	for size: int in [180, 192, 512]:
		var icon := source.duplicate() as Image
		icon.resize(size, size, Image.INTERPOLATE_LANCZOS)
		var name := "index.apple-touch-icon.png" if size == 180 else "icon-%d.png" % size
		icon.save_png(args[1].path_join(name))
	quit()
