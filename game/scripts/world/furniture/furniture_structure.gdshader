shader_type spatial;
render_mode cull_back;

#define STRUCTURE
uniform sampler2D weather_noise : filter_linear_mipmap, repeat_enable;
uniform bool precast;
uniform bool lining;
uniform bool vent;
varying vec2 levels;

// Use metre-scale, world-locked detail so successive two-metre modules
// don't repeat the same stains. Return the perturbation to the baked normal.
vec2 weather_structure(vec3 pos, vec3 n, vec2 uv, vec3 occlusion, inout vec3 albedo,
		inout float roughness, inout float metallic, inout float specular, inout float ao) {
	// The precast atlas also contains the steel posts and rails.
	if (precast && uv.y < 0.75) {
		return vec2(0.0);
	}
	if (vent) {
		// Recessed louvres in the steel fascia, with the blades filtered at range.
		float slat = pos.y * 10.0;
		float fins = smoothstep(0.47, 0.5, abs(fract(uv.x * 2.0) - 0.5));
		float blade = (fract(slat) - 0.5) * (1.0 - smoothstep(0.28, 0.8, fwidth(slat)));
		albedo = vec3(0.038, 0.046, 0.048) * (0.72 + blade + fins);
		roughness = 0.68;
		metallic = 0.28;
		return vec2(0.0);
	}

	vec2 plane = abs(n.y) > 0.7 ? pos.xz : vec2(abs(n.z) > abs(n.x) ? pos.x : pos.z, pos.y);
	vec4 stain = texture(weather_noise, plane * 0.075);
	vec4 runs = texture(weather_noise, plane * vec2(0.37, 0.016));
	vec4 grain = texture(weather_noise, plane * 3.7);
	float mottle = 0.39 * (stain.r - 0.5) + 0.24 * (stain.g - 0.5) + 0.2 * (grain.a - 0.5);
	float wall = 1.0 - smoothstep(0.35, 0.8, abs(n.y));
	float drip = smoothstep(0.52, 0.87, runs.g + 0.34 * (runs.a - 0.5) + 0.43 * (stain.r - 0.5));
	if (lining) {
		// Soot on the soffit and a less reflective glaze on the tile.
		albedo *= (0.9 + mottle) * (1.0 - 0.22 * drip * wall);
		roughness = max(roughness, 0.51 + 0.2 * stain.g);
		return vec2(0.0);
	}

	// Water gathers under the cap and road dirt collects above the actual
	// ground, including where the wall rakes down a sloping approach.
	bool measured = levels.y > levels.x;
	float below_cap = max(levels.y - pos.y, 0.0);
	float height = pos.y - levels.x + 0.2 * (grain.r - 0.5);
	float damp = measured ? 1.0 - smoothstep(0.02, 0.52 + 0.49 * stain.g, height) : 0.0;
	float lip = measured ? exp(-below_cap * 5.0) : 0.0;
	float falloff = exp(-below_cap * (precast ? 3.8 : 0.78));
	float run = drip * wall * (measured ? 0.16 + 0.84 * falloff : 0.08);
	float splash = damp * wall * (0.54 + 0.4 * stain.g);
	float pit = smoothstep(0.69, 0.86, grain.a + 0.16 * (grain.g - 0.5));
	// The narrow coping strip also spans the widened deck walk. Break up
	// the stretched grain with aggregate and make the two margins dirtier.
	if (precast && uv.y > 0.9375 && n.y > 0.7) {
		float edge = 1.0 - smoothstep(0.0, 0.006, min(uv.y - 0.945, 0.992 - uv.y));
		albedo = mix(vec3(0.245, 0.239, 0.22) * occlusion, albedo, 0.09);
		albedo *= 1.0 + 0.28 * (grain.g - 0.5) + 0.29 * (grain.a - 0.5) - 0.24 * edge;
	}
	// The formwork is four metres wide, with a pour joint every two.
	float gap = abs(fract(uv.x * 2.0 + 0.5) - 0.5);
	float w = max(fwidth(uv.x), 0.0001);
	float joint = (1.0 - smoothstep(0.002, 0.004 + w, gap)) * min(1.0, 0.006 / w);
	albedo *= max(0.86 + mottle - 0.33 * pit - 0.32 * joint, 0.0);
	albedo *= vec3(1.0, 0.99, 0.964) - vec3(0.48, 0.45, 0.4) * run;
	albedo *= 1.0 - vec3(0.6, 0.6, 0.66) * splash;
	albedo *= 1.0 - wall * (0.26 * lip + 0.22 * damp);
	roughness = clamp(0.78 + 0.23 * (grain.g - 0.5) + 0.13 * pit - 0.12 * splash, 0.55, 0.98);
	ao *= 1.0 - 0.48 * splash - 0.17 * joint;
	specular = 0.28;
	return (grain.ga - 0.5) * 0.19;
}

#include "res://scripts/world/furniture/furniture.gdshaderinc"
