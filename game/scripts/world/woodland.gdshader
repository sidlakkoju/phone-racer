shader_type spatial;
#ifdef BANK_SCRUB
render_mode cull_disabled, specular_disabled, skip_vertex_transform;
#define NO_FLOOD_CARS
#include "res://scripts/world/flood.gdshaderinc"
#else
// A sun-facing card casts onto the ground but would cut a straight seam
// across its camera-facing counterpart. Use baked occlusion on the crown.
render_mode cull_disabled, specular_disabled, shadows_disabled, skip_vertex_transform;
#endif

// Albedo with baked skylight occlusion. RGB operations below are simple
// multipliers; the engine handles the sRGB conversion on Compatibility.
global uniform float world_time;
uniform sampler2D canopy : source_color, filter_linear_mipmap, repeat_disable;
uniform bool detailed = false;
uniform vec3 rain_sun = vec3(0.0);
varying vec3 tint;
varying float crown;

void vertex() {
	// A cylindrical billboard, so trunks stay planted through camera roll
	// and elevation changes. Face each view (including the sun shadow pass).
	vec3 to_eye = PROJECTION_MATRIX[3].w > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	vec3 facing = normalize(vec3(to_eye.x + 0.0001, 0.0, to_eye.z));
	vec3 right = cross(vec3(0.0, 1.0, 0.0), facing);
	float height = VERTEX.y + 0.5;
	float lean = (fract(INSTANCE_CUSTOM.w * 13.0) - 0.5) * 0.2;
	tint = mix(vec3(0.39, 0.54, 0.66), vec3(0.94, 0.85, 0.72), INSTANCE_CUSTOM.z);
	crown = height;
	// The lower branches turn outwards, the tips reach for the sky.
	// Understory grows in cooler filtered light below the main canopy.
	vec3 n = right * (UV.x - 0.5) * 1.58 + facing * 0.58;
	n.y = height * 1.12 + 0.01;
	if (MODEL_MATRIX[1].y < 5.0) {
		tint *= vec3(0.73, 0.84, 0.81);
	}
	vec2 sway = vec2(0.0);
	if (dot(rain_sun, rain_sun) > 0.0) {
		// Gusts travel with the flags. Each crown springs back a little
		// differently. Share the card's lean allowance with the wind.
		vec2 wind = vec2(0.62, -0.78);
		float phase = dot(MODEL_MATRIX[3].xz, wind) * 0.24 - world_time * 1.8;
		float bend = 0.008 * sin(phase) + 0.0025 * sin(phase * 2.19 + INSTANCE_CUSTOM.w * 6.28);
		lean *= 0.65;
		sway = wind * (bend * height * MODEL_MATRIX[1].y);
		n.xz += wind * (bend * height * 8.0);
		// Dark, damp understory and a cooler sheen on exposed leaves.
		// Light transmitted through the tips lifts backlit silhouettes.
		float lit = clamp(dot(n, rain_sun), 0.0, 1.0);
		float back = max(-dot(facing, rain_sun), 0.0);
		tint *= mix(vec3(0.70, 0.79, 0.84), vec3(0.92, 0.97, 0.96), height);
		tint += height * (vec3(0.11, 0.13, 0.15) * lit + vec3(0.13, 0.16, 0.09) * back * back);
	}
	vec3 pos = MODEL_MATRIX[3].xyz + right * (VERTEX.x + lean * height) * MODEL_MATRIX[0].x;
	pos.xz += sway;
	pos.y += height * MODEL_MATRIX[1].y;
#ifdef BANK_SCRUB
	pos.y += dot(pos.xz - MODEL_MATRIX[3].xz, vec2(MODEL_MATRIX[0].y, MODEL_MATRIX[2].y));
#endif
	VERTEX = (VIEW_MATRIX * vec4(pos, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	UV.x = INSTANCE_CUSTOM.w < 0.5 ? 1.0 - UV.x : UV.x;
	if (detailed) {
		// Two broadleaf and two fir crowns from the close-up tree atlas.
		float fir = step(0.25, INSTANCE_CUSTOM.y) * step(0.50, INSTANCE_CUSTOM.x);
		float cell = step(0.5, INSTANCE_CUSTOM.w) + 2.0 * fir;
		vec2 panel = INSTANCE_CUSTOM.x < 0.0 ? vec2(floor(2.99 * INSTANCE_CUSTOM.w), 2.0) : vec2(cell, 1.0);
		UV = (panel + UV) * 0.25;
		tint *= mix(vec3(1.05, 1.06, 1.0), vec3(0.77, 0.88, 1.1), fir);
	} else {
		UV = INSTANCE_CUSTOM.xy + UV * vec2(INSTANCE_CUSTOM.y < 0.25 ? 0.25 : 0.125, 0.5);
	}
}

void fragment() {
	// Limit the footprint to mip 5 (32 texels, including the diagonal).
	// At mip 6 the cell borders start to merge into the adjacent crowns.
	vec2 limit = detailed ? vec2(11.0 / 2048.0) : vec2(22.0 / 2048.0, 22.0 / 1024.0);
	vec4 leaf = textureGrad(canopy, UV, clamp(dFdx(UV), -limit, limit), clamp(dFdy(UV), -limit, limit));
	// Preserve the bright tips in the baked crown while letting light
	// fall off towards the trunk and beneath overlapping branches.
	float exposed = smoothstep(0.23, 0.94, crown);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	float tip = smoothstep(0.21, 0.45, leaf.g);
	float shade = 0.64 + 0.21 * exposed + 0.19 * tip;
#else
	float tip = smoothstep(0.036, 0.17, leaf.g);
	float shade = 0.38 + 0.32 * exposed + 0.34 * tip;
#endif
	ALBEDO = leaf.rgb * tint * shade;
#ifdef BANK_SCRUB
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	EMISSION = srgb_out(flood_light(world, up, lin3(ALBEDO), 1.0, CAMERA_POSITION_WORLD) * exposed);
#endif
	BACKLIGHT = ALBEDO * vec3(0.87, 1.0, 0.67) * exposed * (0.21 + 0.5 * tip);
	ROUGHNESS = 1.0;
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = 0.38;
}
