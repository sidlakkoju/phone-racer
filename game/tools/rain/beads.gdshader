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
	vec2 p = coord * 56.0;
	vec3 h = fract(floor(p).xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	vec3 seed = fract((h.xxy + h.yzz) * h.zyx);
	vec2 r = fract(p) - mix(vec2(0.21), vec2(0.79), seed.xy);
	float radius = 0.028 + 0.16 * pow(seed.z, 4.0);
	float pixel = max(length(dFdx(p)), length(dFdy(p)));
	float mask = (1.0 - smoothstep(radius - pixel * 0.5, radius + pixel * 0.5, length(r)))
		* smoothstep(0.4, 1.5, radius / max(pixel, 0.001));
	vec3 slope = dFdx(VERTEX) * dot(dFdx(p), r) + dFdy(VERTEX) * dot(dFdy(p), r);
	if (mask < 0.01) {
		discard;
	}
	NORMAL = normalize(NORMAL + normalize(slope + vec3(1e-12)) * (length(r) / radius));
	ALBEDO = vec3(0.014, 0.019, 0.023);
	ROUGHNESS = 0.035;
	SPECULAR = 0.55;
	ALPHA = mask * 0.62;
}
