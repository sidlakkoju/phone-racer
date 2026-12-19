shader_type sky;

uniform sampler2D forest : filter_linear_mipmap, repeat_enable;
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;

void sky() {
	// The panorama's nearby trunks belong in the lighting, not on the horizon.
	if (AT_CUBEMAP_PASS) {
		COLOR = textureLod(forest, SKY_COORDS, 0.0).rgb * vec3(0.78, 0.91, 1.05);
	} else {
		vec2 uv = EYEDIR.xz * 0.12 / (0.24 + max(EYEDIR.y, 0.0));
		vec4 cloud = texture(clouds, uv);
		float soft = 0.45 * cloud.r + 0.23 * cloud.g + 0.07 * cloud.a;
		COLOR = vec3(1.32, 1.44, 1.55) * (1.45 - soft - 0.42 * EYEDIR.y);
	}
}
