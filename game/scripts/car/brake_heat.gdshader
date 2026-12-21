shader_type spatial;
render_mode cull_disabled;
#include "res://scripts/world/compat_color.gdshaderinc"

uniform vec4 tint : source_color;
uniform sampler2D ceramic : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float metal;
uniform float rough;
uniform float radius;
uniform bool polar = false;
uniform float face_limit = 1.0;
uniform float heat = 0.0; // Degrees above the onset of visible red.
varying vec2 radial;

void vertex() {
	// Two stray triangles on each HD rotor form a floating badge over the
	// caliper. Collapse that disconnected quad so it cannot rotate with the disc.
	if (abs(VERTEX.x) > face_limit) {
		VERTEX = vec3(0.0);
	}
	radial = VERTEX.yz / radius;
}

void fragment() {
	float r = length(radial);
	vec2 coords = UV;
	if (polar) {
		// No useful UVs on either GT3 rotor. Map the same twelve ceramic
		// sectors as the Roadster in wheel space so the holes rotate.
		float angle = atan(radial.y, radial.x + 0.00001);
		coords = vec2(angle * (12.0 / TAU), clamp((1.0 - r) / 0.41, 0.0, 1.0));
	}
	vec3 grain = texture(ceramic, coords).rgb;
	if (polar) {
		float swept = smoothstep(0.59, 0.615, r);
		ALBEDO = mix(srgb_out(vec3(0.068, 0.075, 0.087)), grain, swept);
		METALLIC = mix(0.7, 0.37, swept);
		ROUGHNESS = mix(0.33, 0.43, swept);
	} else {
		ALBEDO = grain * tint.rgb;
		METALLIC = metal;
		ROUGHNESS = rough;
	}
	EMISSION = vec3(0.0);
	if (heat > 0.0) {
		// The Porsche's bell and friction ring share one material. Mask
		// in rotor space, including on the simpler wheel without UVs.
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
