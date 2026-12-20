shader_type spatial;
render_mode depth_draw_always, cull_disabled;

// Exterior view of the laminated windshield and door glass. The roof is
// opaque and is shaded separately. Positions follow the original GLB.
uniform bool windscreen;
uniform bool roadster;
uniform bool wet = true;
uniform float air;
#include "res://tools/rain/surface_water.gdshaderinc"
#include "res://scripts/rain/sweep.gdshaderinc"
uniform vec4 cycle = vec4(1.4, 3.0, 0.0, 0.0);
varying vec3 pane;
varying vec3 axis;
varying vec3 down;

void vertex() {
	pane = VERTEX;
	axis = NORMAL;
	down = normalize(vec3(0.0, -1.0, 0.0) * mat3(MODEL_MATRIX));
}

void fragment() {
	float age = 5.0;
	float frit = 0.0;
	float veil = 0.0;
	if (windscreen && (!tandem || pane.z < 0.0)) {
		vec2 wiped = sweep(sweep_coords(pane), cycle.xy);
		age = wiped.x;
		veil = exp(-age * 4.0) * (0.6 + 0.4 * sin(wiped.y * 680.0));
		// The laminated brow and ceramic band behind the cowl block light.
		if (tandem) {
			frit = max(smoothstep(1.155, 1.205, pane.y), 1.0 - smoothstep(0.842, 0.857, pane.y));
		} else {
			frit = max(smoothstep(1.104, 1.164, pane.y), 1.0 - smoothstep(0.757, 0.776, pane.y));
		}
	}
	float drop = 0.0;
	if (wet) {
		vec4 lens = surface_water(pane, axis, down, cycle, air, age);
		drop = lens.w;
		vec3 curved = water_normal(NORMAL, lens.xyz, mat3(VIEW_MATRIX * MODEL_MATRIX));
		EMISSION = drop * water_light(NORMAL, curved, VIEW, VIEW_MATRIX[1].xyz);
		NORMAL = normalize(mix(NORMAL, curved, drop));
	} else {
		veil = 0.0;
	}
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 tint = roadster ? vec3(0.018, 0.013, 0.011) : vec3(0.004, 0.013, 0.016);
	ALBEDO = mix(tint, vec3(0.001), frit);
	ROUGHNESS = mix((roadster ? 0.106 : 0.034) + 0.09 * veil, 0.053, drop);
	SPECULAR = mix(roadster ? 0.34 : 0.5, 0.35, drop);
	// The Roadster has a darker, smoke-tinted canopy.
	CLEARCOAT = roadster ? 0.16 : 0.82;
	CLEARCOAT_ROUGHNESS = 0.032 + 0.05 * veil;
	float opacity = roadster ? (windscreen ? 0.78 : 0.88) : (windscreen ? 0.69 : 0.77);
	ALPHA = mix(opacity, 1.0, min(1.0, frit + 1.35 * edge + drop));
}
