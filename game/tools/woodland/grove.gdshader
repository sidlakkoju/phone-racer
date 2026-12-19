shader_type spatial;
render_mode cull_disabled;

// The high part of the alpha range carries the light reaching each
// branch. RGB encodes an outward normal for its curved leaf cluster.
uniform sampler2D canopy : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D bark : source_color, filter_linear_mipmap;
uniform float wet = 0.0;

varying vec3 tint;
varying float exposed;
varying float birch;
varying float translucency;
varying float facing;

void vertex() {
	vec2 root = MODEL_MATRIX[3].xz;
	float height = clamp(VERTEX.y, 0.0, 1.0);
	float flex = height * height;
	vec2 wind = vec2(0.62, -0.78);
	// Each tree grows towards a slightly different gap in the canopy.
	// Angular sway and growth follow the same stiffness curve.
	vec2 lean = fract(root * vec2(0.324, 0.213)) - 0.5;
	VERTEX.xz += lean * (0.13 * flex);
	float phase = 0.24 * dot(root, wind) - TIME * 1.8;
	float bend = flex * (sin(phase) + 0.34 * sin(phase * 2.28));
	exposed = clamp(0.6 * height + 1.12 * length(VERTEX.xz), 0.0, 1.0);
	facing = 1.0;
	if (COLOR.a > 0.25) {
		// Face each leaf against its own sight line. A camera pan
		// around a fixed eye must leave coverage unchanged.
		vec3 sight = PROJECTION_MATRIX[3].w > 0.5 ? vec3(0.0, 0.0, 1.0)
			: normalize((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
		facing = abs(dot(normalize(MODELVIEW_NORMAL_MATRIX * NORMAL), sight));
		float twitch = dot(root, vec2(0.47, 0.89)) + dot(VERTEX, vec3(8.0, 14.0, 9.0));
		bend += 0.37 * exposed * sin(5.8 * TIME + twitch);
		// Local branch curvature and the tree's outer envelope both
		// contribute to lighting, even for the reverse of a leaf.
		vec3 radial = normalize(vec3(VERTEX.x, 0.06 + 0.27 * height, VERTEX.z));
		NORMAL = normalize((COLOR.rgb * 2.0 - 1.0) + radial * 1.27 + vec3(0.0, 0.30, 0.0));
	}
	vec2 local_wind = wind * mat2(normalize(MODEL_MATRIX[0].xz), normalize(MODEL_MATRIX[2].xz));
	VERTEX.xz += local_wind * (0.0032 + 0.0021 * wet) * bend;
	birch = INSTANCE_CUSTOM.a * smoothstep(0.04, 0.29, height);
	tint = (COLOR.a - 0.27) * 2.0 * INSTANCE_CUSTOM.rgb;
}

void fragment() {
	translucency = 0.0;
	if (COLOR.a < 0.25) {
		vec3 wood = texture(bark, UV).rgb;
		float fleck = texture(bark, UV * vec2(0.29, 1.6)).g;
		vec3 silver = vec3(0.36, 0.33, 0.29) * smoothstep(0.044, 0.139, fleck);
		ALBEDO = mix(wood * vec3(0.66, 0.69, 0.71), silver, birch);
		ALBEDO *= 1.0 - 0.29 * wet;
		ROUGHNESS = 0.92 - 0.2 * wet;
		SPECULAR = 0.14;
	} else {
		// Limit the footprint to the active atlas cell at distance.
		vec2 limit = vec2(10.0 / 2048.0);
		vec4 leaf = textureGrad(canopy, UV, clamp(0.62 * dFdx(UV), -limit, limit), clamp(0.62 * dFdy(UV), -limit, limit));
		// Cull compressed streaks on edge-on sprays gradually, by
		// reducing leaf coverage near a grazing angle.
		float coverage = smoothstep(0.014, 0.197, facing);
		if (leaf.a * coverage < 0.46) {
			discard;
		}
		if (!FRONT_FACING) {
			NORMAL = -NORMAL;
		}
		float tip = smoothstep(0.036, 0.143, leaf.g);
		vec3 light = mix(vec3(0.52, 0.65, 0.77), vec3(1.13, 1.06, 1.01), exposed);
		vec3 shade = mix(vec3(0.66, 0.76, 0.89), vec3(1.18, 1.13, 1.12), tip);
		ALBEDO = leaf.rgb * tint * light * shade * mix(vec3(1.0), vec3(0.75, 0.84, 0.89), wet);
		translucency = (0.16 + tip * 0.84) * (0.34 + exposed * 0.66);
		ROUGHNESS = 0.85 - 0.21 * tip - wet * (0.15 * exposed + 0.23 * tip);
		SPECULAR = 0.11 + 0.24 * wet * tip;
	}
}

void light() {
	float n = dot(NORMAL, LIGHT);
	float through = max(-dot(VIEW, LIGHT), 0.0);
	float wrap = max(0.0, n + 0.19) * 0.84;
	float scatter = (0.17 + 0.86 * through * through) * translucency;
	vec3 transmitted = vec3(1.12, 1.04, 0.58) * scatter;
	// Diffuse skylight filters through several layers of needles.
	float shade = LIGHT_IS_DIRECTIONAL ? mix(ATTENUATION, 1.0, 0.36 + 0.16 * translucency) : ATTENUATION;
	DIFFUSE_LIGHT += (wrap + transmitted) * (LIGHT_COLOR * (shade / PI));
	// Wet exposed leaves catch a broad silvery glint.
	float glint = pow(max(0.0, dot(normalize(VIEW + LIGHT), NORMAL)), 16.0);
	SPECULAR_LIGHT += LIGHT_COLOR * (0.047 * wet * translucency * glint * ATTENUATION);
}
