shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D twigs : source_color, filter_linear_mipmap;
uniform sampler2D coverage : filter_linear_mipmap;
uniform sampler2D bark : source_color, filter_linear_mipmap;
uniform sampler2D canopy : source_color, filter_linear_mipmap, repeat_disable;

varying vec3 tint;
varying float silver;
varying vec3 crown_normal;

void vertex() {
	tint = COLOR.rgb * INSTANCE_CUSTOM.rgb;
	silver = INSTANCE_CUSTOM.a * smoothstep(0.025, 0.16, VERTEX.y);
	// The crown faces outwards and up even on the back of a leaf cluster.
	vec3 radial = vec3(VERTEX.x, 0.24 + 0.32 * VERTEX.y, VERTEX.z);
	crown_normal = (VIEW_MATRIX * vec4(MODEL_NORMAL_MATRIX * radial, 0.0)).xyz;
}

void fragment() {
	if (COLOR.a < 0.25) {
		vec3 wood = texture(bark, UV).rgb;
		// Pale birch trunks with dark fissures, fading to brown near the roots.
		float strips = texture(bark, UV * vec2(0.28, 1.6)).g;
		vec3 pale = vec3(0.42, 0.39, 0.33) * smoothstep(0.028, 0.095, strips);
		ALBEDO = mix(wood * tint, pale, silver);
	} else {
		NORMAL = normalize(crown_normal);
		if (COLOR.a < 0.75) {
			// Keep the footprint inside a single crown in the woodland atlas.
			vec2 limit = vec2(12.0 / 2048.0, 12.0 / 1024.0);
			vec4 leaf = textureGrad(canopy, UV, clamp(0.68 * dFdx(UV), -limit, limit), clamp(0.68 * dFdy(UV), -limit, limit));
			// Keep the leafy part of the atlas without duplicating its trunk.
			leaf.a *= 1.0 - smoothstep(0.365, 0.454, UV.y);
			if (leaf.a < 0.42) {
				discard;
			}
			ALBEDO = leaf.rgb * tint;
		} else {
			if (texture(coverage, UV, -0.5).r < 0.38) {
				discard;
			}
			ALBEDO = texture(twigs, UV).rgb * tint;
		}
	}
	ROUGHNESS = 1.0;
}
