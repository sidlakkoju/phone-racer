shader_type spatial;

#include "res://scripts/world/compat_color.gdshaderinc"
#include "res://scripts/world/meadow.gdshaderinc"
#include "res://scripts/world/shore.gdshaderinc"

// Phones and the web draw this from the circuit's own small textures. FRONTIER_HD (see
// Frontier.apply_graphics) adds the scanned rock, sand and soil in tools/frontier.
global uniform float world_time;
// Share of the scene's fog at a kilometre. See thin_haze().
uniform float haze = 0.4;
uniform sampler2D rock_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
#ifdef FRONTIER_HD
uniform sampler2D sandstone_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sandstone_nh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D limestone_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D limestone_nh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D seacliff_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D seacliff_nh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scree_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D scree_nh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D beach_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D beach_nh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D redsoil_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D redsoil_nh : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter_ar : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter_nh : filter_linear_mipmap_anisotropic, repeat_enable;

struct Surface {
	vec3 color;
	float rough;
	vec3 tilt;
	float height;
};

float luma(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// Flat ground. The photo's occlusion darkens its own cracks.
Surface ground(sampler2D ar, sampler2D nh, vec2 p, vec2 dx, vec2 dy, float size) {
	vec4 a = textureGrad(ar, p / size, dx / size, dy / size);
	vec4 b = textureGrad(nh, p / size, dx / size, dy / size);
	return Surface(a.rgb * mix(0.5, 1.0, a.a), b.b, vec3(b.r * 2.0 - 1.0, 0.0, 1.0 - b.g * 2.0), b.a);
}

// Projected along each axis the slope faces, with the photo's up kept up.
void project(sampler2D ar, sampler2D nh, vec3 q, vec3 dx, vec3 dy, vec3 w, float share, inout Surface s) {
	if (w.x > 0.03) {
		vec4 a = textureGrad(ar, vec2(q.z, -q.y), vec2(dx.z, -dx.y), vec2(dy.z, -dy.y));
		vec4 b = textureGrad(nh, vec2(q.z, -q.y), vec2(dx.z, -dx.y), vec2(dy.z, -dy.y));
		s.color += a.rgb * mix(0.35, 1.0, a.a) * w.x * share;
		s.rough += b.b * w.x * share;
		s.tilt += vec3(0.0, b.g * 2.0 - 1.0, b.r * 2.0 - 1.0) * w.x * share;
		s.height += b.a * w.x * share;
	}
	if (w.y > 0.03) {
		vec4 a = textureGrad(ar, q.xz, dx.xz, dy.xz);
		vec4 b = textureGrad(nh, q.xz, dx.xz, dy.xz);
		s.color += a.rgb * mix(0.35, 1.0, a.a) * w.y * share;
		s.rough += b.b * w.y * share;
		s.tilt += vec3(b.r * 2.0 - 1.0, 0.0, 1.0 - b.g * 2.0) * w.y * share;
		s.height += b.a * w.y * share;
	}
	if (w.z > 0.03) {
		vec4 a = textureGrad(ar, vec2(q.x, -q.y), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y));
		vec4 b = textureGrad(nh, vec2(q.x, -q.y), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y));
		s.color += a.rgb * mix(0.35, 1.0, a.a) * w.z * share;
		s.rough += b.b * w.z * share;
		s.tilt += vec3(b.r * 2.0 - 1.0, b.g * 2.0 - 1.0, 0.0) * w.z * share;
		s.height += b.a * w.z * share;
	}
}

// The same rock at three sizes: grain to stand beside, blocks, and whole buttresses that are
// still there kilometres away. The big one slides sideways every so often, blending from one
// place in the photo to another, so its repeats don't line up. The middle one just jumps. Nothing bends it: beds are flat.
Surface cliff(sampler2D ar, sampler2D nh, vec3 q, vec3 dx, vec3 dy, vec3 w, float size, float dist, float slide) {
	Surface s = Surface(vec3(0.0), 0.0, vec3(0.0), 0.0);
	float far = 0.25 + 0.6 * smoothstep(60.0, 450.0, dist);
	float close = 0.62 * (1.0 - smoothstep(5.0, 26.0, dist));
	if (close > 0.0) {
		float grain = size * 0.137;
		project(ar, nh, q / grain + 0.13, dx / grain, dy / grain, w, close, s);
	}
	float turn = floor(slide);
	float next = smoothstep(0.35, 0.65, slide - turn);
	vec3 there = vec3(0.37, 0.0, 0.61);
	project(ar, nh, q / size + there * (turn + step(0.5, next)), dx / size, dy / size, w, (1.0 - far) * (1.0 - close), s);
	float big = size * 5.3;
	if (next < 0.98) {
		project(ar, nh, q / big + there * turn, dx / big, dy / big, w, far * (1.0 - close) * (1.0 - next), s);
	}
	if (next > 0.02) {
		project(ar, nh, q / big + there * (turn + 1.0), dx / big, dy / big, w, far * (1.0 - close) * next, s);
	}
	return s;
}
#else

// Brightness of the rock photo against its average. The colour comes from the biome.
float grain(vec2 uv, vec2 dx, vec2 dy) {
	return dot(lin4(textureGrad(rock_ar, uv, dx, dy)).rgb, vec3(2.9, 3.6, 1.0));
}
#endif

// COLOR is the shares of sand (coast and lake), red rock, alpine and forest. UV is the
// distance outside the drivable ground and the depth under the water. Nothing here may
// show at distance 0, where ground.gdshader takes over. One noise map at three unrelated
// scales, one of them turned, keeps every pattern from repeating in view.
void fragment() {
	vec2 p = world_pos.xz;
	vec4 wide = texture(noise_map, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * 0.00031 + 0.17);
	vec4 big = texture(noise_map, p * 0.0021);
	vec4 fine = texture(noise_map, p * 0.05);
	vec3 dx = dFdx(world_pos);
	vec3 dy = dFdy(world_pos);
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 meadow = open_ground(p, big, fine);
	vec3 c = meadow;
	float rough = 0.95;
	float shine = 0.0;
	float beyond = smoothstep(0.0, 30.0, UV.x);
	if (beyond > 0.0) {
		float red = COLOR.g;
		float above = -UV.y;
		float h = world_pos.y;
		float dist = length(VERTEX);
		float steep = 1.0 - n.y;
		float mottle = big.g * 0.5 + fine.r * 0.35 + big.a * 0.15;
		float height = h + (wide.g - 0.5) * 150.0 + (big.g - 0.5) * 60.0 + (big.a - 0.5) * 24.0;
		float alpine = max(COLOR.b, (1.0 - red) * smoothstep(90.0, 230.0, height));
		vec3 tilt = vec3(0.0);

		// Dry scrub on red earth.
		float dry = red * smoothstep(8.0, 60.0, UV.x + (big.g - 0.5) * 60.0);
		if (dry > 0.0) {
			vec3 soil = vec3(0.17, 0.092, 0.057) * (0.75 + 0.5 * fine.a);
#ifdef FRONTIER_HD
			Surface s = ground(redsoil_ar, redsoil_nh, p, dx.xz, dy.xz, 4.3);
			soil = mix(vec3(luma(s.color)), s.color, 0.62) * vec3(2.0, 1.85, 1.9) * (0.75 + 0.5 * big.g);
			tilt += s.tilt * dry * 0.7;
#endif
			vec3 scrub = c * vec3(1.15, 1.0, 1.0);
			c = mix(c, mix(soil, scrub, smoothstep(0.47, 0.6, mottle) * 0.75), dry);
		}

		// Woods too far off for trees of their own: crowns, clumps and clearings. Close by,
		// this is the shaded floor under the trees.
		float woods = max(COLOR.a * smoothstep(56.0, 82.0, UV.x + (fine.r - 0.5) * 22.0 + (big.g - 0.5) * 16.0), alpine * smoothstep(0.38, 0.52, wide.a * 0.5 + big.g * 0.5) * smoothstep(110.0, 190.0, UV.x));
		woods *= smoothstep(270.0, 190.0, height) * (1.0 - red);
		if (woods > 0.0) {
			vec3 crowns = mix(vec3(0.010, 0.017, 0.008), vec3(0.030, 0.041, 0.017), clamp(big.a * 1.1 + (fine.r - 0.5) * 0.5 + (wide.a - 0.5) * 0.7, 0.0, 1.0));
			vec3 under = vec3(0.040, 0.034, 0.022) * (0.6 + 0.8 * fine.a);
#ifdef FRONTIER_HD
			Surface s = ground(litter_ar, litter_nh, p, dx.xz, dy.xz, 3.0);
			under = mix(vec3(luma(s.color)), s.color, 0.45) * vec3(0.52, 0.50, 0.46);
			tilt += s.tilt * woods * 0.5 * (1.0 - smoothstep(100.0, 300.0, dist));
#endif
			// Moss and grass where light gets in.
			under = mix(under, c * 0.72, smoothstep(0.42, 0.62, fine.g * 0.5 + big.r * 0.5) * 0.8);
#ifdef FRONTIER_HD
			float crowded = smoothstep(140.0, 420.0, dist);
#else
			// Fewer trees stand here, so paint the rest sooner.
			float crowded = smoothstep(50.0, 220.0, dist);
#endif
			c = mix(c, mix(under, crowns, crowded), woods);
		}

		// Beds of rock dip gently and stay flat for kilometres.
		float y = h + p.x * 0.055 - p.y * 0.034 + (big.r - 0.5) * 2.4;
		float gy = max(abs(dx.y), abs(dy.y)) * 0.011;
		vec4 bed = textureGrad(noise_map, vec2(p.x * 0.00012 + 0.37, y * 0.011), vec2(0.0, gy), vec2(gy, 0.0));
		float layer = dot(bed.rga, mix(vec3(0.53, 0.35, 0.12), vec3(0.2, 0.5, 0.3), red));

		// Bare rock where it is too steep for soil, with plants holding on along the ledges.
		// Woods cling to more than grass does.
		float hold = 0.09 * alpine * (1.0 - red) + 0.11 * COLOR.a;
		float show = steep + (mottle - 0.5) * 0.22 + (fine.g - 0.5) * 0.10 + (layer - 0.5) * 0.16 - hold;
		float bare = max(smoothstep(0.18, 0.26, show), alpine * smoothstep(230.0, 340.0, height));
		// Broken stone and trodden soil lie along the foot of it.
		float rubbly = smoothstep(0.05, 0.13, show + (fine.a - 0.5) * 0.07) * (1.0 - bare);
		if (bare + rubbly > 0.0) {
			float solid = smoothstep(0.27, 0.38, steep + (big.a - 0.5) * 0.14);
			// Side on, the photo stretches down a slope, so lie it flat on all but the walls.
			vec3 w = n * n * n * n * vec3(1.0, 2.6, 1.0);
			w /= w.x + w.y + w.z;
			// Water runs dark down the faces and picks out the joints.
			vec4 run = mix(texture(noise_map, vec2(p.x * 0.013, h * 0.0013)), texture(noise_map, vec2(p.y * 0.013 + 0.5, h * 0.0013)), smoothstep(-0.12, 0.12, w.x - w.z));
			float streak = smoothstep(0.5, 0.74, run.g * 0.55 + run.a * 0.45) * smoothstep(0.3, 0.55, steep) * smoothstep(0.42, 0.62, big.a * 0.5 + wide.a * 0.5);
			float stain = (0.66 + 0.34 * big.a + 0.34 * wide.a) * (1.0 - 0.5 * streak);
			vec3 stone;
			vec3 rubble;
#ifdef FRONTIER_HD
			float slide = big.r * 5.0 + wide.r * 9.0;
			float cut = 0.0;
			stone = vec3(0.0);
			vec3 lean = vec3(0.0);
			float grey = 1.0 - red;
			if (red > 0.02) {
				Surface s = cliff(sandstone_ar, sandstone_nh, world_pos, dx, dy, w, 13.0, dist, slide);
				vec3 band = mix(vec3(0.66, 0.56, 0.52), vec3(1.25, 1.28, 1.35), smoothstep(0.38, 0.64, layer));
				stone += mix(vec3(luma(s.color)), s.color, 0.72) * vec3(2.05, 1.72, 1.62) * band * red;
				lean += s.tilt * red;
				rough = mix(rough, s.rough, red * bare);
				cut += s.height * red;
			}
			// Jointed walls stand between thicker beds.
			float beds = alpine * smoothstep(0.44, 0.52, layer * 0.7 + wide.a * 0.3);
			if (grey * alpine - beds * grey > 0.02) {
				Surface s = cliff(limestone_ar, limestone_nh, world_pos, dx, dy, w, 17.0, dist, slide);
				float k = grey * (alpine - beds);
				stone += mix(vec3(luma(s.color)), s.color, 0.25) * vec3(0.33, 0.33, 0.335) * mix(0.66, 1.22, smoothstep(0.38, 0.62, layer)) * k;
				lean += s.tilt * k;
				cut += s.height * k;
			}
			if (grey * (1.0 - alpine + beds) > 0.02) {
				float k = grey * (1.0 - alpine + beds);
				Surface s = cliff(seacliff_ar, seacliff_nh, world_pos, dx, dy, w, 11.0, dist, slide);
				stone += mix(vec3(luma(s.color)), s.color, 0.5 - 0.35 * alpine) * vec3(1.0, 0.98, 0.96) * (1.0 + 0.25 * alpine) * mix(0.62, 1.25, smoothstep(0.38, 0.62, layer)) * k;
				lean += s.tilt * k;
				cut += s.height * k;
			}
			// Hollows are dark: they see less sky and stay damp.
			stone *= mix(0.42, 1.14, smoothstep(0.22, 0.72, cut));
			Surface loose = ground(scree_ar, scree_nh, p, dx.xz, dy.xz, 3.1);
			loose.color = mix(loose.color, vec3(0.135, 0.13, 0.12) * (0.35 + 0.65 * big.g + 0.65 * fine.g), smoothstep(40.0, 170.0, dist) * 0.85);
			loose.tilt *= 1.0 - 0.8 * smoothstep(40.0, 170.0, dist);
			rubble = loose.color * mix(vec3(0.66, 0.66, 0.66), vec3(1.0, 0.68, 0.52), red) * (0.7 + 0.5 * big.a);
			solid = smoothstep(0.3, 0.7, solid + (cut - loose.height) * 0.6);
			lean = mix(loose.tilt, lean, solid);
			// Tufts fill the gaps between the stones first.
			rubbly *= smoothstep(0.30, 0.62, loose.height + rubbly * 0.4);
			tilt = mix(tilt, lean * 1.7, max(bare, rubbly));
#else
			vec3 warm = mix(vec3(0.14, 0.058, 0.034), vec3(0.28, 0.130, 0.072), smoothstep(0.36, 0.5, layer));
			warm = mix(warm, vec3(0.32, 0.205, 0.135), smoothstep(0.56, 0.68, layer));
			vec3 grey = mix(vec3(0.112, 0.102, 0.086), vec3(0.092, 0.093, 0.096), alpine);
			grey *= mix(0.55, 1.45, smoothstep(0.34, 0.66, mix(layer, wide.a * 0.3 + big.g * 0.25 + big.a * 0.45, 0.35 + 0.15 * alpine)));
			stone = mix(grey, warm, red);
			rubble = mix(vec3(0.105, 0.102, 0.094), vec3(0.18, 0.098, 0.062), red) * (0.72 + 0.56 * fine.a);
			// From afar the grass between the stones wins.
			rubbly *= 1.0 - 0.7 * smoothstep(120.0, 420.0, dist);
			// The photo's cracks show up close, then give way to the broad patterns.
			float close = 1.0 - smoothstep(60.0, 240.0, dist);
			if (close > 0.0) {
				// Jumps about in the photo, so its repeats don't line up.
				vec3 q = world_pos / 13.0 + vec3(0.37, 0.0, 0.61) * floor(big.r * 5.0 + wide.r * 9.0);
				vec3 qx = dx / 13.0;
				vec3 qy = dy / 13.0;
				float g = grain(q.zy, qx.zy, qy.zy) * w.x + grain(q.xz, qx.xz, qy.xz) * w.y + grain(q.xy, qx.xy, qy.xy) * w.z;
				stone *= mix(1.0, clamp(g, 0.35, 1.9), close * (0.8 - 0.3 * red));
			}
#endif
			// Lichen and a little soil on what faces the rain.
			float lichen = smoothstep(0.46, 0.66, fine.g * 0.45 + big.a * 0.55) * smoothstep(0.3, 0.75, n.y) * (1.0 - red);
			stone = mix(stone, vec3(0.115, 0.113, 0.068), lichen * 0.5);
			stone = mix(rubble, stone, solid) * stain;
			vec3 soil = mix(vec3(0.060, 0.050, 0.034), vec3(0.15, 0.085, 0.055), red) * (0.6 + 0.8 * fine.a);
			c = mix(c, mix(soil, rubble, 0.65), rubbly * 0.9);
			c = mix(c, stone, bare);
		}

		// The lake has a narrow pebbly shore, the coast (north) dunes and a wide beach. In the
		// coves between the sea cliffs the turf breaks up over a bank of stones.
		float film = 0.0;
		float cove = clamp(1.0 - COLOR.r - COLOR.g - COLOR.b - COLOR.a, 0.0, 1.0) * smoothstep(4.0, 3.2, above - 1.6);
		if (COLOR.r + cove > 0.0) {
			float coast = 1.0 - smoothstep(-650.0, -500.0, p.y);
			float shore = above + (big.g - 0.5) * 3.0 + (fine.r - 0.5) * 1.6;
			float sand = COLOR.r * (1.0 - bare) * mix(smoothstep(2.6, 0.9, shore), smoothstep(15.0, 11.0, shore), coast);
			float dune = COLOR.r * coast * smoothstep(0.0, 40.0, UV.x) * smoothstep(8.0, 13.0, above);
			float tuft = big.g * 0.3 + fine.r * 0.4 + fine.g * 0.3;
			// Marram grass, thinning into bare sand.
			c = mix(c, mix(c, vec3(0.135, 0.128, 0.073), 0.6) * (0.7 + 0.6 * fine.a), dune);
			sand = max(sand, dune * smoothstep(0.43, 0.53, tuft));
			// Bare earth where the bank is crumbling, then stones, the first of them in the grass.
			float worn = above + (big.g - 0.5) * 2.6 + (fine.r - 0.5) * 1.5 + (fine.g - 0.5) * 0.9;
			float earth = cove * (1.0 - bare) * smoothstep(4.7, 4.0, worn);
			float shingle = cove * (1.0 - bare) * smoothstep(4.2, 3.2, worn);
			vec3 grains = mix(vec3(0.15, 0.135, 0.108), vec3(0.30, 0.245, 0.175), coast) * (0.86 + 0.18 * fine.g + 0.14 * big.a);
#ifdef FRONTIER_HD
			Surface s = ground(beach_ar, beach_nh, p, dx.xz, dy.xz, 8.7);
			Surface s2 = ground(scree_ar, scree_nh, p, dx.xz, dy.xz, 1.9);
			float stones = (1.0 - coast) * smoothstep(0.35, 0.6, tuft + 0.1);
			vec3 beach = s.color * vec3(1.02, 0.97, 0.86) * (0.8 + 0.2 * fine.g + 0.2 * big.a) * (1.0 + 0.25 * (fine.a - 0.5));
			grains = mix(beach, s2.color * 0.8, stones);
			vec3 ripple = mix(s.tilt * 0.9, s2.tilt, stones);
			if (cove > 0.0) {
				// Big stones settle at the foot of the bank and small ones ride up it.
				Surface s3 = ground(scree_ar, scree_nh, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p + 0.4, dx.xz, dy.xz, 3.7);
				float coarse = smoothstep(-0.12, 0.12, s3.height - s2.height + (0.5 - big.a) * 0.9 + smoothstep(2.6, 0.4, above) * 0.35 - 0.1);
				float share = clamp(shingle * 1.0 / max(shingle + sand, 0.001), 0.0, 1.0);
				vec3 cobble = mix(s2.color, s3.color, coarse);
				cobble = mix(vec3(luma(cobble)) * vec3(1.05, 1.0, 0.93), cobble, 0.5) * (0.36 + 0.55 * big.a);
				// Seen from afar the photo's repeats would show, so the broad patterns take over.
				cobble = mix(cobble, vec3(0.098, 0.092, 0.082) * (0.4 + 0.7 * big.a + 0.5 * fine.g), smoothstep(30.0, 150.0, dist) * 0.75);
				grains = mix(grains, cobble, share);
				ripple = mix(ripple, mix(s2.tilt, s3.tilt, coarse) * 1.3, share);
				// Grass goes on growing between the first stones.
				float proud = mix(s2.height, s3.height, coarse);
				shingle = smoothstep(0.25, 0.75, shingle + (proud - 0.5) * 1.1 * (1.0 - shingle)) * step(0.001, shingle);
			}
#else
			grains = mix(grains, vec3(0.115, 0.108, 0.096) * (0.55 + 0.9 * fine.a) * (0.7 + 0.6 * fine.g), clamp(shingle, 0.0, 1.0));
#endif
			c = mix(c, vec3(0.066, 0.052, 0.035) * (0.55 + 0.9 * fine.a), earth * 0.8);
			sand = max(sand, shingle);
			// Each wave runs up the sand, leaves it dark and glossy and drains away.
			float beat = world_time * 0.42 + big.r * 9.0 + wide.a * 5.0;
			float washed = max(COLOR.r * coast, cove);
			float swash = max(coast, cove) * (0.42 + 0.28 * sin(beat) + (fine.r - 0.5) * 0.22);
			film = smoothstep(0.03, -0.03, above - swash) * washed;
			float foam = wash_foam(fine);
			float froth = max(smoothstep(0.06, 0.0, abs(above - swash)) * (0.3 + foam) * washed, film * foam);
			float wet = smoothstep(1.5, 0.45, above + (fine.r - 0.5) * 0.5) * mix(0.6, 1.0, max(coast, cove));
			c = mix(c, grains * mix(1.0, 0.36, wet), sand);
			// Weed and twigs left at the last high tide.
			float wrack = smoothstep(0.22, 0.0, abs(above - 1.55 - (big.a - 0.5) * 1.1)) * smoothstep(0.52, 0.72, fine.a * 0.6 + fine.g * 0.4) * max(coast, cove);
			c = mix(c, vec3(0.045, 0.034, 0.022), wrack * sand * 0.8);
			c = mix(c, vec3(0.60, 0.63, 0.63), froth);
			rough = mix(rough, mix(mix(0.92, 0.42, wet), 0.09, film * (1.0 - froth)), sand);
			shine = mix(shine, mix(0.15, 0.45, wet), sand);
#ifdef FRONTIER_HD
			tilt = mix(tilt, ripple * (1.0 - 0.85 * wet * (1.0 - cove)) * (1.0 - film), sand);
#endif
		}

		// Snow settles on high ground that isn't too steep, and fills the gullies first.
		float snow = (1.0 - red) * smoothstep(330.0, 440.0, height) * smoothstep(0.52, 0.24, steep + (wide.a - 0.5) * 0.22 + (big.g - 0.5) * 0.16);
#ifdef FRONTIER_HD
		snow *= smoothstep(0.1, 0.4, snow + 0.25 * (n.y + tilt.y * 0.6 - 0.6));
		tilt *= 1.0 - 0.85 * snow;
		rough = mix(rough, 0.72, snow);
		shine = mix(shine, 0.3, snow);
#endif
		c = mix(c, vec3(0.66, 0.70, 0.76), snow);
		c = mix(meadow, c, beyond);

		// Relief the mesh is too coarse for.
		float relief = beyond * (0.15 * woods + 0.5 * bare * (1.0 - 0.6 * snow));
		n = normalize(n + vec3(big.g + 0.6 * fine.r + wide.a - 1.3, 0.0, big.b * 0.6 + 0.6 * fine.g + big.a - 1.09) * relief + tilt * beyond);
		NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	}
	ALBEDO = thin_haze(c, length(VERTEX), haze);
	ROUGHNESS = rough;
	SPECULAR = shine;
	COMPAT_ENCODE_OUTPUT
}
