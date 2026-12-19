shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

// A sparse dielectric layer. Work in local metres so the beads stay on
// the paint as the car moves and the active panels open.
varying vec3 local;
varying vec3 axis;

void vertex() {
	local = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	axis = NORMAL;
}

void fragment() {
	vec3 n = abs(axis);
	vec2 coord = n.y > max(n.x, n.z) ? local.xz : (n.x > n.z ? local.zy : local.xy);
	// Drops spread into ellipses down the flanks.
	vec2 p = coord * vec2(66.0, 52.0 + 14.0 * n.y);
	vec3 h = fract(floor(p).xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	vec3 seed = fract((h.xxy + h.yzz) * h.zyx);
	vec2 r = fract(p) - mix(vec2(0.21), vec2(0.79), seed.xy);
	float radius = 0.035 + 0.145 * pow(seed.z, 2.2);
	float pixel = max(length(dFdx(p)), length(dFdy(p)));
	float mask = (1.0 - smoothstep(radius - pixel * 0.5, radius + pixel * 0.5, length(r)))
		* smoothstep(0.23, 1.1, radius / max(pixel, 0.001));
	vec3 slope = dFdx(VERTEX) * dot(dFdx(p), r) + dFdy(VERTEX) * dot(dFdy(p), r);
	if (mask < 0.01) {
		discard;
	}
	// The curved meniscus catches a narrow, moving line of reflected sky.
	vec3 lip = normalize(slope + vec3(1e-12));
	NORMAL = normalize(NORMAL + lip * (1.45 * length(r) / radius));
	float sky = smoothstep(0.0, 0.75, dot(lip, mat3(VIEW_MATRIX)[1]));
	ALBEDO = vec3(0.012, 0.017, 0.020) + vec3(0.12, 0.135, 0.15) * sky * sky;
	ROUGHNESS = 0.035;
	SPECULAR = 0.55;
	ALPHA = mask * 0.5;
}
