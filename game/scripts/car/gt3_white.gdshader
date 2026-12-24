shader_type spatial;
render_mode cull_disabled;

// The detailed model puts the spokes, barrel and centre lock on a single
// surface without UVs. Measure from the axle in wheel space, in metres.
uniform vec3 enamel : source_color;
uniform bool branded;
uniform float outward;
uniform sampler2D decals : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
varying vec3 wheel;
varying float facing;

void vertex() {
	wheel = VERTEX;
	facing = abs(NORMAL.x);
}

void fragment() {
	float r = length(wheel.yz);
	float px = max(fwidth(r), 0.0001);
	float lock = 1.0 - smoothstep(0.049 - px, 0.049 + px, r);
	float cap = 1.0 - smoothstep(0.024 - px, 0.024 + px, r);
	float lip = 1.0 - smoothstep(0.0008 - px, 0.0008 + px, abs(r - 0.025));
	vec3 nut = mix(vec3(0.043, 0.046, 0.051), vec3(0.016), cap);
	nut += vec3(0.27 * lip * min(1.0, 0.001 / px));
	if (branded) {
		// The top-left 512 x 640 of the car's atlas holds the bonnet crest.
		vec2 local = vec2(-outward * wheel.z, -wheel.y);
		vec2 uv = (vec2(256.0, 320.0) + local * (512.0 / 0.034)) / 2048.0;
		vec4 badge = texture(decals, uv);
		nut = mix(nut, badge.rgb, badge.a * cap * (1.0 - smoothstep(0.001, 0.005, px)));
	}
	// The arch shades the inner barrel and the pockets behind the spokes.
	// Keep the spoke crests and the rolled edge in full light.
	float exposed = mix(0.16, 1.0, smoothstep(-0.035, 0.106, outward * wheel.x));
	exposed *= mix(0.53, 1.0, smoothstep(0.0, 0.85, facing));
	ALBEDO = mix(enamel * exposed, nut, lock);
	AO = mix(exposed, 1.0, lock);
	METALLIC = mix(0.06, 0.68 - 0.44 * cap, lock);
	ROUGHNESS = mix(0.28, 0.43, lock);
	CLEARCOAT = 0.32;
	CLEARCOAT_ROUGHNESS = 0.22;
}
