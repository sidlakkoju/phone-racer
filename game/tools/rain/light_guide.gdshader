shader_type spatial;
render_mode cull_disabled;

// The Roadster's active covers reveal twelve separate LED modules on
// each side. Downstream of the original lamp controls, in local metres.
uniform int kind; // rear guide, daytime strip, low beam
uniform float power;
varying vec3 lamp;

void vertex() {
	lamp = VERTEX;
}

void fragment() {
	float x = abs(lamp.x);
	float center = kind == 0 ? 0.85473 : 0.46684;
	float half_width = kind == 0 ? 0.01072 : 0.00975;
	float cell = x / (kind == 0 ? 0.014 : 0.0247);
	if (kind == 2) {
		cell = (x - 0.57816) / 0.01198;
		center = 0.5932 + 0.000316 * cell;
		half_width = 0.0062;
	}
	// A smoked surround with a convex, polished outer face. The internal
	// ridges catch light from adjacent emitters along the light pipe.
	float h = (lamp.y - center) / half_width;
	float width = max(0.05, fwidth(h));
	float aa = max(0.035, fwidth(cell));
	float groove = abs(fract(cell) - 0.5);
	float led = (1.0 - smoothstep(0.41 - aa, 0.41 + aa, groove)) * (1.0 - smoothstep(0.45, 1.2, aa));
	float core = 1.0 - smoothstep(0.25 - 0.35 * width, 0.8 + 0.35 * width, abs(h));
	float fresnel = pow(1.0 - abs(dot(VIEW, NORMAL)), 3.0);
	float body = 0.17 + 0.83 * core;
	vec3 tint = kind == 0 ? vec3(1.0, 0.002, 0.0006) : vec3(0.77, 0.91, 1.0);
	vec3 up = normalize(mat3(VIEW_MATRIX * MODEL_MATRIX)[1]);
	NORMAL = normalize(NORMAL + up * (0.48 * clamp(h, -1.0, 1.0)));
	ALBEDO = tint * (kind == 0 ? 0.11 : 0.043);
	ROUGHNESS = 0.085;
	SPECULAR = 0.57;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.035;
	float intensity = kind == 0 ? (0.94 + 0.4 * led) : (0.46 + 0.38 * led);
	if (kind == 2) {
		intensity = 0.18 + 0.72 * led;
		body = mix(body, 0.19, smoothstep(0.0, 1.0, fresnel));
	}
	EMISSION = tint * power * intensity * body;
}
