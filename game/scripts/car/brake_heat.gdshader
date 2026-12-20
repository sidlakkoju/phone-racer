shader_type spatial;
render_mode cull_disabled;
#include "res://scripts/world/compat_color.gdshaderinc"

uniform vec4 tint : source_color;
uniform sampler2D ceramic : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float metal;
uniform float rough;
uniform float radius;
uniform float face_limit = 1.0;
uniform float heat = 0.0; // Degrees above the onset of visible red.
varying vec2 radial;

void vertex() {
	radial = abs(VERTEX.x) < face_limit ? VERTEX.yz / radius : vec2(0.0);
}

void fragment() {
	vec3 grain = texture(ceramic, UV).rgb;
	ALBEDO = grain * tint.rgb;
	METALLIC = metal;
	ROUGHNESS = rough;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	EMISSION = vec3(0.0);
	if (heat > 0.0) {
		// The Porsche's bell and friction ring share one material. Mask
		// in rotor space, including on the simpler wheel without UVs.
		float r = length(radial);
		float track = smoothstep(0.60, 0.68, r) * (1.0 - smoothstep(0.945, 1.0, r));
		// Outboard paths travel farther under the pad. As the ring gets
		// hotter the visible band widens towards the inner edge.
		float wear = 1.0 - smoothstep(0.004, 0.018, fwidth(r));
		float bands = (sin(139.0 * r) + 0.5 * sin(307.0 * r)) * wear;
		float h = clamp((heat - 710.0 * abs(r - 0.83) + 12.0 * bands) / 440.0, 0.0, 1.35);
		float holes = smoothstep(0.02, 0.20, lin3(grain).r);
		vec3 hot = vec3(1.0, 0.002 + 0.035 * h * h * h, 0.001 * h * h);
		EMISSION = srgb_out(hot * (1.95 * h * h * track * holes));
	}
}
