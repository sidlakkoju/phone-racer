// Metres in the plane of a panel. Larger beads break loose and draw a
// winding, narrowing channel behind them. Return lens slope and coverage.
// The stagger and flow rate vary between rivulets, so there is no common
// rain animation loop. The axes follow gravity and the local slipstream.
vec3 runoff(vec2 pane_uv, vec2 flow_dir, float travel) {
	vec2 along = normalize(flow_dir);
	vec2 across = vec2(along.y, -along.x);
	vec2 uv = vec2(dot(across, pane_uv), dot(along, pane_uv)) * 21.0;
	float aa = max(0.012, 0.42 * length(fwidth(uv)));
	float cross_aa = max(0.012, 0.45 * fwidth(uv.x));
	float column = floor(uv.x);
	float seed = fract(0.75487 * column + 0.3989);
	float v = (uv.y - travel * (0.65 + 0.57 * seed)) * 0.18 + seed * 7.0;
	vec3 h = fract(vec3(column, floor(v), column) * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	vec3 rand = fract((h.xxy + h.yzz) * h.zyx);
	float s = uv.y + seed * 78.0;
	float turn = sin(3.6 * s) * 0.039 + sin(8.7 * s) * 0.012;
	vec2 q = vec2(fract(uv.x) - 0.29 - rand.x * 0.42 + turn, (fract(v) - 0.80) * 5.55);
	float rad = 0.077 + 0.083 * rand.z;
	float width = rad * (0.34 + 0.17 * cos(16.0 * s)) * smoothstep(-3.6, -0.1, q.y);
	vec2 head = q * vec2(1.0, 0.76);
	float drop = (1.0 - smoothstep(rad - aa, rad + aa, length(head))) * min(1.0, rad / aa);
	float line = (1.0 - smoothstep(width - cross_aa, width + cross_aa, abs(q.x))) * min(1.0, width / cross_aa);
	line *= 1.0 - smoothstep(-0.095, -0.02, q.y);
	vec2 slope = line > drop ? vec2(clamp(q.x / max(width, cross_aa), -1.0, 1.0), 0.08) : head / rad;
	return vec3(across * slope.x + along * slope.y, max(0.72 * line, drop) * smoothstep(0.11, 0.47, rand.y));
}

// Keep the texture anchored to the panel as air speed changes. The faster
// channels take over progressively without rotating puddles around the origin.
vec3 glass_runoff(vec2 p, bool side_glass, float wind_speed, vec4 timing) {
	vec3 gravity = runoff(p, vec2(0.0, -1.0), timing.z * 0.75);
	vec2 stream = side_glass ? vec2(1.0, -0.13) : vec2(0.09 * p.x, 1.0);
	vec3 slip = runoff(p, stream, timing.z * 0.4 + timing.w * 80.0);
	float wind = smoothstep(0.12, 0.68, wind_speed);
	gravity.z *= 1.0 - wind;
	slip.z *= wind;
	return gravity.z > slip.z ? gravity : slip;
}
