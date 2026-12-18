shader_type spatial;
render_mode unshaded;
uniform vec3 top_color : source_color;
uniform vec3 base_color : source_color;
uniform vec3 middle_color : source_color;
uniform float bottom;
uniform float height;
uniform float bands;
varying vec3 local;
varying vec3 face;

void vertex() {
	local = VERTEX;
	face = NORMAL;
}

void fragment() {
	float y = (local.y - bottom) / height;
	float level = (y - local.x * 0.042 - 0.20) / 0.20;
	vec3 navy = vec3(0.008, 0.035, 0.123);
	vec3 cream = vec3(0.93, 0.876, 0.737);
	vec3 band = level < 1.0 / bands ? base_color : (level < 1.0 - 1.0 / bands ? middle_color : top_color);
	vec3 ink = level < 0.0 ? navy : (level < 1.0 ? band : cream);
	float depth = clamp(0.5 - local.z / 0.56, 0.0, 1.0);
	vec3 side = mix(vec3(0.028, 0.092, 0.22), vec3(0.005, 0.014, 0.042), depth);
	ALBEDO = mix(side, ink, step(0.94, face.z)) * (0.22 + 0.78 * smoothstep(0.0, 0.22, y));
}
