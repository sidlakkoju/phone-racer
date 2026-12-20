extends RefCounted


static func prepare(window: Window) -> void:
	# Godot 4.8 starts headless at 64×64. Fit the pedal zones and map
	# injected touches at the project's design size before building the HUD.
	if DisplayServer.get_name() == "headless":
		DisplayServer.window_set_size(window.content_scale_size)
