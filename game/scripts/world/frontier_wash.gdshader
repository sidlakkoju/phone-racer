shader_type spatial;
render_mode depth_draw_never, shadows_disabled, cull_disabled;

#include "res://scripts/world/compat_color.gdshaderinc"

// Broken water round a rock in the sea. `wash` is the distance to the stone at the
// waterline, 0 to 1 over half of `reach`, before the instance's scale.
global uniform float world_time;
uniform sampler2D wash : filter_linear, repeat_disable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform float reach = 1.0;
uniform float haze = 0.4;

varying vec3 world_pos;
varying flat vec2 traits;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	traits = INSTANCE_CUSTOM.xy;
}

void fragment() {
	vec2 p = world_pos.xz;
	float t = world_time;
	float size = reach * 0.5 * traits.y;
	float off = texture(wash, UV).r * size;
	vec4 slow = texture(noise_map, p * 0.017 + t * vec2(0.004, 0.003));
	vec4 fine = texture(noise_map, p * 0.071 - t * vec2(0.011, 0.007));
	float web = 1.0 - abs((slow.a * 0.4 + fine.a * 0.6) * 2.0 - 1.0);
	float lace = smoothstep(0.5, 0.94, web);
	// Each swell climbs the rock, falls back and leaves its foam to drift off.
	float beat = 0.5 + 0.5 * sin(t * 0.42 + traits.x * 30.0 + slow.r * 7.0);
	float wide = min(size * 0.75, 1.5 + 5.5 * smoothstep(0.3, 0.7, slow.g)) * (0.65 + 0.35 * beat);
	float near = smoothstep(wide * 0.42, 0.0, off + (fine.g - 0.5) * 1.6);
	float drift = smoothstep(wide, wide * 0.2, off + (slow.b - 0.5) * 3.0);
	float foam = clamp(near * (0.45 + 0.55 * lace + 0.25 * beat) + drift * lace * 0.65, 0.0, 1.0);
	foam *= smoothstep(1.0, 0.8, off / size);
	ALBEDO = thin_haze(vec3(0.58, 0.61, 0.61), length(VERTEX), haze);
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
	ALPHA = foam;
	COMPAT_ENCODE_OUTPUT
}
