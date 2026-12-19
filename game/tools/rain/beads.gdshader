shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

#include "res://scripts/rain/runoff.gdshaderinc"
uniform vec4 cycle;
uniform float air;
varying vec3 local;
varying vec3 axis;

void vertex() {
	local = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	axis = NORMAL;
}

void fragment() {
	// Travel along the roof and down the flanks in local metres, including
	// the active aero surfaces. The side wake blows aft as speed builds.
	vec3 n = abs(axis);
	bool deck = n.y > max(n.x, n.z);
	vec2 uv = deck ? local.xz : (n.x > n.z ? local.zy : local.xy);
	vec3 running;
	if (deck) {
		running = runoff(uv, vec2(0.09 * local.x, 1.0), cycle.z * 0.89 + cycle.w * 59.0);
	} else if (n.x > n.z) {
		running = glass_runoff(uv, true, air, cycle);
	} else {
		running = runoff(uv, vec2(0.0, -1.0), cycle.z * 0.81);
	}
	vec2 p = uv * vec2(39.0, deck ? 41.0 : 33.0);
	vec3 h = fract(floor(p).xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	vec3 seed = fract((h.xxy + h.yzz) * h.zyx);
	float t = cycle.z * 0.37 + seed.x;
	vec2 center = fract(seed.xy + floor(t) * vec2(0.37, 0.61));
	vec2 q = fract(p) - mix(vec2(0.22), vec2(0.78), center);
	float radius = 0.055 + 0.165 * seed.z * seed.z;
	float aa = max(0.012, 0.4 * length(fwidth(p)));
	float mask = (1.0 - smoothstep(radius - aa, radius + aa, length(q))) * min(1.0, radius / aa);
	mask *= smoothstep(0.0, 0.024, fract(t)) * (1.0 - smoothstep(0.76, 1.0, fract(t)));
	vec3 bead = mask > running.z ? vec3(q / radius, mask) : running;
	// Resolve the two local axes separately so the slope stays round even
	// when the deck is viewed at the very shallow angle of chase cameras.
	vec3 x = mat3(VIEW_MATRIX * MODEL_MATRIX) * (n.x > max(n.z, n.y) ? vec3(0,0,1) : vec3(1,0,0));
	vec3 y = mat3(VIEW_MATRIX * MODEL_MATRIX) * (deck ? vec3(0,0,1) : vec3(0,1,0));
	vec3 slope = clamp(bead.x, -1.0, 1.0) * x + clamp(bead.y, -1.0, 1.0) * y;
	if (bead.z < 0.015) discard;
	NORMAL = normalize(NORMAL + 1.35 * slope);
	float sky = smoothstep(-0.34, 0.59, dot(slope, y));
	float glint = exp(-9.0 * dot(bead.xy - vec2(-0.18, 0.57), bead.xy - vec2(-0.18, 0.57)));
	ALBEDO = vec3(0.012, 0.017, 0.020) + vec3(0.13, 0.16, 0.18) * sky * sky;
	EMISSION = vec3(0.76, 0.90, 1.0) * (0.105 * sky + 0.75 * glint);
	ROUGHNESS = 0.025;
	SPECULAR = 0.58;
	ALPHA = bead.z * 0.79;
}
