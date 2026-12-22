shader_type spatial;
render_mode cull_disabled, specular_disabled, shadows_disabled, skip_vertex_transform;

// Only for the desktop belt beyond the planted forest. The camera and
// shadow views both keep the base of the tree at its terrain sample.
global uniform float world_time;
uniform sampler2D canopy : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 rain_sun = vec3(0.0);
varying vec3 tint;
varying float height;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	vec3 to_eye = PROJECTION_MATRIX[3].w > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - base;
	vec3 facing = normalize(vec3(to_eye.x + 0.0001, 0.0, to_eye.z));
	vec3 right = cross(vec3(0.0, 1.0, 0.0), facing);
	height = VERTEX.y + 0.5;
	float lean = (fract(INSTANCE_CUSTOM.w * 13.0) - 0.5) * 0.18;
	float storm = step(0.1, dot(rain_sun, rain_sun));
	vec2 wind = vec2(0.62, -0.78);
	float phase = dot(base.xz, wind) * 0.24 - world_time * 1.8;
	float sway = (0.003 + 0.004 * storm) * sin(phase) * height * height;
	vec3 pos = base + right * (VERTEX.x + lean * height) * MODEL_MATRIX[0].x;
	pos.xz += wind * MODEL_MATRIX[1].y * sway;
	pos.y += MODEL_MATRIX[1].y * height;
	VERTEX = (VIEW_MATRIX * vec4(pos, 1.0)).xyz;

	// Light a rounded crown even at distances where it spans a few pixels.
	vec3 n = right * (UV.x - 0.5) * 1.6 + facing * 0.54;
	n.y = 1.35 * height - 0.29;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float fir = step(0.25, INSTANCE_CUSTOM.y) * step(0.50, INSTANCE_CUSTOM.x);
	float mirrored = step(0.5, INSTANCE_CUSTOM.w);
	float cell = mirrored + 2.0 * fir;
	vec2 panel = INSTANCE_CUSTOM.x < 0.0 ? vec2(floor(2.99 * INSTANCE_CUSTOM.w), 2.0) : vec2(cell, 1.0);
	UV.x = mirrored == 0.0 ? 1.0 - UV.x : UV.x;
	UV = (panel + UV) * 0.25;
	tint = mix(vec3(0.45, 0.62, 0.76), vec3(0.95, 0.87, 0.62), INSTANCE_CUSTOM.z);
	tint *= mix(vec3(1.0), vec3(0.58, 0.75, 0.96), fir);
	if (INSTANCE_CUSTOM.x < 0.0) {
		tint *= vec3(0.62, 0.77, 0.65);
	}
	tint *= mix(vec3(1.0), vec3(0.78, 0.85, 0.92), storm);
}

void fragment() {
	vec2 limit = vec2(11.0 / 2048.0);
	vec4 leaf = textureGrad(canopy, UV, clamp(dFdx(UV), -limit, limit), clamp(dFdy(UV), -limit, limit));
	if (leaf.a < 0.40) {
		discard;
	}
	// Light falls off inside the lower, sheltered crown. Separate the
	// exposed outer tips even after the entire tree has become one card.
	float tip = smoothstep(0.032, 0.16, leaf.g);
	float exposed = smoothstep(0.25, 0.99, height);
	ALBEDO = leaf.rgb * tint * (0.29 + 0.55 * exposed + 0.27 * tip);
	BACKLIGHT = ALBEDO * vec3(1.0, 1.1, 0.63) * exposed * (0.31 + tip * 0.73);
	ROUGHNESS = 1.0;
}
