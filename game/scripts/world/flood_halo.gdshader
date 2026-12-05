shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;

uniform float energy = 0.0;
uniform vec3 tint = vec3(1.0);
uniform float core_weight = 1.0;
uniform float veil_weight = 0.08;
uniform float veil_falloff = 5.0;
uniform float lift = 0.0;
uniform float facing_power = 5.0;

varying vec4 aim;
varying vec3 centre;

void vertex() {
	aim = INSTANCE_CUSTOM;
	centre = MODEL_MATRIX[3].xyz;
	vec3 pos = centre + normalize(CAMERA_POSITION_WORLD - centre) * lift;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], vec4(pos, 1.0));
}

void fragment() {
	vec2 c = UV * 2.0 - 1.0;
	float r2 = dot(c, c);
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - centre);
	float facing = clamp(dot(to_cam, aim.xyz * 2.0 - 1.0), 0.0, 1.0);
	float core = exp(-r2 * 30.0) * core_weight;
	float veil = exp(-r2 * veil_falloff) * veil_weight;
	float a = (core + veil) * (1.0 - smoothstep(0.7, 1.0, r2));
	ALBEDO = tint * energy * a * (0.005 + pow(facing, facing_power)) * aim.w;
}
