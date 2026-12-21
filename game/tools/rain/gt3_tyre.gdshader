shader_type spatial;
// The three main channels are already cut into the GT3 mesh. Add the
// narrower curved shoulders in rotating wheel space, fading subpixel detail.
uniform vec3 casing; // centre along axle, half-width, rolling radius
uniform sampler2D mould : filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool branded;
varying vec3 wheel;
varying vec3 radial;

void vertex() {
	wheel = VERTEX;
	radial = mat3(MODELVIEW_MATRIX) * vec3(0.0, VERTEX.yz);
}

void fragment() {
	float x = abs(wheel.x - casing.x) / casing.y;
	float angle = atan(wheel.y, wheel.z) / TAU;
	float depth = casing.z - length(wheel.yz);
	float wall = smoothstep(0.79, 0.94, x);
	float pitch = angle * 64.0 + 0.79 * x * x;
	float aa = max(0.01, fwidth(pitch));
	float cut = (1.0 - smoothstep(0.077 - aa * 0.5, 0.077 + aa * 0.5, abs(fract(pitch) - 0.5)))
		* smoothstep(0.31, 0.41, x) * (1.0 - wall) * min(1.0, 0.155 / aa);
	float channel = smoothstep(0.002, 0.005, depth) * (1.0 - smoothstep(0.51, 0.64, x));
	float px = max(0.0001, fwidth(depth));
	// Front and rear moulds occupy separate rows. Keep the slopes in
	// wheel space so grazing light catches the rotating raised lettering.
	float rear = step(0.36, casing.z);
	float v = (depth - 0.012) / (0.058 + rear * 0.004);
	float u = angle * 2.0 * sign(wheel.x);
	vec2 raw = vec2(u * 0.9375, v * 0.5);
	vec2 dx = dFdx(raw), dy = dFdy(raw);
	float letter = 0.0;
	if (branded && wall > 0.05 && v > 0.0 && v < 1.0) {
		vec2 uv = vec2(fract(u) * 0.9375, (v + rear) * 0.5);
		vec3 relief = textureGrad(mould, uv, dx, dy).rgb;
		float emboss = wall * (1.0 - smoothstep(0.002, 0.008, px));
		vec2 slope = (relief.rg * 2.0 - 1.0) * 0.24;
		vec3 outward = normalize(radial);
		vec3 along = cross(outward, NORMAL);
		NORMAL = normalize(NORMAL + (along * slope.x - outward * slope.y) * emboss);
		letter = relief.b * emboss;
	}
	float tread = max(channel, cut);
	ALBEDO = vec3(0.022, 0.023, 0.026) * (1.0 - tread * 0.8) + vec3(0.055 * letter);
	ROUGHNESS = mix(0.48, 0.60, wall) + 0.18 * tread + 0.05 * letter;
	SPECULAR = 0.33;
}
