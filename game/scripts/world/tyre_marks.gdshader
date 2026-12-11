shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform float now = 0.0;
uniform float fade_seconds = 90.0;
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
}
