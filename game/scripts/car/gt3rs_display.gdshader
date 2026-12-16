shader_type spatial;
render_mode unshaded;

uniform sampler2D instruments : source_color, filter_linear, repeat_disable;

void fragment() {
	// The live viewport has no mipmaps. Average four quadrants of the
	// projected pixel so fine strokes don't vanish as the camera moves.
	// Reduce the footprint to a single bilinear sample when zoomed in.
	vec2 size = vec2(textureSize(instruments, 0));
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec2 x = dx * (0.25 * smoothstep(1.0, 2.0, length(dx * size)));
	vec2 y = dy * (0.25 * smoothstep(1.0, 2.0, length(dy * size)));
	ALBEDO = 0.25 * (texture(instruments, UV - x - y).rgb
		+ texture(instruments, UV + x - y).rgb
		+ texture(instruments, UV - x + y).rgb
		+ texture(instruments, UV + x + y).rgb);
}
