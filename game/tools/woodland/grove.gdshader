shader_type spatial;
render_mode cull_disabled;
#ifdef BANK_SCRUB
#define NO_FLOOD_CARS
#include "res://scripts/world/flood.gdshaderinc"
#endif

// The high part of the alpha range carries the light reaching each
// branch. RGB encodes an outward normal for its curved leaf cluster.
global uniform float world_time;
uniform sampler2D canopy : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D bark : source_color, filter_linear_mipmap;
uniform float wet = 0.0;
uniform vec2 tree_fade;
uniform vec2 scrub_fade;

varying flat vec3 transition;
varying vec3 tint;
varying float exposed;
varying float birch;
varying float translucency;
varying float facing;

void vertex() {
	vec2 root = MODEL_MATRIX[3].xz;
	// The shadow camera moves independently of the eye. Use the main
	// camera and a single distance per plant, for every pass and branch.
	bool crown = INSTANCE_CUSTOM.a >= 2.0;
	vec2 band = INSTANCE_CUSTOM.a < 0.0 ? scrub_fade : tree_fade;
	float dist = distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, MODEL_MATRIX[3].xyz);
	float blend = smoothstep(band.x, band.y, dist);
	float seed = fract(dot(root, vec2(0.457, 0.289)));
	transition = vec3(blend, seed, float(crown));
	float height = clamp(VERTEX.y, 0.0, 1.0);
	bool spruce = INSTANCE_CUSTOM.a >= 4.0;
	if (spruce) {
		// Taper a spray of the same needles to the full height of the
		// spruce. The horizon pines have much higher bare trunks.
		VERTEX.x *= 1.17 - height * 0.96;
	}
	float flex = height * height;
	vec2 wind = vec2(0.62, -0.78);
	// Each tree grows towards a slightly different gap in the canopy.
	// Angular sway and growth follow the same stiffness curve.
	vec2 lean = (fract(root * vec2(0.324, 0.213)) - 0.5) * (0.13 * flex);
	if (!crown) {
		VERTEX.xz += lean;
	}
	float phase = 0.24 * dot(root, wind) - world_time * 1.8;
	float bend = flex * (sin(phase) + 0.34 * sin(phase * 2.28));
	exposed = clamp(0.6 * height + 1.12 * length(VERTEX.xz), 0.0, 1.0);
	facing = 1.0;
	tint = (COLOR.a - 0.27) * 2.0 * INSTANCE_CUSTOM.rgb;
	if (crown) {
		// Turn about the original foot and keep a rounded lighting envelope.
		vec2 eye = normalize(CAMERA_POSITION_WORLD.xz - root + vec2(0.0001));
		vec2 right = vec2(eye.y, -eye.x);
		vec2 n = eye * 0.46 + right * (VERTEX.x * 1.65);
		NORMAL = normalize(vec3(n.x, 1.35 * height - 0.32, n.y));
		VERTEX.xz = VERTEX.x * right + lean;
		if (spruce) {
			if (INSTANCE_CUSTOM.a > 4.5) {
				UV.x = 1.0 - UV.x;
			}
			UV.y *= 0.94;
			UV = (UV + vec2(1.0, 3.0)) * 0.25;
			tint = INSTANCE_CUSTOM.rgb * (0.75 + 0.09 * height);
		} else {
			UV = (UV + vec2(INSTANCE_CUSTOM.a - 2.0, 1.0)) * 0.25;
			tint = INSTANCE_CUSTOM.rgb * (0.61 + 0.42 * height);
		}
	} else if (COLOR.a > 0.25) {
		// Face each leaf against its own sight line. A camera pan
		// around a fixed eye must leave coverage unchanged.
		vec3 sight = PROJECTION_MATRIX[3].w > 0.5 ? vec3(0.0, 0.0, 1.0)
			: normalize((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
		facing = abs(dot(normalize(MODELVIEW_NORMAL_MATRIX * NORMAL), sight));
		float twitch = dot(root, vec2(0.47, 0.89)) + dot(VERTEX, vec3(8.0, 14.0, 9.0));
		bend += 0.37 * exposed * sin(5.8 * world_time + twitch);
		// Local branch curvature and the tree's outer envelope both
		// contribute to lighting, even for the reverse of a leaf.
		vec3 radial = normalize(vec3(VERTEX.x, 0.06 + 0.27 * height, VERTEX.z));
		NORMAL = normalize((COLOR.rgb * 2.0 - 1.0) + radial * 1.27 + vec3(0.0, 0.30, 0.0));
	}
	vec2 local_wind = wind * mat2(normalize(MODEL_MATRIX[0].xz), normalize(MODEL_MATRIX[2].xz));
	VERTEX.xz += local_wind * (0.0032 + 0.0021 * wet) * bend;
	birch = INSTANCE_CUSTOM.a * smoothstep(0.04, 0.29, height);
	// Empty plants in a partially visible batch emit no fragments.
	if (crown ? blend <= 0.0 : blend >= 1.0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	translucency = 0.0;
	if (COLOR.a < 0.25) {
		vec3 wood = texture(bark, UV).rgb;
		float fleck = texture(bark, UV * vec2(0.29, 1.6)).g;
		vec3 silver = vec3(0.36, 0.33, 0.29) * smoothstep(0.044, 0.139, fleck);
		ALBEDO = mix(wood * vec3(0.66, 0.69, 0.71), silver, birch);
		ALBEDO *= 1.0 - 0.29 * wet;
		ROUGHNESS = 0.92 - 0.2 * wet;
		SPECULAR = 0.14;
	} else {
		// Limit the footprint to the active atlas cell at distance.
		vec2 limit = vec2(10.0 / 2048.0);
		vec4 leaf = textureGrad(canopy, UV, clamp(0.62 * dFdx(UV), -limit, limit), clamp(0.62 * dFdy(UV), -limit, limit));
		// Cull compressed streaks on edge-on sprays gradually, by
		// reducing leaf coverage near a grazing angle.
		float coverage = smoothstep(0.014, 0.197, facing);
		if (leaf.a * coverage < 0.46) {
			discard;
		}
		if (!FRONT_FACING) {
			NORMAL = -NORMAL;
		}
		float tip = smoothstep(0.036, 0.143, leaf.g);
		vec3 light = mix(vec3(0.52, 0.65, 0.77), vec3(1.13, 1.06, 1.01), exposed);
		vec3 shade = mix(vec3(0.66, 0.76, 0.89), vec3(1.18, 1.13, 1.12), tip);
		ALBEDO = leaf.rgb * tint * light * shade * mix(vec3(1.0), vec3(0.75, 0.84, 0.89), wet);
		translucency = (0.16 + tip * 0.84) * (0.34 + exposed * 0.66);
		ROUGHNESS = 0.85 - 0.21 * tip - wet * (0.15 * exposed + 0.23 * tip);
		SPECULAR = 0.11 + 0.24 * wet * tip;
#ifdef BANK_SCRUB
		vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 n = normalize(vec3(0.0, 1.3, 0.0) + mat3(INV_VIEW_MATRIX) * NORMAL);
		EMISSION = flood_light(world, n, ALBEDO, ROUGHNESS, CAMERA_POSITION_WORLD) * (0.26 + 0.65 * exposed);
#endif
	}
	// Complementary screen-door coverage. All the overlapping leaves
	// of a tree agree, so a dense canopy cannot fill the fade back in.
	if (transition.x > 0.0 && transition.x < 1.0) {
		float noise = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))) + transition.y);
		if ((noise < transition.x) != (transition.z > 0.5)) {
			discard;
		}
	}
}

void light() {
	float n = dot(NORMAL, LIGHT);
	float through = max(-dot(VIEW, LIGHT), 0.0);
	float wrap = max(0.0, n + 0.19) * 0.84;
	float scatter = (0.17 + 0.86 * through * through) * translucency;
	vec3 transmitted = vec3(1.12, 1.04, 0.58) * scatter;
	// Diffuse skylight filters through several layers of needles.
	float shade = LIGHT_IS_DIRECTIONAL ? mix(ATTENUATION, 1.0, 0.36 + 0.16 * translucency) : ATTENUATION;
	DIFFUSE_LIGHT += (wrap + transmitted) * (LIGHT_COLOR * (shade / PI));
	// Wet exposed leaves catch a broad silvery glint.
	float glint = pow(max(0.0, dot(normalize(VIEW + LIGHT), NORMAL)), 16.0);
	SPECULAR_LIGHT += LIGHT_COLOR * (0.047 * wet * translucency * glint * ATTENUATION);
}
