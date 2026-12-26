shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform float now = 0.0;
uniform float fade_seconds = 90.0;
// Sand at the bottom of a rut, dry and damp.
uniform vec3 rut_dry : source_color = vec3(0.60, 0.53, 0.44);
uniform vec3 rut_damp : source_color = vec3(0.36, 0.31, 0.25);
uniform vec3 rubber : source_color = vec3(0.02, 0.02, 0.022);

varying vec4 custom;

void vertex() {
	custom = INSTANCE_CUSTOM;
}

void fragment() {
	float age = max(now - custom.x, 0.0);
	float life = 1.0 - smoothstep(fade_seconds * 0.35, fade_seconds, age);
	float across = abs(UV.x - 0.5) * 2.0;
#ifdef GROUND_AA
	// The tread grooves fade before a pixel spans half of one (GROUND_AA: see
	// env_common.gdshaderinc).
	float grooves = 0.75 + 0.25 * sin(UV.x * 40.0 + custom.z * 6.28) * (1.0 - smoothstep(0.8, 2.0, fwidth(UV.x * 40.0)));
#else
	float grooves = 0.75 + 0.25 * sin(UV.x * 40.0 + custom.z * 6.28);
#endif
	float edge = 1.0 - smoothstep(0.65, 1.0, across);
	ALBEDO = rubber;
	ROUGHNESS = 0.88;
	SPECULAR = 0.2;
	ALPHA = clamp(custom.y * 0.8, 0.0, 0.85) * life * edge * grooves;
	if (custom.w > 0.5) {
		// A rut (custom.w is 1 plus how damp the sand is): the sun picks out its walls and
		// the bars of the tread.
		float x = UV.x * 2.0 - 1.0;
		float wall = smoothstep(0.45, 0.72, across) * (1.0 - smoothstep(0.80, 1.0, across));
		float near = 1.0 - smoothstep(0.25, 0.7, fwidth(UV.x) * 3.0);
		float bars = sin(UV.y * 25.0 + custom.z * 6.28 + across * 3.0) * near * (1.0 - smoothstep(0.4, 0.62, across));
		vec3 tilt = TANGENT * (-sign(x) * wall * 1.1) + BINORMAL * bars * 0.35;
		NORMAL = normalize(NORMAL + tilt * custom.y);
		ALBEDO = mix(rut_dry, rut_damp, clamp(custom.w - 1.0, 0.0, 1.0)) * (1.0 - 0.22 * (1.0 - smoothstep(0.3, 0.8, across)) + 0.07 * bars);
		ROUGHNESS = 1.0;
		SPECULAR = 0.1;
		ALPHA = clamp(custom.y * 1.1, 0.0, 0.85) * life * (1.0 - smoothstep(0.78, 1.0, across));
	}
}
