// Open country beyond the circuit: an olive sward with straw in drifts. The ground and the
// tufts on it (tools/frontier/sward.gdshader) both use it, so they fade into each other.
// `field`, `drift` and `clumps` are the noise map at p * 0.0021, 0.0093 and 0.05.
vec3 wild_tone(vec4 field, vec4 drift, vec4 clumps) {
	float dry = smoothstep(0.38, 0.68, field.g * 0.42 + drift.r * 0.36 + clumps.r * 0.22);
	vec3 c = mix(vec3(0.050, 0.064, 0.023), vec3(0.083, 0.088, 0.034), smoothstep(0.3, 0.7, drift.g * 0.6 + field.r * 0.4));
	c = mix(c, vec3(0.150, 0.126, 0.066), dry * 0.72);
	return c * (0.82 + 0.36 * field.a);
}

// Coarse grass stands in hummocks. The hollows between them are dark.
float wild_sward(vec4 drift, vec4 clumps) {
	return smoothstep(0.25, 0.75, clumps.a * 0.45 + clumps.g * 0.3 + drift.a * 0.25);
}

// The circuit's own meadow (west, north, east, south). Past it the open country takes over,
// from 0 to 1. Left alone, everywhere is open country.
uniform vec4 tended = vec4(0.0);

float wild_share(vec2 p, vec4 field, vec4 clumps) {
	if (tended.z <= tended.x) {
		return 1.0;
	}
	float gone = length(max(max(tended.xy - p, p - tended.zw), 0.0));
	return smoothstep(2.0, 46.0, gone + (field.g - 0.5) * 34.0 + (clumps.r - 0.5) * 22.0) * step(0.001, gone);
}

// `photo` is the meadow scan.
vec3 wild_ground(vec3 photo, vec4 field, vec4 drift, vec4 clumps) {
	return wild_tone(field, drift, clumps) * mix(1.0, dot(photo, vec3(3.4, 7.4, 1.0)), 0.8) * mix(0.62, 1.16, wild_sward(drift, clumps));
}

vec2 wild_drift(vec2 p) {
	return vec2(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8) * 0.0093;
}
