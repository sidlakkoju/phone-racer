shader_type spatial;
// In direct sunlight, projecting a spray onto its neighbour produces
// black wedges. Use the baked sky visibility inside each spray instead.
// The trees still cast shadows on the ground and the circuit.
#ifdef DRY_CROWN
render_mode cull_disabled, shadows_disabled;
#else
render_mode cull_disabled;
#endif

// Young broadleaf, needle, and bark surfaces share a draw for each
// instanced species. Vertex alpha identifies the source atlas.
uniform sampler2D canopy : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D bark : source_color, filter_linear_mipmap;
uniform float wet = 0.0;

varying vec3 tint;
varying vec3 envelope;
varying float exposed;
varying float birch;

void vertex() {
	vec2 root = MODEL_MATRIX[3].xz;
	float height = clamp(VERTEX.y, 0.0, 1.0);
	float flex = height * height;
	// Wind travels with the circuit flags. A branch twists faster than
	// its trunk and moves most at the outer, sunlit end.
	vec2 wind = vec2(0.62, -0.78);
	float phase = 0.24 * dot(root, wind) - TIME * 1.8;
	float bend = flex * (sin(phase) + 0.34 * sin(phase * 2.28));
	exposed = clamp(0.72 * height + 0.85 * length(VERTEX.xz), 0.0, 1.0);
	if (COLOR.a > 0.25) {
		float twitch = dot(root, vec2(0.47, 0.89)) + dot(VERTEX, vec3(8.0, 14.0, 9.0));
		bend += 0.31 * exposed * sin(5.8 * TIME + twitch);
	}
	vec2 local_wind = wind * mat2(normalize(MODEL_MATRIX[0].xz), normalize(MODEL_MATRIX[2].xz));
	VERTEX.xz += local_wind * (0.0026 + 0.0017 * wet) * bend;

	// Light the volume occupied by an outer spray, independent of
	// which side of the leaf is facing the camera.
	vec3 radial = vec3(VERTEX.x, 0.072 + 0.33 * height, VERTEX.z);
	envelope = mat3(VIEW_MATRIX) * MODEL_NORMAL_MATRIX * radial;
	birch = INSTANCE_CUSTOM.a * smoothstep(0.04, 0.29, height);
	tint = COLOR.rgb * INSTANCE_CUSTOM.rgb;
}

void fragment() {
	if (COLOR.a < 0.25) {
		vec3 wood = texture(bark, UV).rgb;
		float fleck = texture(bark, UV * vec2(0.29, 1.6)).g;
		vec3 silver = vec3(0.36, 0.33, 0.29) * smoothstep(0.044, 0.139, fleck);
		ALBEDO = mix(wood * vec3(0.66, 0.69, 0.71), silver, birch);
		ALBEDO *= 1.0 - 0.29 * wet;
		ROUGHNESS = 0.92 - 0.2 * wet;
		SPECULAR = 0.14;
	} else {
		// Preserve small gaps at the tips. Limit minification so no mip
		// contains the neighbouring branch from the atlas.
		vec2 limit = vec2(10.0 / 2048.0);
		vec4 leaf = textureGrad(canopy, UV, clamp(0.72 * dFdx(UV), -limit, limit), clamp(0.72 * dFdy(UV), -limit, limit));
		if (leaf.a < 0.43) {
			discard;
		}
		float tip = smoothstep(0.035, 0.18, leaf.g);
		NORMAL = normalize(normalize(envelope) + mix(0.10, 0.26, wet) * NORMAL);
		vec3 top = mix(vec3(1.07, 1.05, 1.05), vec3(1.31, 1.27, 1.15), wet);
		vec3 light = mix(vec3(0.61, 0.73, 0.79), top, exposed);
		ALBEDO = leaf.rgb * tint * light * mix(vec3(1.0), vec3(0.72, 0.81, 0.88), wet);
		BACKLIGHT = ALBEDO * vec3(1.02, 1.21, 0.68) * mix(0.23 + 0.47 * exposed, 0.47 + 0.74 * exposed, wet);
		ROUGHNESS = 0.85 - 0.21 * tip - wet * (0.15 * exposed + 0.23 * tip);
		SPECULAR = 0.17 + 0.34 * wet * tip;
	}
}
