shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;

uniform sampler2D noise_map : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_map : hint_depth_texture, filter_nearest;
varying vec3 puff;

void vertex() {
	float age = INSTANCE_CUSTOM.y;
	vec3 p = MODELVIEW_MATRIX[3].xyz;
	float r = 0.25 + 1.75 * age;
	puff = vec3(age, INSTANCE_CUSTOM.x, smoothstep(0.5, 1.9 + r, -p.z));
	p.xy += (UV * 2.0 - 1.0) * vec2(r, r * 0.64);
	POSITION = PROJECTION_MATRIX * vec4(p, 1.0);
}

void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	vec2 drift = vec2(puff.y, 0.19 * puff.x);
	vec4 n = texture(noise_map, drift + uv * 0.22);
	float falloff = 1.0 - smoothstep(0.0, 1.0, length(uv) + 0.32 * (n.g - 0.5));
	float envelope = (1.0 - smoothstep(0.1, 1.0, puff.x)) * puff.z;
	// Dissolve the edge where the mist meets the road or the car.
	float z = texture(depth_map, SCREEN_UV).r;
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, z, 1.0);
	float soft = smoothstep(0.0, 0.28, VERTEX.z - scene.z / scene.w);
	ALBEDO = vec3(0.53, 0.61, 0.71) * (0.55 + 0.55 * n.r);
	ALPHA = 0.18 * envelope * falloff * soft * (0.34 + n.a);
}
