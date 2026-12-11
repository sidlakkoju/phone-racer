shader_type spatial;

#include "res://scripts/world/compat_color.gdshaderinc"
#include "res://scripts/world/far_shadow.gdshaderinc"

// The playground's paved lot: asphalt with a few painted guides (a boundary
// line, a run-up lane to the ramp, two drift circles), fading into the meadow
// at its edges. Distances are in metres in the lot's own frame (centre 0,0;
// north is -y).

uniform vec2 center = vec2(0.0, -450.0);
uniform vec2 half_size = vec2(180.0, 180.0);
uniform vec3 line_color : source_color = vec3(0.9, 0.9, 0.88);
uniform vec3 paint_color : source_color = vec3(0.95, 0.74, 0.16);
uniform vec3 red_color : source_color = vec3(0.78, 0.13, 0.11);
uniform vec2 lane_x = vec2(-6.0, 6.0);
uniform vec2 lane_y = vec2(30.0, 165.0);
uniform vec4 circle_a = vec4(-120.0, 125.0, 24.0, 0.0);
uniform vec4 circle_b = vec4(120.0, 125.0, 24.0, 0.0);
// The start box behind the parked cars (centre x, y; half size), and the row
// the cars stand in, outlined so the jump reads from the box.
// The taxiway north to the runway leaves the lot here: centre x and width.
uniform vec2 taxiway = vec2(60.0, 18.0);
uniform vec4 jump_box = vec4(135.0, 22.0, 1.6, 3.0);
uniform vec4 jump_row = vec4(135.0, 4.6, 3.0, 7.4);
uniform sampler2D asphalt_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 asphalt_tint : source_color = vec3(0.8, 0.85, 0.95);
uniform float asphalt_gain = 4.2;
uniform sampler2D meadow_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lawn_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 meadow_tint : source_color = vec3(0.72, 0.84, 0.6);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float stripe(float d, float width) {
	return 1.0 - smoothstep(width, width + fwidth(d) * 1.5, abs(d));
}

float ring(vec2 p, vec4 c) {
	return stripe(length(p - c.xy) - c.z, 0.15);
}

void fragment() {
	vec2 w = world_pos.xz;
	vec2 p = w - center;
	vec3 tar = mix(lin4(texture(asphalt_ar, w / 3.2)).rgb, lin4(texture(asphalt_ar, w / 11.3 + 0.37)).rgb, 0.5) * lin3(asphalt_tint) * asphalt_gain;
	tar *= (0.88 + 0.22 * texture(noise_map, w * 0.0093 + 0.5).g) * (0.95 + 0.1 * texture(noise_map, w * 0.04 + 0.2).r);
	// Darker rubbed-in tyre wear in the run-up lane and round the circles.
	float wear = smoothstep(4.0, 0.0, abs(p.x)) * step(lane_y.x - 20.0, p.y) * step(p.y, lane_y.y);
	wear = max(wear, smoothstep(5.0, 0.0, abs(length(p - circle_a.xy) - circle_a.z)));
	wear = max(wear, smoothstep(5.0, 0.0, abs(length(p - circle_b.xy) - circle_b.z)));
	tar *= 1.0 - 0.22 * wear * (0.6 + 0.4 * texture(noise_map, w * 0.11).b);
	vec3 col = tar;
	// Boundary line 4 m inside the edge.
	vec2 e = abs(p) - (half_size - 4.0);
	float edge = stripe(max(e.x, e.y), 0.15) * step(max(e.x, e.y), 0.5);
	// Run-up lane: two solid lines, red-and-white chevrons near the ramp.
	float in_lane = step(lane_y.x, p.y) * step(p.y, lane_y.y);
	float lane = max(stripe(p.x - lane_x.x, 0.12), stripe(p.x - lane_x.y, 0.12)) * in_lane;
	float chev_y = p.y - lane_y.x;
	float chev = step(abs(p.x), lane_x.y - 0.6) * step(0.0, chev_y) * step(chev_y, 24.0);
	float band = fract((chev_y + abs(p.x) * 0.6) / 3.0);
	col = mix(col, lin3(line_color), max(edge, lane));
	col = mix(col, mix(lin3(red_color), lin3(line_color), step(0.5, band)), chev * 0.85);
	vec2 bd = abs(p - jump_box.xy) - jump_box.zw;
	float box = stripe(max(bd.x, bd.y), 0.12);
	vec2 rd = abs(p - jump_row.xy) - jump_row.zw;
	float row = stripe(max(rd.x, rd.y), 0.1) * step(0.5, fract((p.x + p.y) / 2.0));
	col = mix(col, lin3(line_color), box);
	col = mix(col, lin3(red_color), row);
	float rings = max(ring(p, circle_a), ring(p, circle_b));
	col = mix(col, lin3(paint_color), rings);
	float speckle = fract(sin(dot(floor(w * 4.0), vec2(12.9898, 78.233))) * 43758.5453);
	col *= 0.96 + speckle * 0.06;
	vec2 out_d = max(abs(p) - half_size, vec2(0.0));
	if (p.y < -half_size.y && abs(p.x - taxiway.x) < taxiway.y * 0.5) {
		out_d = vec2(0.0);
	}
	// The noise roughens the edge only outside the pavement: on the paved
	// area itself the distance is 0 and the jitter alone would let patches of
	// meadow show through the asphalt.
	float grass = smoothstep(0.0, 3.0, length(out_d) + (texture(noise_map, w * 0.05).a - 0.5) * 4.0) * smoothstep(0.0, 1.5, length(out_d));
	vec3 g = vec3(0.0);
	if (grass > 0.001) {
		vec4 ma = lin4(texture(meadow_ar, w / 3.1));
		vec4 la = lin4(texture(lawn_ar, w / 2.4 + 0.37));
		float n_lo = texture(noise_map, w * 0.0021).r;
		float n_mid = texture(noise_map, w * 0.0093).g;
		g = mix(ma.rgb, la.rgb, 0.35) * lin3(meadow_tint) * (0.8 + 0.35 * n_mid) * mix(vec3(1.0), vec3(1.08, 1.02, 0.86), n_lo);
	}
	ALBEDO = mix(col, g, grass);
	// The meadow here is drawn exactly as ground.gdshader draws it, so the
	// pad's outer edge meets the ground plane without a seam.
	ROUGHNESS = mix(mix(0.88, 0.8, wear), 0.95, grass);
	FAR_SHADOW_APPLY(world_pos, vec3(0.0, 1.0, 0.0))
	COMPAT_ENCODE_OUTPUT
}
