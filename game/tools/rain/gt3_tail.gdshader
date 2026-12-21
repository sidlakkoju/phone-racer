shader_type spatial;
render_mode cull_disabled;

// The HD GT3 RS has two rows of vertices on its 36 mm running light.
// At a distance the outer row can cross a pixel on alternate TAA samples.
uniform float power;
varying float across;
varying float ratio;

void vertex() {
	float depth = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
	float pixel = 2.0 * depth / (VIEWPORT_SIZE.y * abs(PROJECTION_MATRIX[1][1]));
	// Cover up to five pixels, clearing the recess at the lens edges.
	float pad = clamp(2.5 * pixel - 0.018, 0.0, 0.03);
	across = VERTEX.y > 0.76 ? 1.0 : -1.0;
	VERTEX.y += pad * across;
	VERTEX.z += pad;
	ratio = 0.018 / (0.018 + pad);
}

void fragment() {
	// A narrow continuous light guide inside the full smoked lens. Widen
	// the filter with distance while conserving the integrated brightness.
	float half_width = 0.34 * ratio;
	float aa = min(0.65, 0.5 * fwidth(across) + 0.035);
	float core = clamp((half_width - abs(across) + aa) / (2.0 * aa), 0.0, 1.0);
	core = min(core, half_width / aa);
	float halo = 1.0 - smoothstep(0.0, 1.0, abs(across));
	ALBEDO = mix(vec3(0.011, 0.004, 0.005), vec3(0.17, 0.002, 0.002), halo);
	ROUGHNESS = 0.19;
	EMISSION = vec3(1.0, 0.0023, 0.0012) * power * (core + 0.12 * ratio * halo);
}
