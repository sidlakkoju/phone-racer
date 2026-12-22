shader_type spatial;
render_mode cull_disabled, specular_disabled;

global uniform float world_time;
uniform sampler2D twigs : source_color, filter_linear_mipmap;
uniform sampler2D coverage : filter_linear_mipmap;
uniform sampler2D bark : source_color, filter_linear_mipmap;
uniform sampler2D canopy : source_color, filter_linear_mipmap, repeat_disable;

varying vec3 tint;
varying float silver;
varying vec3 crown_normal;

void vertex() {
	// Model scales vary by tree. Apply the gust in tree space so the
	// displacement stays proportional to the height of each exposed tip.
	vec2 base = MODEL_MATRIX[3].xz;
	float h = max(0.0, VERTEX.y);
	float gust = dot(base, vec2(0.15, -0.19)) - 1.8 * world_time;
	float motion = h * h * (0.0025 * sin(gust) + 0.00093 * sin(gust * 2.19));
	if (COLOR.a > 0.25) {
		motion += h * 0.00087 * sin(4.6 * world_time + dot(base, vec2(0.8)) + h * 18.0);
	}
	VERTEX.xz += motion * vec2(0.62, -0.78) * mat2(normalize(MODEL_MATRIX[0].xz), normalize(MODEL_MATRIX[2].xz));
	tint = COLOR.rgb * INSTANCE_CUSTOM.rgb;
	silver = INSTANCE_CUSTOM.a * smoothstep(0.025, 0.16, VERTEX.y);
	// Use the envelope of the whole crown, softened by a small amount
	// of the individual twig orientation, instead of a flat sheet normal.
	vec3 radial = vec3(VERTEX.x, 0.05 + 0.41 * VERTEX.y, VERTEX.z);
	crown_normal = (VIEW_MATRIX * vec4(MODEL_NORMAL_MATRIX * radial, 0.0)).xyz;
}

void fragment() {
	if (COLOR.a < 0.25) {
		vec3 wood = texture(bark, UV).rgb;
		// Pale birch trunks with dark fissures, fading to brown near the roots.
		float strips = texture(bark, UV * vec2(0.28, 1.6)).g;
		vec3 pale = vec3(0.36, 0.34, 0.31) * smoothstep(0.035, 0.127, strips);
		ALBEDO = mix(wood * tint, pale, silver);
		BACKLIGHT = vec3(0.0);
	} else {
		NORMAL = normalize(normalize(crown_normal) + 0.19 * NORMAL);
		if (COLOR.a < 0.75) {
			// Keep the footprint inside a single crown in the woodland atlas.
			vec2 limit = vec2(12.0 / 2048.0, 12.0 / 1024.0);
			vec4 leaf = textureGrad(canopy, UV, clamp(0.65 * dFdx(UV), -limit, limit), clamp(0.65 * dFdy(UV), -limit, limit));
			// Keep the leafy part of the atlas without duplicating its trunk.
			leaf.a *= 1.0 - smoothstep(0.315, 0.388, UV.y);
			if (leaf.a < 0.52) {
				discard;
			}
			ALBEDO = leaf.rgb * tint;
		} else {
			if (texture(coverage, UV, -0.5).r < 0.33) {
				discard;
			}
			ALBEDO = texture(twigs, UV).rgb * tint;
		}
		BACKLIGHT = ALBEDO * vec3(0.85, 0.97, 0.48);
	}
	ROUGHNESS = 1.0;
}
