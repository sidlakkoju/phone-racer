shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float lod = 3.2;
uniform float saturation = 1.3;
uniform vec3 tint = vec3(0.055);

void fragment() {
	vec2 d = SCREEN_PIXEL_SIZE * exp2(lod) * 0.75;
	vec3 b = textureLod(screen_tex, SCREEN_UV, lod).rgb * 0.36;
	b += textureLod(screen_tex, SCREEN_UV + vec2(d.x, d.y), lod).rgb * 0.16;
	b += textureLod(screen_tex, SCREEN_UV + vec2(-d.x, d.y), lod).rgb * 0.16;
	b += textureLod(screen_tex, SCREEN_UV + vec2(d.x, -d.y), lod).rgb * 0.16;
	b += textureLod(screen_tex, SCREEN_UV + vec2(-d.x, -d.y), lod).rgb * 0.16;
	float l = dot(b, vec3(0.2126, 0.7152, 0.0722));
	b = max(mix(vec3(l), b, saturation), vec3(0.0));
	COLOR = vec4(mix(b, tint, COLOR.r), COLOR.a);
}
