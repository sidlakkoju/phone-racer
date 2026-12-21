shader_type spatial;
render_mode cull_disabled;

uniform sampler2D lettering : filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 enamel : source_color;
uniform float side;
uniform float center_z;
uniform float width;
varying vec3 stamp;

void vertex() {
	// Project onto the fixed casting rather than the spinning disc. The
	// lightweight rear caliper is on the opposite side of the axle.
	float along = -side * sign(center_z) * VERTEX.y;
	float across = sign(center_z) * (VERTEX.z - center_z);
	stamp = vec3(vec2(along, across * 4.8) / width + 0.5, side * VERTEX.x);
}

void fragment() {
	vec2 edge = abs(stamp.xy - 0.5);
	float ink = texture(lettering, stamp.xy).a * smoothstep(0.025, 0.045, stamp.z);
	// Prevent the last mip of the mask from tinting the entire caliper.
	ink *= 1.0 - smoothstep(0.485, 0.5, max(edge.x, edge.y));
	ALBEDO = mix(enamel.rgb, vec3(0.94, 0.93, 0.91), ink);
	METALLIC = mix(0.22, 0.03, ink);
	ROUGHNESS = mix(0.26, 0.38, ink);
	CLEARCOAT = 0.50;
	CLEARCOAT_ROUGHNESS = 0.19;
}
