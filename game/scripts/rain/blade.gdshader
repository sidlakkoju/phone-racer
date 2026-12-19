shader_type spatial;
render_mode cull_disabled;

#include "res://scripts/world/compat_color.gdshaderinc"

uniform vec2 pivot;
uniform float angle;

void vertex() {
	vec2 arm = vec2(cos(angle), sin(angle));
	vec2 p = arm * VERTEX.x + vec2(-arm.y, arm.x) * VERTEX.z;
	vec2 pane = pivot + p * vec2(1.0, 0.946);
	// Quadratic fit to the Roadster's glass over the swept sector.
	float s = pane.y + 1.55;
	float h = 0.754 + s * (0.332 + 0.01 * s) - 0.046 * pane.x * pane.x;
	VERTEX = vec3(pane.x, h + VERTEX.y, pane.y);
}

void fragment() {
	NORMAL = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	if (dot(NORMAL, VIEW) < 0.0) NORMAL = -NORMAL;
	ALBEDO = srgb_out(vec3(0.014, 0.017, 0.022));
	ROUGHNESS = 0.39;
	METALLIC = 0.38;
}
