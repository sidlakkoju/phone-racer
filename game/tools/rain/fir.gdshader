shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D twigs : source_color, filter_linear_mipmap;
uniform sampler2D coverage : filter_linear_mipmap;
uniform sampler2D bark : source_color, filter_linear_mipmap;

void fragment() {
	if (COLOR.a < 0.5) {
		ALBEDO = texture(bark, UV).rgb * vec3(0.36, 0.43, 0.48);
	} else {
		// Keep fine silhouettes intact as the branch recedes.
		float a = texture(coverage, UV, -0.5).r;
		if (a < 0.31) {
			discard;
		}
		ALBEDO = texture(twigs, UV).rgb * COLOR.rgb;
	}
	ROUGHNESS = 1.0;
}
