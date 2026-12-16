shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled;

// A soft sheet aligned with the exhaust, facing the eye around the nozzle axis.
void vertex() {
	vec3 axis = MODELVIEW_MATRIX[2].xyz;
	vec3 side = cross(axis, MODELVIEW_MATRIX[3].xyz);
	side = length(side) < 0.001 ? MODELVIEW_MATRIX[0].xyz : normalize(side);
	float width = 0.09 + 0.18 * UV.y * length(axis);
	vec3 p = MODELVIEW_MATRIX[3].xyz + axis * UV.y + side * width * (2.0 * UV.x - 1.0);
	POSITION = PROJECTION_MATRIX * vec4(p, 1.0);
}

void fragment() {
	float t = UV.y;
	float x = UV.x * 2.0 - 1.0;
	float flow = t * 34.0 - TIME * 25.0;
	float ripple = sin(flow + x * 3.0) * sin(flow * 1.53 - x * 4.0);
	float radius = abs(x + 0.10 * t * ripple);
	float mist = exp(-4.5 * radius * radius) * (1.0 + 0.22 * ripple);
	float core = exp(-18.0 * x * x - 6.0 * t);
	ALBEDO = mix(vec3(0.78, 0.87, 0.96), vec3(1.0), core);
	ALPHA = (0.68 * mist + 0.30 * core) * pow(1.0 - t, 1.6);
}
