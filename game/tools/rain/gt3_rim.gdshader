shader_type spatial;
render_mode cull_disabled;

// The four forged wheels each contain the barrel, spokes, locking nut
// and centre cap on one surface with no UVs. Work in metres from the hub.
uniform sampler2D mould : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool branded;
varying vec3 wheel;

void vertex() {
	wheel = VERTEX;
}

void fragment() {
	float r = length(wheel.yz);
	float px = max(0.00012, fwidth(r));
	float lock = 1.0 - smoothstep(0.039 - px, 0.039 + px, r);
	float cap = 1.0 - smoothstep(0.023 - px, 0.023 + px, r);
	float lip = 1.0 - smoothstep(0.001 - px, 0.001 + px, abs(r - 0.024));
	// Mirror the stamp across the axle so both faces read outwards.
	vec2 local = vec2(-sign(wheel.x) * wheel.z, -wheel.y);
	vec2 uv = (vec2(1984.0, 64.0) + local * (128.0 / 0.048)) / vec2(2048.0, 256.0);
	float stamp = branded ? texture(mould, uv).b * cap * (1.0 - smoothstep(0.001, 0.004, px)) : 0.0;
	// Broad reflections on the satin spokes, dark hard anodising on the
	// splined lock and a narrow, brighter machined edge around the cap.
	vec3 alloy = mix(vec3(0.155, 0.164, 0.178), vec3(0.024, 0.026, 0.03), lock);
	float detail = stamp + 0.33 * lip * min(1.0, 0.001 / px);
	ALBEDO = mix(alloy, vec3(0.52), detail);
	METALLIC = mix(0.71, 0.45, cap);
	ROUGHNESS = mix(0.49, 0.52, lock) - 0.08 * detail;
	CLEARCOAT = 0.28;
	CLEARCOAT_ROUGHNESS = 0.24;
}
