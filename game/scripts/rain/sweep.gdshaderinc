// Both sides of the glass use the same sweep. A second blade follows the
// same crank with a different origin and span on the GT3 RS.
uniform vec2 pivot;
uniform vec2 arc;
uniform vec2 reach;
uniform float stroke;
uniform bool tandem;
uniform vec2 second_pivot;
uniform vec2 second_reach;

vec2 sweep_coords(vec3 pane) {
	if (tandem) {
		return vec2(pane.x, (pane.z + 0.94 - 0.39 * pane.x * pane.x) * 1.134) - pivot;
	}
	return (pane.xz - pivot) * vec2(1.0, 1.057);
}

// Return seconds since the blade last passed, and the distance down it.
// Invert the crank on both strokes, including the previous return stroke.
vec2 last_pass(vec2 q, vec2 span, vec2 cycle_time) {
	float a = atan(q.y, q.x);
	float r = length(q);
	if (r <= span.x || r >= span.y || a <= arc.x || a >= arc.y) return vec2(10.0, r);
	float t = stroke * acos(1.0 - 2.0 * (a - arc.x) / (arc.y - arc.x)) / PI;
	float age = cycle_time.x - (2.0 * stroke - t);
	if (age < 0.0) age = cycle_time.x < t ? age + cycle_time.y : cycle_time.x - t;
	return vec2(age, r);
}

vec2 sweep(vec2 p, vec2 cycle_time) {
	vec2 result = last_pass(p, reach, cycle_time);
	if (tandem) {
		vec2 other = last_pass(p + pivot - second_pivot, second_reach, cycle_time);
		if (other.x < result.x) result = other;
	}
	return result;
}
