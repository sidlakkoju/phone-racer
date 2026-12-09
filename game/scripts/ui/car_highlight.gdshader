shader_type spatial;
// Drawn over a car part the cursor is on (CarControls): a cool blue wash that
// thickens towards the part's outline, blended over its paint so it shows on a
// white car in full sun as well as on a black one at night.
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

#include "res://scripts/world/compat_color.gdshaderinc"

PER_OBJECT float pick_glow = 0.0;
uniform vec3 tint : source_color = vec3(0.32, 0.62, 1.0);

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - facing, 2.0);
	ALBEDO = tint;
	ALPHA = clamp(pick_glow * (0.3 + 0.3 * rim), 0.0, 1.0);
}
