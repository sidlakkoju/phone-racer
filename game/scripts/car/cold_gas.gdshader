shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
PER_OBJECT vec4 flow; // sqrt of thrust relative to 20 kN, seconds, reach in metres, night
PER_OBJECT float phase;
varying vec3 section;
varying float t;
varying flat float weight;

void vertex() {
	vec3 axis = normalize(MODELVIEW_MATRIX[2].xyz);
	vec3 origin = MODELVIEW_MATRIX[3].xyz;
	vec3 side = cross(axis, origin);
	float broadside = smoothstep(0.06, 0.22, length(side) / max(0.001, length(origin)));
	bool slice = VERTEX.z > 0.0;
	t = slice ? VERTEX.z : VERTEX.y;
	float distance_m = t * flow.z;
	float radius = 0.07 + 0.205 * distance_m;
	vec3 p = origin + axis * distance_m;
	vec2 offset = (2.0 * VERTEX.xy - 1.0) * radius;
	if (slice) {
		// Viewed down the bore, a sheet would collapse into a line or
		// project past the camera. Keep round slices centred on the axis.
		weight = (1.0 - broadside) * (1.0 - t) * smoothstep(0.45, 1.6, -p.z);
		p.xy += offset * step(0.001, weight);
	} else {
		weight = broadside;
		offset.y = 0.0;
		p += side / max(length(side), 0.0001) * offset.x * step(0.001, weight);
	}
	// Interpolating normalised UV.x on a tapered quad bends the centreline
	// at the triangle diagonal. Interpolate metres and divide per pixel.
	section = vec3(offset, radius);
	POSITION = PROJECTION_MATRIX * vec4(p, 1.0);
}

void fragment() {
	vec2 xy = section.xy / section.z;
	vec2 uv = vec2(0.29 * xy.x + phase, t * 1.65 - flow.y * 3.1 + xy.y * 0.3);
	float n = texture(turbulence, uv).r;
	float fine = texture(turbulence, uv * 2.4 + vec2(phase, flow.y * 1.5)).r;
	float eddies = (n - 0.5) + 0.5 * (fine - 0.5);
	float spread = smoothstep(0.0, 0.42, t);
	float r = length(xy) - eddies * spread * 0.48;
	float column = 1.0 - smoothstep(0.12, 0.76, r);
	float mist = column * (0.86 + spread * eddies * 0.85);
	float density = smoothstep(0.0, 0.48, flow.x) * (0.62 + 0.38 * flow.x);
	ALPHA = weight * clamp(mist * density * (1.0 - smoothstep(0.44, 1.0, t)), 0.0, 0.96);
	ALBEDO = srgb_out(mix(vec3(1.25, 1.35, 1.42), vec3(0.24, 0.36, 0.48), flow.w) * (0.9 + 0.3 * n));
}
