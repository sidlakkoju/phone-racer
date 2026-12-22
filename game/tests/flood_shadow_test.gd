extends SceneTree
## Run with a window. Two cars on the bridge share a flood grid cell with
## a third in the tunnel. Only the car on the lower road should shadow it.


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		print("flood_shadow_test: skipped (requires a window)")
		quit()
		return
	_run.call_deferred()


func _run() -> void:
	var cars := Image.create(3, 2, false, Image.FORMAT_RGBAF)
	cars.set_pixel(0, 0, Color(0, 6.5, 0, 0))
	cars.set_pixel(1, 0, Color(3, 6.5, 0, 0))
	cars.set_pixel(2, 0, Color(6, 0, 0, 0))
	for i in 3:
		cars.set_pixel(i, 1, Color(0, 1, 1.7, 3.2))
	var grid := Image.create(1, 1, false, Image.FORMAT_RG8)
	grid.set_pixel(0, 0, Color(7.0 / 255.0, 0, 0))
	var car_tex := ImageTexture.create_from_image(cars)
	var grid_tex := ImageTexture.create_from_image(grid)
	RenderingServer.global_shader_parameter_set("flood_cars", car_tex)
	RenderingServer.global_shader_parameter_set("flood_grid", grid_tex)
	RenderingServer.global_shader_parameter_set("flood_tint", Vector4(1, 1, 1, 3))

	# Red measures contact, green measures the projected shadow. The two
	# bridge cars must not use up the two slots for lamp occlusion.
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """
shader_type canvas_item;
#include "res://scripts/world/flood.gdshaderinc"
void fragment() {
	vec3 p = vec3(UV.x < 0.5 ? 0.0 : 6.0, 0.0, 0.0);
	vec4 a, b, da, db;
	float contact = flood_shadow(p, ivec2(0), a, b, da, db);
	float lamp = a.y > -1e5 ? flood_car_occ(p, vec3(0.0, 1.0, 0.0), a, da) : 1.0;
	COLOR = vec4(contact, lamp, 0.0, 1.0);
}
"""
	var rect := ColorRect.new()
	rect.material = mat
	root.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var quarter := image.get_size() / Vector2i(4, 2)
	var clear := image.get_pixelv(quarter)
	var shaded := image.get_pixelv(quarter * Vector2i(3, 1))
	var ok := clear.r > 0.98 and clear.g > 0.98 and shaded.r < 0.8 and shaded.g < 0.5
	print("flood_shadow_test: ", "passed" if ok else "FAILED", " under bridge ", clear, " under car ", shaded)
	quit(0 if ok else 1)
