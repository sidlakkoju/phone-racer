shader_type spatial;
render_mode depth_draw_always, cull_disabled;

// Exterior view of the laminated windshield and door glass. The roof is
// opaque and is shaded separately. Positions follow the original GLB.
uniform bool windscreen;
uniform vec2 pivot;
uniform vec2 arc;
uniform vec2 reach;
uniform float stroke;
uniform vec4 cycle = vec4(1.4, 3.0, 0.0, 0.0);
varying vec3 pane;

void vertex() {
	pane = VERTEX;
}

void fragment() {
	vec2 p = pane.zy;
	float age = 5.0;
	float frit = 0.0;
	float veil = 0.0;
	if (windscreen) {
		p = (pane.xz - pivot) * vec2(1.0, 1.057);
		float angle = atan(p.y, p.x);
		float radial = length(p);
		if (radial > reach.x && radial < reach.y && angle > arc.x && angle < arc.y) {
			// Match the blade passing each angle on its outbound and return strokes.
			float t = stroke * acos(1.0 - 2.0 * (angle - arc.x) / (arc.y - arc.x)) / PI;
			float back = 2.0 * stroke - t;
			age = cycle.x - back;
			if (age < 0.0) age = cycle.x < t ? age + cycle.y : cycle.x - t;
			veil = exp(-age * 4.0) * (0.6 + 0.4 * sin(radial * 680.0));
		}
		// The laminated brow and ceramic band behind the cowl block light.
		frit = smoothstep(1.104, 1.164, pane.y);
		frit = max(frit, 1.0 - smoothstep(0.757, 0.776, pane.y));
	}
	vec2 grid = p * vec2(61.0, 55.0);
	vec3 h = fract(floor(grid).xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	vec3 seed = fract((h.xxy + h.yzz) * h.zyx);
	vec2 q = fract(grid) - mix(vec2(0.21), vec2(0.79), seed.xy);
	float r = 0.028 + 0.143 * seed.z * seed.z;
	float aa = max(0.012, 0.45 * length(fwidth(grid)));
	float drop = (1.0 - smoothstep(r - aa, r + aa, length(q))) * min(1.0, r / aa);
	drop *= smoothstep(0.0, 0.24, age - 0.16 - seed.y * 2.4);
	vec3 slope = dFdx(VERTEX) * dot(dFdx(grid), q) + dFdy(VERTEX) * dot(dFdy(grid), q);
	NORMAL = normalize(NORMAL + normalize(slope + vec3(1e-12)) * (0.95 * drop));
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(vec3(0.005, 0.014, 0.016), vec3(0.001), frit);
	ROUGHNESS = 0.046 + 0.09 * veil + 0.05 * drop;
	SPECULAR = 0.61;
	ALPHA = mix(windscreen ? 0.82 : 0.875, 1.0, min(1.0, frit + edge + drop));
}
