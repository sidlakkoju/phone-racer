shader_type sky;

uniform sampler2D forest : filter_linear_mipmap, repeat_enable;
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;

uniform bool sunbreak;
uniform sampler2D horizon : filter_linear, repeat_enable;
uniform vec3 to_sun;

// The sun behind the cloud peaks at (0.598, 0.481) in the HDR capture.
// Tilt the panorama into place in a frame defined by the directional light.
vec3 clearing(vec3 ray) {
	vec3 across = normalize(cross(to_sun, vec3(0, 1, 0)));
	vec3 up = cross(across, to_sun);
	float height = asin(clamp(dot(ray, up), -1.0, 1.0));
	vec2 uv = vec2(0.59765 + atan(dot(ray, across), dot(ray, to_sun)) / TAU,
			clamp(0.48145 - height / PI, 0.0, 0.499));
	vec3 cloud = textureLod(horizon, uv, 0.0).rgb;
	float cone = max(0.0, dot(ray, to_sun));
	return cloud * vec3(1.16, 1.09, 1.02)
			+ vec3(2.7, 1.29, 0.48) * pow(cone, 65.0);
}

void sky() {
	// The panorama's nearby trunks belong in the lighting, not on the horizon.
	if (sunbreak) {
		vec3 sky_light = clearing(EYEDIR);
		if (AT_CUBEMAP_PASS) {
			vec3 canopy = textureLod(forest, SKY_COORDS, 0.0).rgb;
			COLOR = mix(canopy * vec3(0.62, 0.73, 0.86), min(sky_light, vec3(8.0)),
					smoothstep(0.035, 0.47, EYEDIR.y));
		} else {
			COLOR = sky_light;
		}
	} else if (AT_CUBEMAP_PASS) {
		COLOR = textureLod(forest, SKY_COORDS, 0.0).rgb * vec3(0.83, 0.93, 1.0);
	} else {
		vec2 uv = EYEDIR.xz * 0.12 / (0.24 + max(EYEDIR.y, 0.0));
		vec4 cloud = texture(clouds, uv);
		float soft = 0.45 * cloud.r + 0.23 * cloud.g + 0.07 * cloud.a;
		COLOR = vec3(1.32, 1.44, 1.55) * (1.45 - soft - 0.42 * EYEDIR.y);
	}
}
