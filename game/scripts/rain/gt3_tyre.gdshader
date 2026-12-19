shader_type spatial;
// The three main channels are already cut into the GT3 mesh. Add the
// narrower curved shoulders in rotating wheel space, fading subpixel detail.
uniform vec3 casing; // centre along axle, half-width, rolling radius
varying vec3 wheel;

void vertex() {
	wheel = VERTEX;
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
	float seam = min(abs(depth - 0.026), abs(depth - 0.060));
	float ridge = (1.0 - smoothstep(0.00085 - px * 0.5, 0.00085 + px * 0.5, seam)) * min(1.0, 0.0017 / px);
	float tread = max(channel, cut);
	ALBEDO = vec3(0.017, 0.018, 0.021) * (1.0 - tread * 0.8) + vec3(0.027 * ridge);
	ROUGHNESS = mix(0.38, 0.52, wall) + 0.28 * tread;
	SPECULAR = 0.38;
	CLEARCOAT = mix(0.42, 0.16, wall) * (1.0 - tread);
	CLEARCOAT_ROUGHNESS = 0.22;
}
