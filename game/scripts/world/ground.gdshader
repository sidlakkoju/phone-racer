shader_type spatial;

#include "res://scripts/world/compat_color.gdshaderinc"
#include "res://scripts/world/meadow.gdshaderinc"

void fragment() {
	ALBEDO = meadow_color(world_pos.xz);
	ROUGHNESS = 0.95;
	SPECULAR = 0.0;  // like the grass in terrain.gdshader, or its edge shows
	COMPAT_ENCODE_OUTPUT
}
