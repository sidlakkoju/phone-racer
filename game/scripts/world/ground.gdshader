shader_type spatial;

#include "res://scripts/world/compat_color.gdshaderinc"
#include "res://scripts/world/meadow.gdshaderinc"

void fragment() {
	ALBEDO = meadow_color(world_pos.xz);
	ROUGHNESS = 0.95;
	COMPAT_ENCODE_OUTPUT
}
