shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, fog_disabled;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform float cut = -1000.0;
uniform bool use_custom = false;

varying float along;

void vertex() {
	along = use_custom ? INSTANCE_CUSTOM.x : UV.x;
}

vec3 to_linear(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, step(c, vec3(0.04045)));
}

void fragment() {
	ALBEDO = srgb_out(to_linear(COLOR.rgb));
	// Fades in over the 3 m after the cut.
	ALPHA = COLOR.a * clamp((along - cut) / 3.0, 0.0, 1.0);
}
