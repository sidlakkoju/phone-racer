shader_type sky;
render_mode use_debanding;

// A measured mountain skyline and storm deck. Align the cloud break in
// the second exposure with the light casting shadows across the circuit.
uniform sampler2D storm : filter_linear_mipmap, repeat_enable;
uniform sampler2D clearing : filter_linear_mipmap, repeat_enable;
uniform sampler2D woods : filter_linear_mipmap, repeat_enable;
uniform vec3 to_sun;

void sky() {
	vec3 ray = EYEDIR;
	float height = asin(clamp(ray.y, -1.0, 1.0));
	// The photographed hills stand higher than the real land. Start above them.
	float sea = smoothstep(0.0, 0.3, -ray.z / max(length(ray.xz), 0.01));
	height += 0.42 * exp(-2.2 * max(height, 0.0));
	float az = atan(ray.z, ray.x) / TAU;
	vec2 uv = vec2(az + 0.602, clamp(0.994 - height * (2.0 / PI), 0.002, 0.989));
	vec3 cloud = textureLod(storm, uv, 0.0).rgb;
	float y = dot(cloud, vec3(0.2126,0.7152,0.0722));
	// Preserve the photographed tree line under the windward cloud bank.
	float land = (1.0 - smoothstep(0.12, 0.60, y)) * (1.0 - smoothstep(0.14, 0.30, height));
	vec3 mountains = cloud * vec3(0.60,0.86,0.99) + vec3(0.038, 0.062, 0.088);
	vec3 sky_light = cloud * vec3(0.62,0.76,1.05) * (0.41 + 0.32 * min(1.7,y));
	vec3 right = normalize(cross(to_sun, vec3(0.0,1.0,0.0)));
	vec3 up = cross(right, to_sun);
	float elev = asin(clamp(dot(ray,up),-1.0,1.0));
	vec2 uv2 = vec2(0.59765 + atan(dot(ray,right),dot(ray,to_sun)) / TAU,
		clamp(0.48145 - elev/PI, 0.0, 0.499));
	float cone = max(0.0,dot(ray,to_sun));
	vec3 opening = textureLod(clearing,uv2,0.0).rgb;
	float seam = pow(cone, 3.4) * (1.0 - smoothstep(0.06,0.33,abs(elev)));
	sky_light = mix(sky_light, opening * vec3(1.04,1.01,1.05), seam * 0.34);
	sky_light += vec3(0.42, 0.31, 0.19) * pow(cone,24.0);
	vec3 c = mix(sky_light, mountains + vec3(0.12,0.12,0.105) * seam, land);
	if (AT_CUBEMAP_PASS) {
		vec3 pine = textureLod(woods, SKY_COORDS, 0.0).rgb;
		c = mix(pine * vec3(0.73, 0.84, 0.95), min(c,vec3(9.0)),smoothstep(-0.1,0.34,height));
	} else {
		// Behind the last stand of trees the photographed mountains are
		// further still. Carry the same haze over them, clear of the sky.
		vec3 air = vec3(0.18, 0.235, 0.31) + vec3(0.16, 0.12, 0.093) * seam;
		c = mix(c, air, max(0.81 * land, sea * exp(-max(ray.y, 0.0) * 14.0)));
		c = mix(c, air, smoothstep(0.004, -0.002, ray.y));
	}
	COLOR = c;
}
