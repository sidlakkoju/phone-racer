shader_type spatial;
render_mode blend_mix, depth_draw_never;
// The painted, glowing floor of a refill pad (RefillPad). UV is metres from its centre,
// y along the track.

uniform vec2 half_size = vec2(3.0, 6.0);
uniform float progress = 0.0;

float line(float d, float from, float to, float w) {
	return smoothstep(from - w, from + w, d) * (1.0 - smoothstep(to - w, to + w, d));
}

void fragment() {
	vec2 p = UV;
	vec2 inset = half_size - abs(p);
	float d = min(inset.x, inset.y);
	float w = max(fwidth(p.x) + fwidth(p.y), 0.004) * 0.7;
	float border = line(d, 0.08, 0.38, w);
	// Arrows drifting forward, faded out before they can alias.
	float a = fract((p.y + abs(p.x) * 0.7) / 2.4 - TIME * 0.35);
	float aw = w / 2.4;
	float arrows = smoothstep(0.0, aw + 0.02, a) * (1.0 - smoothstep(0.32 - aw, 0.34 + aw, a));
	arrows *= smoothstep(1.7 + w, 1.7 - w, abs(p.x)) * smoothstep(0.6, 0.9, inset.y) * (1.0 - smoothstep(0.3, 1.0, w));
	// The floor fills from the back as the tanks do.
	float fill = step(0.001, progress) * smoothstep(w, -w, p.y - mix(-half_size.y, half_size.y, progress));
	float light = max(border, max(arrows * 0.35, fill * 0.55));
	ALBEDO = mix(vec3(0.004, 0.05, 0.22), vec3(0.05, 0.38, 1.0), light);
	EMISSION = vec3(0.02, 0.28, 1.0) * (0.12 + 1.5 * light);
	ROUGHNESS = 0.6;
	SPECULAR = 0.3;
	ALPHA = max(0.86, border) * smoothstep(-w, w, d - 0.03);
}
