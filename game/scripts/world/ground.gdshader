shader_type spatial;

uniform vec3 base_color : source_color = vec3(0.30, 0.31, 0.33);
uniform vec3 line_color : source_color = vec3(0.86, 0.87, 0.89);
uniform vec3 paint_color : source_color = vec3(0.95, 0.78, 0.22);
uniform vec2 skidpad_center = vec2(-120.0, -100.0);
uniform float skidpad_radius = 40.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid_lines(vec2 p, float spacing, float width) {
	vec2 g = abs(fract(p / spacing - 0.5) - 0.5) * spacing;
	vec2 fw = fwidth(p);
	vec2 l = 1.0 - smoothstep(vec2(width), vec2(width) + fw * 1.5, g);
	return max(l.x, l.y);
}

void fragment() {
	vec2 p = world_pos.xz;
	float minor = grid_lines(p, 2.0, 0.025) * 0.18;
	float major = grid_lines(p, 20.0, 0.09) * 0.55;
	float lines = max(minor, major);
	float ring_d = abs(length(p - skidpad_center) - skidpad_radius);
	float ring = 1.0 - smoothstep(0.18, 0.18 + fwidth(ring_d) * 1.5, ring_d);
	float lane_d = abs(abs(p.x) - 12.0);
	float lane = (1.0 - smoothstep(0.12, 0.12 + fwidth(lane_d) * 1.5, lane_d)) * step(p.y, 0.0) * step(-2000.0, p.y);
	vec3 col = mix(base_color, line_color, lines);
	col = mix(col, paint_color, max(ring, lane));
	float speckle = fract(sin(dot(floor(p * 4.0), vec2(12.9898, 78.233))) * 43758.5453);
	col *= 0.96 + speckle * 0.06;
	ALBEDO = col;
	ROUGHNESS = 0.92;
}
