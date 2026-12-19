shader_type spatial;
render_mode cull_disabled;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform vec2 pivot;
uniform vec2 second_pivot;
uniform float angle;

void vertex() {
	vec2 axis = vec2(cos(angle), sin(angle));
	vec2 p = mix(pivot, second_pivot, COLOR.r) + axis * VERTEX.x + vec2(-axis.y, axis.x) * VERTEX.z;
	// Unroll the sweep over the GT3 RS cowl. Inverse of sweep_coords.
	float x2 = p.x * p.x;
	float z = p.y / 1.134 + 0.39 * x2;
	// Cross sections fitted to the authored glass. The rubber flexes to
	// follow both the centreline slope and the camber near the A pillars.
	float h = 0.8471 + z * (0.5492 + z * (0.0205 - 0.1138 * z))
		+ x2 * (-0.2615 + z * (0.1869 + 0.0387 * z) - x2 * (0.1777 + 0.2848 * z));
	VERTEX = vec3(p.x, h + VERTEX.y, z - 0.94);
}

void fragment() {
	NORMAL = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(NORMAL, VIEW) < 0.0) NORMAL = -NORMAL;
	ALBEDO = srgb_out(vec3(0.011, 0.013, 0.016));
	ROUGHNESS = 0.42;
	METALLIC = 0.34;
}
