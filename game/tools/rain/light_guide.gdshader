shader_type spatial;
render_mode cull_disabled;

// The light bars run continuously. Only the concealed headlamps
// have separate emitters, which are already modeled in the GLB.
uniform int kind; // rear guide, daytime strip, low beam
uniform float power;
varying vec3 lamp;

void vertex() {
	lamp = VERTEX;
}

void fragment() {
	float center = kind == 0 ? 0.85473 : 0.46684;
	float half_width = kind == 0 ? 0.01072 : 0.00975;
	float intensity = kind == 0 ? 1.24 : 0.68;
	if (kind == 2) {
		center = 0.5932 + 0.0264 * (abs(lamp.x) - 0.57816);
		half_width = 0.0062;
	}
	// A smoked surround with a convex, polished outer face.
	float h = (lamp.y - center) / half_width;
	float width = max(0.05, fwidth(h));
	float core = 1.0 - smoothstep(0.25 - 0.35 * width, 0.8 + 0.35 * width, abs(h));
	float body = 0.12 + 0.88 * core;
	if (kind == 0) {
		// End the illuminated ribbon inside the fixed carbon wing returns.
		float edge = abs(lamp.x) - 0.764;
		float aa = max(fwidth(lamp.x), 0.0005);
		body *= 1.0 - smoothstep(-aa, aa, edge);
	}
	if (kind == 2) {
		float fresnel = pow(1.0 - abs(dot(VIEW, NORMAL)), 3.0);
		body = mix(body, 0.19, smoothstep(0.0, 1.0, fresnel));
	}
	vec3 tint = kind == 0 ? vec3(1.0, 0.002, 0.0006) : vec3(0.77, 0.91, 1.0);
	vec3 up = normalize(mat3(VIEW_MATRIX * MODEL_MATRIX)[1]);
	NORMAL = normalize(NORMAL + up * (0.48 * clamp(h, -1.0, 1.0)));
	ALBEDO = tint * (kind == 0 ? 0.11 : 0.043);
	ROUGHNESS = 0.085;
	SPECULAR = 0.57;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.035;
	EMISSION = tint * power * intensity * body;
}
