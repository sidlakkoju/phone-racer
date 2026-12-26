shader_type spatial;
render_mode blend_mix, depth_draw_never;
// The softly glowing floor of a refill pad (RefillPad). UV is metres from its centre, y
// along the track. The mesh reaches `halo` metres past the pad for the glow to die out in.

uniform vec2 half_size = vec2(3.0, 6.0);
uniform float halo = 0.8;
uniform float progress = 0.0;

const float CORNER = 1.3;

void fragment() {
	vec2 p = UV;
	// Distance to the rounded edge: negative inside.
	vec2 q = abs(p) - (half_size - 0.25) + CORNER;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - CORNER;
	float w = max(fwidth(p.x) + fwidth(p.y), 0.004) * 0.7;
	float inside = 1.0 - smoothstep(-0.35, 0.2, d);
	float rim = exp(-d * d / 0.09);
	float glow = exp(-abs(d) * 2.2) * (1.0 - smoothstep(0.3, halo + 0.2, d));
	// Arrows drifting forward, faded out before they can alias.
	float a = fract((p.y + abs(p.x) * 0.7) / 2.4 - TIME * 0.35);
	float arrows = smoothstep(0.0, 0.12, a) * (1.0 - smoothstep(0.22, 0.42, a));
	arrows *= 1.0 - smoothstep(1.1, 1.8, abs(p.x));
	arrows *= (1.0 - smoothstep(-1.4, -0.7, d)) * (1.0 - smoothstep(0.3, 1.0, w));
	// The floor fills from the back as the tanks do.
	float level = mix(-half_size.y, half_size.y + 0.6, progress);
	float fill = smoothstep(0.0, 0.03, progress) * (1.0 - smoothstep(level - 0.6, level, p.y));
	float light = max(rim * 0.7, max(arrows * 0.22, fill * 0.4));
	ALBEDO = mix(vec3(0.015, 0.08, 0.24), vec3(0.08, 0.4, 0.9), light);
	EMISSION = vec3(0.04, 0.3, 0.85) * (0.08 + 1.0 * light);
	ROUGHNESS = 0.6;
	SPECULAR = 0.3;
	ALPHA = clamp(max(inside * (0.5 + 0.25 * fill + 0.15 * arrows), max(rim * 0.75, glow * 0.4)), 0.0, 1.0);
}
