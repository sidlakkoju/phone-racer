shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_back, shadows_disabled;

#include "res://scripts/world/compat_color.gdshaderinc"

PER_OBJECT float drl_energy = 0.0;
PER_OBJECT float beam_energy = 0.0;

float disc(vec2 p, vec2 c, float r) {
	return 1.0 - smoothstep(r * 0.7, r, length(p - c));
}

void fragment() {
	vec2 p = (UV - 0.5) * 0.16;
	float d = disc(p, vec2(-0.036, -0.036), 0.016) + disc(p, vec2(0.036, -0.036), 0.016) + disc(p, vec2(-0.036, 0.036), 0.016) + disc(p, vec2(0.036, 0.036), 0.016);
	float proj = disc(p, vec2(0.0), 0.022);
	ALBEDO = srgb_out(vec3(0.96, 0.98, 1.0) * (d * drl_energy + proj * beam_energy));
}
