shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
uniform float night;
varying vec3 puff;
varying float height;

void vertex() {
	float radius = length(MODELVIEW_MATRIX[0].xyz);
	height = INSTANCE_CUSTOM.x + dot(UV * 2.0 - 1.0, VIEW_MATRIX[1].xy);
	vec3 p = MODELVIEW_MATRIX[3].xyz;
	puff = INSTANCE_CUSTOM.yzw;
	// Keep the chase camera clear when it passes through the wake.
	puff.z *= smoothstep(1.4, 3.4 + radius, -p.z);
	p.xy += (UV * 2.0 - 1.0) * radius * step(0.001, puff.z);
	POSITION = PROJECTION_MATRIX * vec4(p, 1.0);
}

void fragment() {
	vec2 xy = UV * 2.0 - 1.0;
	vec2 uv = xy * (0.26 + puff.x * 0.07) + vec2(puff.y, puff.y * 7.0);
	float n = texture(turbulence, uv).r;
	float r = length(xy) - 0.47 * (n - 0.5);
	float fade = smoothstep(0.0, 0.1, puff.x) * (1.0 - smoothstep(0.1, 1.0, puff.x));
	ALPHA = (1.0 - smoothstep(0.06, 0.91, r)) * fade * puff.z * 0.42 * smoothstep(0.0, 0.36, height);
	ALBEDO = srgb_out(mix(vec3(0.92, 0.98, 1.04), vec3(0.18, 0.24, 0.31), night) * (0.64 + n * 0.7));
}
