// Both the verge and the outfield use these two samples of the packed noise
// map. Its red, green and alpha channels have progressively finer grain. Keep
// the moisture pattern in world space so it carries across mesh boundaries.
vec3 grass_tone(vec4 field_noise, vec4 clumps, float wild) {
	float exposure = 0.48 * field_noise.g + 0.34 * clumps.r + 0.18 * clumps.g;
	float dry = smoothstep(0.49, 0.78, exposure) * mix(0.6, 1.0, wild);
	vec3 tint = mix(vec3(0.83, 0.94, 0.98), vec3(1.92, 1.14, 1.02), dry);
	float shade = (field_noise.r - 0.5) * 0.46 + (clumps.g - 0.5) * 0.42;
	float grain = (clumps.a - 0.5) * 0.39;
	return tint * (1.0 + shade + grain);
}
