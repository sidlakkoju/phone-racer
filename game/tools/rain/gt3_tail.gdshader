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
	// Redistribute the same light over a soft edge. The original face
	// and brightness are unchanged when the lens fills five pixels.
	float profile = 1.0 - smoothstep(0.0, 1.0, abs(across));
	float coverage = mix(1.0, 1.75 * ratio * profile, smoothstep(0.0, 0.44, 1.0 - ratio));
	ALBEDO = vec3(0.21404, 0.001548, 0.001548);
	ROUGHNESS = 0.2;
	EMISSION = vec3(1.0, 0.002322, 0.00116) * power * coverage;
}
