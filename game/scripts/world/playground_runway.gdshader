shader_type spatial;

#include "res://scripts/world/compat_color.gdshaderinc"
#include "res://scripts/world/far_shadow.gdshaderinc"

// The playground's 4-mile runway and its taxiway, in the runway's own frame:
// x along the runway from -length/2 (west, where top speed runs start) to
// +length/2, y across it. Asphalt with airfield paint: threshold bars at both
// ends, a dashed centreline, edge lines, a quarter-mile marker across the
// runway every 402.3 m, and lighter shoulders fading into the meadow.

uniform vec2 center = vec2(0.0, -690.0);
uniform float runway_length = 6437.4;
uniform float runway_width = 45.0;
uniform float shoulder = 7.5;
// x of the taxiway's centre, its width, and how far south of the runway's
// centreline the lot's edge is.
uniform vec3 taxiway = vec3(60.0, 18.0, 60.0);
uniform vec3 line_color : source_color = vec3(0.92, 0.92, 0.9);
uniform vec3 taxi_color : source_color = vec3(0.95, 0.74, 0.16);
uniform sampler2D asphalt_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 asphalt_tint : source_color = vec3(0.72, 0.76, 0.84);
uniform float asphalt_gain = 4.2;
uniform sampler2D meadow_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lawn_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 meadow_tint : source_color = vec3(0.72, 0.84, 0.6);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float stripe(float d, float w) {
	return 1.0 - smoothstep(w, w + fwidth(d) * 1.5, abs(d));
}

// 1 inside a box of half size h around the origin, with an anti-aliased edge.
float fill(vec2 d, vec2 h) {
	vec2 e = abs(d) - h;
	float m = max(e.x, e.y);
	return 1.0 - smoothstep(0.0, fwidth(m) * 1.5, m);
}

void fragment() {
	vec2 w = world_pos.xz;
	vec2 p = w - center;
	float half_len = runway_length * 0.5;
	float half_w = runway_width * 0.5;
	vec3 tar = mix(lin4(texture(asphalt_ar, w / 3.2)).rgb, lin4(texture(asphalt_ar, w / 11.3 + 0.37)).rgb, 0.5) * lin3(asphalt_tint) * asphalt_gain;
	tar *= (0.88 + 0.22 * texture(noise_map, w * 0.0037 + 0.5).g) * (0.95 + 0.1 * texture(noise_map, w * 0.04 + 0.2).r);
	// Rubber from launches near the west end and down the middle.
	float rubber = smoothstep(half_w * 0.6, 0.0, abs(p.y)) * (0.35 + 0.65 * smoothstep(-half_len + 600.0, -half_len + 40.0, p.x));
	tar *= 1.0 - 0.25 * rubber * (0.6 + 0.4 * texture(noise_map, w * 0.07).b);
	vec3 col = tar;
	float on_runway = step(abs(p.x), half_len) * step(abs(p.y), half_w);
	// Shoulders: lighter, older asphalt.
	float on_shoulder = step(abs(p.x), half_len + 60.0) * step(abs(p.y), half_w + shoulder) * (1.0 - on_runway);
	col = mix(col, col * 1.18 + 0.02, on_shoulder);
	// Taxiway from the lot: yellow centreline.
	vec2 t = vec2(p.x - taxiway.x, p.y);
	float on_taxi = step(abs(t.x), taxiway.y * 0.5) * step(p.y, taxiway.z + 2.0) * step(half_w + shoulder - 0.5, p.y);
	float paint = 0.0;
	// Edge lines.
	paint = max(paint, stripe(abs(p.y) - (half_w - 1.2), 0.45) * step(abs(p.x), half_len));
	// Dashed centreline: 36 m dashes, 24 m gaps, clear of the threshold area.
	float dash = step(fract((p.x + half_len) / 60.0), 0.6) * step(abs(p.x), half_len - 90.0);
	paint = max(paint, stripe(p.y, 0.45) * dash);
	// Threshold bars at both ends: 8 each side of the centreline, 30 m long.
	float from_end = half_len - abs(p.x);
	float bars = step(6.0, from_end) * step(from_end, 36.0) * step(3.0, abs(p.y)) * step(abs(p.y), half_w - 3.0);
	bars *= step(0.45, fract((abs(p.y) - 3.0) / 2.3));
	paint = max(paint, bars);
	// Aiming-point blocks 300 m in from each end.
	paint = max(paint, fill(vec2(from_end - 330.0, abs(p.y) - 9.0), vec2(22.5, 4.5)));
	// Quarter-mile markers: a bar across the runway every 402.3 m from the start.
	float q = (p.x + half_len) / 402.336;
	float qd = (fract(q + 0.5) - 0.5) * 402.336;
	float quarter = stripe(qd, 0.6) * step(0.5, q) * step(q, 15.5) * step(abs(p.y), half_w - 3.0) * step(3.0, abs(p.y));
	paint = max(paint, quarter);
	col = mix(col, lin3(line_color), paint * on_runway);
	vec3 taxi_tar = tar * 1.08;
	col = mix(col, taxi_tar, on_taxi * (1.0 - on_runway) * (1.0 - on_shoulder));
	col = mix(col, lin3(taxi_color), stripe(t.x, 0.2) * on_taxi * (1.0 - on_runway));
	float speckle = fract(sin(dot(floor(w * 4.0), vec2(12.9898, 78.233))) * 43758.5453);
	col *= 0.96 + speckle * 0.06;
	// Outside the paved area: the meadow, drawn exactly as ground.gdshader.
	vec2 out_d = max(vec2(abs(p.x) - half_len - 60.0, abs(p.y) - half_w - shoulder), vec2(0.0));
	float paved_d = length(out_d);
	if (on_taxi > 0.5 || (abs(t.x) <= taxiway.y * 0.5 && p.y > 0.0)) {
		paved_d = max(max(abs(t.x) - taxiway.y * 0.5, 0.0), max(p.y - taxiway.z - 2.0, 0.0));
	}
	// The noise roughens the edge only outside the pavement: on the paved
	// area itself the distance is 0 and the jitter alone would let patches of
	// meadow show through the asphalt.
	float grass = smoothstep(0.0, 3.0, paved_d + (texture(noise_map, w * 0.05).a - 0.5) * 4.0) * smoothstep(0.0, 1.5, paved_d);
	vec3 g = vec3(0.0);
	if (grass > 0.001) {
		vec4 ma = lin4(texture(meadow_ar, w / 3.1));
		vec4 la = lin4(texture(lawn_ar, w / 2.4 + 0.37));
		float n_lo = texture(noise_map, w * 0.0021).r;
		float n_mid = texture(noise_map, w * 0.0093).g;
		g = mix(ma.rgb, la.rgb, 0.35) * lin3(meadow_tint) * (0.8 + 0.35 * n_mid) * mix(vec3(1.0), vec3(1.08, 1.02, 0.86), n_lo);
	}
	ALBEDO = mix(col, g, grass);
	ROUGHNESS = mix(mix(0.88, 0.78, rubber), 0.95, grass);
	FAR_SHADOW_APPLY(world_pos, vec3(0.0, 1.0, 0.0))
	COMPAT_ENCODE_OUTPUT
}
