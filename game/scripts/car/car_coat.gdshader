shader_type spatial;
// The clear coat over the web version's car paint, drawn as a second pass (see
// car_finish.gd). It is a black, glossy dielectric: the renderer lights it with
// the sky's reflection and the sun's highlight, and it covers the paint by its
// Fresnel, so the paint shows through where the coat is clear and gives way to
// the reflection at grazing angles, as a real coat does.
//
// The web version reflects only the sky, whose horizon is its brightest part,
// where a real car sees walls, stands and road. So the coat reflects less
// wherever it looks at or below the horizon, and the lower body darkens towards
// the ground the way it does with the desktop's screen-space reflections.
render_mode blend_premul_alpha, depth_draw_never, cull_back, fog_disabled;

uniform float coat : hint_range(0.0, 1.0) = 1.0;
uniform float coat_roughness : hint_range(0.0, 1.0) = 0.05;
// How much of the sky the coat still reflects below the horizon.
uniform float below : hint_range(0.0, 1.0) = 0.15;
// The reflection's height (sine of its elevation) where the sky fades in.
uniform vec2 horizon = vec2(-0.02, 0.3);
// How much of the paint gives way to the dark road it would reflect where the
// reflection looks down: the paint's own metallic reflection sees the sky's
// bright haze there instead.
uniform float ground : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	ALBEDO = vec3(0.0);
	METALLIC = 0.0;
	ROUGHNESS = coat_roughness;
	vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
	float sky = smoothstep(horizon.x, horizon.y, r.y);
	// F0 goes with the square of SPECULAR.
	SPECULAR = 0.5 * sqrt(mix(below, 1.0, sky));
	float f = 0.04 + 0.96 * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
	// Premultiplied blending keeps the coat's own light whole and covers only
	// the paint under it.
	ALPHA = max(f * coat, ground * (1.0 - smoothstep(-0.35, horizon.x, r.y)));
}
