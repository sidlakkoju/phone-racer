#ifndef DETAIL_FILTER
#define DETAIL_FILTER filter_linear_mipmap
#endif

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, DETAIL_FILTER, repeat_enable;
uniform sampler2D normal_tex : hint_normal, DETAIL_FILTER, repeat_enable;
uniform sampler2D emission_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D grime_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float use_orm = 1.0;
uniform float use_normal = 1.0;
uniform float normal_depth = 1.0;
uniform float vertex_ao = 1.0;
uniform float ao_strength = 0.8;
uniform float grime_strength = 0.0;
uniform float grime_scale = 30.0;
uniform float roughness_scale = 1.0;
uniform float metallic_scale = 1.0;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform float alpha_cut = 0.4;
uniform float alpha_gain = 1.0;
#ifdef FLAG_WAVE
uniform float wave_amp = 0.3;
uniform float wave_speed = 6.5;
uniform float flag_length = 2.4;
#endif
#ifdef LAMP
instance uniform vec4 lamp_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
instance uniform float lamp_energy = 0.0;
#endif

global uniform float gfx_dither;
instance uniform vec4 lod_fade = vec4(0.0);

varying vec3 world_pos;
varying flat vec2 lod_keep;

float lod_dither(vec2 p) {
	p += 5.588238 * mod(floor(TIME * 120.0), 64.0) * gfx_dither;
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void vertex() {
	lod_keep = vec2(1.0);
	if (!IN_SHADOW_PASS && lod_fade.z + lod_fade.w > 0.0) {
		float d = distance(MODEL_MATRIX[3].xyz, CAMERA_POSITION_WORLD);
		if (lod_fade.z > 0.0) {
			lod_keep.x = clamp((d - lod_fade.x + lod_fade.z) / (2.0 * lod_fade.z), 0.0, 1.0);
		}
		if (lod_fade.w > 0.0) {
			lod_keep.y = clamp((lod_fade.y + lod_fade.w - d) / (2.0 * lod_fade.w), 0.0, 1.0);
		}
	}
#ifdef FLAG_WAVE
	float u = UV2.x;
	float v = UV2.y;
	float ph = dot(NODE_POSITION_WORLD.xz, vec2(0.37, 0.21));
	float t = TIME * wave_speed;
	float k1 = 4.6;
	float k2 = 10.5;
	float p1 = u * k1 - t + ph + v * 0.5;
	float p2 = u * k2 - t * 1.6 + ph * 1.3 - v * 1.2;
	float gust = 0.75 + 0.25 * sin(TIME * 0.7 + ph);
	float amp = wave_amp * gust * u;
	float w = (sin(p1) + 0.35 * sin(p2)) * amp;
	float dw = (cos(p1) * k1 + 0.35 * cos(p2) * k2) * amp + (sin(p1) + 0.35 * sin(p2)) * wave_amp * gust;
	float dwdv = (cos(p1) * 0.5 - 0.35 * 1.2 * cos(p2)) * amp;
	VERTEX.z += w;
	VERTEX.x -= u * (0.04 + 0.05 * (1.0 - gust)) * flag_length * (0.7 + 0.3 * cos(p1));
	VERTEX.y -= u * u * (0.12 * (1.2 - gust)) + 0.03 * u * sin(p1 * 0.5);
	NORMAL = normalize(vec3(-dw / flag_length, -dwdv / 1.6, 1.0));
	TANGENT = normalize(vec3(1.0, 0.0, dw / flag_length));
	BINORMAL = normalize(cross(NORMAL, TANGENT));
#endif
	if (lod_keep.x <= 0.0 || lod_keep.y <= 0.0) {
		VERTEX = vec3(0.0);
	}
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (lod_keep.x < 1.0 || lod_keep.y < 1.0) {
		float h = lod_dither(FRAGCOORD.xy);
		if (h < 1.0 - lod_keep.x || h >= lod_keep.y) {
			discard;
		}
	}
	vec4 a = texture(albedo_tex, UV);
	vec3 c = a.rgb * tint * mix(vec3(1.0), COLOR.rgb, vertex_ao);
	if (grime_strength > 0.0) {
		vec2 g_uv = vec2((world_pos.x + world_pos.z) * 0.7071 / grime_scale, world_pos.y / (grime_scale * 0.4) + (world_pos.x - world_pos.z) * 0.013);
		float g = texture(grime_tex, g_uv).r;
		c *= mix(1.0 - grime_strength, 1.0, g);
	}
	ALBEDO = c;
	vec3 orm = mix(vec3(1.0, 0.8, 0.0), texture(orm_tex, UV).rgb, use_orm);
	ROUGHNESS = clamp(orm.g * roughness_scale, 0.04, 1.0);
	METALLIC = orm.b * metallic_scale;
	AO = mix(1.0, orm.r, ao_strength * use_orm);
	AO_LIGHT_AFFECT = 0.2;
	if (use_normal > 0.5) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
	vec3 e = emission_color * emission_energy * texture(emission_tex, UV).rgb;
#ifdef LAMP
	e += lamp_color.rgb * lamp_energy * (0.25 + 0.75 * smoothstep(0.02, 0.25, max(a.r, max(a.g, a.b))));
#endif
	EMISSION = e;
#ifdef ALPHA_FENCE
	ALPHA = clamp(a.a * alpha_gain, 0.0, 1.0);
#endif
#ifdef ALPHA_CUT
	ALPHA = a.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
#endif
}
