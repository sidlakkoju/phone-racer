shader_type spatial;

// The Roadster atlas carries the original moulded sidewall lettering and
// tread cuts. Distance from the axle is independent of side and rotation.
uniform sampler2D markings : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float radius;
varying vec3 tire;

void vertex() {
	tire = VERTEX;
}

void fragment() {
	float radial = length(tire.yz);
	float wall = smoothstep(0.004, 0.015, radius - radial);
	float ink = texture(markings, UV).r;
	float letters = smoothstep(0.021, 0.034, ink) * wall;
	// Mold rings run just inside the shoulder, beyond the raised lettering.
	float px = max(0.0001, fwidth(radial));
	float ring = 1.0 - smoothstep(0.00065 - px * 0.5, 0.00065 + px * 0.5,
		abs(radial - radius + 0.015));
	ring *= min(1.0, 0.0013 / px);
	ALBEDO = vec3(0.94, 0.98, 1.0) * (ink * 1.15 + letters * 0.12 + ring * 0.07);
	NORMAL_MAP = texture(relief, UV).rgb;
	NORMAL_MAP_DEPTH = 1.6;
	SPECULAR = 0.39;
	ROUGHNESS = mix(0.39, 0.56, wall) + letters * 0.12;
	CLEARCOAT = mix(0.46, 0.18, wall);
	CLEARCOAT_ROUGHNESS = 0.24;
}
