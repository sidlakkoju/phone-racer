// Local panel coordinates in millimetres. xy is the slope of the liquid
// surface, z is filtered coverage. Use the same lenses on glass and paint.
vec3 water_hash(vec2 cell) {
	vec3 h = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.xxy + h.yzz) * h.zyx);
}

float water_mask(float distance_mm, float radius, float aa) {
	float edge = 1.0 - smoothstep(radius - aa, radius + aa, distance_mm);
	return edge * smoothstep(0.16, 1.15, radius / aa);
}

// Contact lines stay pinned until the next drop dislodges them. The larger
// drops release first as wind pressure builds, leaving fine spray behind.
vec3 pinned(vec2 pos, float spacing, float aa, float seconds, float wind, float age) {
	vec2 grid = pos / spacing;
	vec3 seed = water_hash(floor(grid));
	float stamp = seconds * (0.19 + 0.28 * seed.y) + seed.x;
	float life = fract(stamp);
	vec3 rnd = water_hash(floor(grid) + floor(stamp) * 13.71 + 0.43);
	float radius = spacing * (0.047 + 0.111 * rnd.z * rnd.z);
	float growth = smoothstep(0.0, 0.12, life) * (1.0 - smoothstep(0.78, 1.0, life));
	float keep = smoothstep(0.28, 0.51, seed.z - wind * radius * 0.18);
	keep *= smoothstep(0.0, 0.2, age - 0.06 - rnd.y * 1.13);
	vec2 offset = (fract(grid) - mix(vec2(0.19), vec2(0.81), rnd.xy)) * spacing;
	offset.y *= 0.87 + 0.26 * seed.x;
	radius *= 0.45 + 0.55 * growth;
	float mask = water_mask(length(offset), radius, aa) * keep * growth;
	return vec3(offset / radius, mask);
}

// Independent lanes of drops break loose at different speeds. A rounded
// leading edge pinches into a shallow, broken wake behind each moving lens.
vec3 running_water(vec2 pos, vec2 along, float travel, float stretch, float aa) {
	vec2 across = vec2(along.y, -along.x);
	vec2 uv = vec2(dot(across, pos), dot(along, pos));
	float lane = floor(uv.x / 27.0);
	float speed = water_hash(vec2(lane, 2.36)).y;
	float v = (uv.y - travel * (0.45 + speed)) / 210.0 + speed * 73.1;
	vec3 rnd = water_hash(vec2(lane, floor(v)));
	float s = uv.y + lane * 93.0;
	float bend = 1.7 * sin(s * 0.039) + 0.53 * sin(s * 0.117);
	float x = mod(uv.x, 27.0) - mix(6.0, 21.0, rnd.x) + bend;
	float y = (fract(v) - 0.80) * 210.0;
	float r = 1.95 + 1.75 * rnd.z;
	float len = (1.2 + stretch * (2.1 + rnd.x)) * r;
	float neck = smoothstep(-len, 0.0, y);
	vec2 cap = vec2(x / mix(0.44, 1.0, neck), y / (y < 0.0 ? len / r : 1.0));
	float head = water_mask(length(cap), r, aa);
	float tail = smoothstep(-29.0 - stretch * (56.0 + 78.0 * rnd.z), -len * 0.45, y);
	float width = r * (0.44 + 0.24 * stretch + 0.17 * sin(0.23 * s)) * tail;
	float film = water_mask(abs(x), width, aa) * (1.0 - smoothstep(-len, 0.0, y));
	vec2 wake = vec2(x / max(0.1, width), 0.0);
	vec2 slope = mix(wake, cap / r, smoothstep(-0.2, 0.2, head - film));
	float coverage = max(head, film) * smoothstep(0.24, 0.59, rnd.y);
	return vec3(across * slope.x + along * slope.y, coverage);
}

vec3 water_layer(vec2 pos, vec2 wind_dir, float downhill, vec4 clock, float wind, float age, float aa) {
	vec3 drop = pinned(pos, 21.0, aa, clock.z, wind, age);
	// Rotate the fine mist independently of the larger beads.
	mat2 turn = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	vec3 fine = pinned(turn * pos, 9.0, aa, clock.z, wind, age);
	if (fine.z > drop.z) drop = vec3(fine.xy * turn, fine.z);

	vec3 flow = vec3(0.0);
	if (wind < 1.0 && abs(downhill) > 0.075) {
		flow = running_water(pos, vec2(0.0, sign(downhill)), clock.z * 23.0, 0.0, aa);
		flow.z *= smoothstep(0.075, 0.46, abs(downhill)) * (1.0 - wind);
	}
	if (wind > 0.0) {
		// cycle.w integrates 0.091 * air - 0.005 per simulation second.
		// Distance stays continuous through braking and freezes with pause.
		float travel = (clock.w + 0.005 * clock.z) * 3850.0;
		vec3 slip = running_water(pos, normalize(wind_dir), travel, wind, aa);
		slip.z *= wind;
		if (slip.z > flow.z) flow = slip;
	}
	flow.z *= smoothstep(0.12, 1.16, age);
	return flow.z > drop.z ? flow : drop;
}

// Blend the dominant projections around curved shoulders. Axes stay fixed
// on the mesh as the car turns, a door swings open or the wing pivots.
vec4 surface_water(vec3 metres, vec3 axis, vec3 down, vec4 clock, float air_speed, float age) {
	vec3 p = metres * 1000.0;
	float aa = max(0.08, 0.43 * sqrt(length(cross(dFdx(p), dFdy(p)))));
	if (aa > 12.0) return vec4(0.0);
	// Choose a fixed downhill direction, then fade drainage out on level
	// panels. Never rotate the lanes with changing pitch or airspeed.
	vec3 normal = normalize(axis);
	vec3 gravity = down - normal * dot(normal, down);
	vec3 n = abs(normal);
	float dominant = max(max(n.x, n.y), n.z);
	vec3 weight = smoothstep(vec3(dominant - 0.18), vec3(dominant), n);
	weight /= weight.x + weight.y + weight.z;
	float wind = smoothstep(0.015, 0.74, air_speed);
	vec4 water = vec4(0.0);
	if (weight.y > 0.0) {
		vec3 top = water_layer(p.xz, vec2(0.0, 1.0), gravity.z, clock, wind, age, aa);
		water = vec4(top.x, 0.0, top.y, top.z * weight.y);
	}
	if (weight.x > 0.0) {
		vec3 side = water_layer(p.zy, vec2(1.0, -0.125), gravity.y, clock, wind, age, aa);
		if (weight.x * side.z > water.w) water = vec4(0.0, side.y, side.x, side.z * weight.x);
	}
	if (weight.z > 0.0) {
		vec3 end = water_layer(p.xy, vec2(0.0, -sign(normal.z)), gravity.y, clock, wind, age, aa);
		if (weight.z * end.z > water.w) water = vec4(end.xy, 0.0, end.z * weight.z);
	}
	// A spherical cap bends the reflection most strongly at the meniscus.
	vec3 slope = water.xyz * inversesqrt(max(0.35, 1.0 - 0.68 * dot(water.xyz, water.xyz)));
	return vec4(slope, water.w * (1.0 - smoothstep(5.0, 12.0, aa)));
}

vec3 water_normal(vec3 normal, vec3 slope, mat3 basis) {
	vec3 bend = mat3(normalize(basis[0]), normalize(basis[1]), normalize(basis[2])) * slope;
	return normalize(normal + (bend - normal * dot(normal, bend)));
}

// The neutral material pass in Path has no reflection probe for transparent
// surfaces. Approximate the bright half of the storm sky in the reflected
// ray, plus a weaker inverted image through the water (IOR 1.333).
vec3 water_light(vec3 panel, vec3 cap, vec3 view, vec3 up) {
	vec3 transmitted = refract(-view, cap, 1.0 / 1.333);
	float through = smoothstep(0.04, 0.41, dot(reflect(transmitted, panel), up));
	float sky = smoothstep(0.12, 0.75, dot(reflect(-view, cap), up));
	float incidence = clamp(dot(cap, view), 0.0, 1.0);
	float fresnel = 0.024 + 0.22 * pow(1.0 - incidence, 4.0);
	float tilt = dot(cap - panel, up);
	float highlight = sky * (fresnel + 0.57 * smoothstep(0.08, 0.56, tilt));
	float focus = through * 0.19 * smoothstep(0.03, 0.52, -tilt);
	return vec3(0.78, 0.89, 1.0) * (highlight + focus) * smoothstep(0.0, 0.19, incidence);
}
