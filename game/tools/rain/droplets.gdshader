shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled;

uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
uniform vec2 pivot;
uniform vec2 arc;
uniform vec2 reach;
uniform float stroke;
uniform bool side;
uniform float air;
uniform vec4 cycle; // seconds since sweep, last period, time, accumulated airflow
varying vec3 pane;

void vertex() {
	pane = VERTEX;
}

vec3 hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.xxy + v.yzz) * v.zyx);
}

// Return lens slope and coverage. Offset the birth time within each cell
// so individual impacts come and go instead of the whole sheet fading.
vec3 bead(vec2 metres, float density, float age, float stretch) {
	vec2 grid = metres * density * vec2(1.0, stretch);
	vec2 cell = floor(grid);
	vec3 seed = hash(cell);
	float stamp = cycle.z * 0.48 + seed.x;
	vec3 drop = hash(cell + floor(stamp) * 31.0);
	vec2 q = fract(grid) - (0.25 + 0.5 * drop.xy);
	float r = 0.047 + 0.153 * drop.z * drop.z;
	float aa = max(0.015, 0.48 * length(fwidth(grid)));
	float life = smoothstep(0.0, 0.032, fract(stamp)) * (1.0 - smoothstep(0.78, 1.0, fract(stamp)));
	float wet = smoothstep(0.0, 0.16, age - seed.z * (2.6 - 1.3 * air));
	float mask = 1.0 - smoothstep(r - aa, r + aa, length(q));
	return vec3(q / r, mask * wet * life * r / max(r, aa));
}

void fragment() {
	vec2 q = (pane.xz - pivot) * vec2(1.0, 1.057);
	float angle = atan(q.y, q.x);
	float radial = length(q);
	float age = 6.0;
	float wake = 0.0;
	if (!side && radial > reach.x && radial < reach.y && angle > arc.x && angle < arc.y) {
		// Invert the crank motion to get the *last* time the rubber met this
		// point. New water lands behind the blade on both strokes.
		float out_time = stroke * acos(1.0 - 2.0 * (angle - arc.x) / (arc.y - arc.x)) / PI;
		float back_time = 2.0 * stroke - out_time;
		age = cycle.x - back_time;
		if (age < 0.0) age = cycle.x < out_time ? age + cycle.y : cycle.x - out_time;
		wake = exp(-age * 6.0) * (0.5 + 0.5 * sin(radial * 1380.0));
	}
	vec2 glass = side ? vec2(pane.z, pane.y) : q;
	vec2 wind = side ? vec2(1.6, 0.28) : vec2(pane.x * 0.36, 1.0);
	vec3 fine = bead(glass, 64.0, age, 1.0);
	vec3 heavy = bead(glass - wind * cycle.w, 33.0, age, 0.93 - 0.33 * air);
	vec3 drop = heavy.z > fine.z ? heavy : fine;
	vec2 slope = vec2(drop.x, -drop.y);
	vec3 lens = textureLod(scene, SCREEN_UV - slope * vec2(0.012, 0.021), 0.0).rgb;
	float glint = exp(-12.0 * dot(slope + vec2(0.21, 0.56), slope + vec2(0.21, 0.56)));
	vec3 sky = vec3(0.68, 0.76, 0.83);
	vec3 refracted = lens * 0.59 + sky * (glint * 1.48 + 0.2 * max(slope.y, 0.0));
	float haze = 0.013 + 0.095 * wake + (side ? 0.024 : 0.0);
	float cover = drop.z * (0.91 - 0.32 * smoothstep(1.10, 1.17, pane.y));
	ALBEDO = (sky * haze * 0.38 + refracted * cover) / (haze + cover);
	ALPHA = min(haze + cover, 1.0);
}
