shader_type spatial;
// The GT3 bumper covers both moving front planes. Draw their duct in
// translucent charcoal behind them, with a light rim along the opening.
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_back, fog_disabled;
uniform bool housing = false;

void fragment() {
	float light = clamp(dot(NORMAL, normalize(vec3(-0.4, 0.8, 0.55))), 0.0, 1.0);
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	if (housing) {
		ALBEDO = vec3(0.015 + 0.06 * light + 0.38 * edge);
		ALPHA = 0.54;
	} else {
		ALBEDO = mix(vec3(0.27, 0.12, 0.025), vec3(1.0, 0.92, 0.74), light) + 0.32 * edge;
		ALPHA = 0.92;
	}
}
