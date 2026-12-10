shader_type spatial;
// The clear coat over the web version's car paint, drawn as a second pass (see
// car_finish.gd). It is a glossy dielectric: the renderer lights it with the
// sky's reflection and the sun's highlight, and it covers the paint by its
// Fresnel, so the paint shows through where the coat is clear and gives way to
// the reflection at grazing angles, as a real coat does.
//
// The web reflects only the sky, whose horizon is its brightest part, where a
// real car (or the desktop's screen-space reflections) sees walls and road. So
// the sky fades out of the reflection towards and below the horizon, and there
// the paint gives way instead to the road it would reflect: a dark grey lit
// like the paint. That shades a car from a bright roof to darker flanks.
//
// Compatibility encodes each pass to sRGB and blends the encoded values, so a
// little light added over dark paint shows far brighter than the same light
// added before encoding: a 4% reflection of the sky lands as +50 to +75 of 255
// on black. sky_gain scales the coat's reflection down to make up for it.
//
// The coat is left out of the fog, which the paint under it already has: it
// goes only on the car the camera follows, which stays close.
render_mode blend_premul_alpha, depth_draw_never, cull_back, fog_disabled;

// How much of the paint the coat covers at grazing angles.
uniform float coat : hint_range(0.0, 1.0) = 1.0;
// The coat's sky reflection as a fraction of a plain 4% dielectric's.
uniform float sky_gain : hint_range(0.0, 2.0) = 0.25;
uniform float coat_roughness : hint_range(0.0, 1.0) = 0.05;
// The reflection's height (sine of its elevation) from all road to all sky.
uniform vec2 horizon = vec2(-0.1, 0.8);
// How much of the paint the road covers where the reflection looks down.
uniform float ground : hint_range(0.0, 1.0) = 0.25;
// The road's albedo, linear.
uniform vec3 road = vec3(0.05);

void fragment() {
	METALLIC = 0.0;
	ROUGHNESS = coat_roughness;
	vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
	float sky = smoothstep(horizon.x, horizon.y, r.y);
	// F0 goes with the square of SPECULAR: 0.5 is 4%.
	SPECULAR = 0.5 * sqrt(sky_gain * sky);
	float f = 0.04 + 0.96 * pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 5.0);
	float below = ground * (1.0 - sky);
	ALBEDO = road * below;
	// Premultiplied blending keeps the coat's own light whole and covers only
	// the paint under it: by the sky's Fresnel where the coat sees sky, and by
	// the road where it sees road.
	ALPHA = 1.0 - (1.0 - f * coat * sky) * (1.0 - below);
}
