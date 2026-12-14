shader_type spatial;
render_mode unshaded, cull_disabled;

// Softbox reflections in view space keep the silhouette readable during orbit.
uniform float finish = 1.0;
uniform bool grid = false;
uniform vec3 lamp : source_color = vec3(0.0);
varying vec3 point;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 r = reflect(-VIEW, n);
	float rim = pow(1.0 - clamp(abs(dot(n, VIEW)), 0.0, 1.0), 3.0);
	float key = smoothstep(0.22, 0.94, r.y);
	float strip = 1.0 - smoothstep(0.0, 0.095, abs(r.y - 0.36 + 0.13 * r.x));
	float edge = 1.0 - smoothstep(0.0, 0.055, abs(r.y + 0.29 + 0.1 * r.x));
	float light = 0.001 + finish * (0.003 + key * (0.025 + 0.28 * pow(abs(r.x), 3.0)) + strip * 0.12 + edge * 0.036 + 1.05 * rim);
	if (grid) {
		vec3 coord = point * 9.0;
		vec3 d = abs(fract(coord - 0.5) - 0.5) / max(fwidth(coord), vec3(0.001));
		float wire = 1.0 - smoothstep(0.0, 0.82, min(min(d.x, d.y), d.z));
		light += wire * 0.010;
	}
	ALBEDO = vec3(0.92, 0.95, 1.0) * light + lamp;
}
