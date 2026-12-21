shader_type spatial;
render_mode cull_disabled;

// Repeating carbon tows and perforations need the full pixel footprint.
// The negative mip bias used for upscaling can otherwise bring back a
// sawtooth pattern, most visibly on the roof at grazing camera angles.
uniform sampler2D pattern : source_color, filter_linear_mipmap, repeat_enable;
uniform bool grille;

void fragment() {
	float width = float(textureSize(pattern, 0).x);
	float footprint = max(length(dFdx(UV)), length(dFdy(UV))) * width;
	float lod = log2(max(1.0, footprint * 1.6));
	vec4 detail = textureLod(pattern, UV, lod);
	if (grille) {
		// Integrate wire coverage over the dark radiator cavity instead of
		// cutting individual holes that blink in and out of the depth pass.
		ALBEDO = mix(vec3(0.004), vec3(0.056), detail.a);
		METALLIC = 0.36 * detail.a;
		SPECULAR = 0.35 * detail.a;
		ROUGHNESS = 0.78 - 0.23 * detail.a;
		CLEARCOAT = 0.0;
		CLEARCOAT_ROUGHNESS = 1.0;
	} else {
		ALBEDO = detail.rgb;
		METALLIC = 0.30;
		SPECULAR = 0.5;
		ROUGHNESS = 0.31;
		CLEARCOAT = 0.70;
		CLEARCOAT_ROUGHNESS = 0.16;
	}
}
