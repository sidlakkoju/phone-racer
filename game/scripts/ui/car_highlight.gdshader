shader_type spatial;
// Drawn over a car part the cursor is on (CarControls): a soft fill and a
// brighter rim, added on top of the part's own shading.
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

instance uniform float pick_glow = 0.0;
uniform vec3 tint : source_color = vec3(0.78, 0.86, 1.0);

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - facing, 2.5);
	ALBEDO = tint * pick_glow * (0.07 + 0.55 * rim);
}
