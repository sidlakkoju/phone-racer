# Environment fidelity plan

Goal: bring the track and its surroundings up to the realism of the GT3 RS model, on the current track, while holding 120 fps in a 12-car race at native resolution on the MacBook Pro. No people for now (no crowds or marshals). Once the look is right it carries over to new tracks.

## Ground rules

- **Performance gate:** every phase is measured with `tests/race_fps.gd` (12 cars, fullscreen, native resolution, Mac otherwise idle, Blender not rendering) before it is committed. Visual fidelity comes first.
  - **Target:** 120 fps average, reached by finding and removing real bottlenecks (CPU, GPU, draw calls, overdraw, shadow passes, texture bandwidth) rather than lowering the look.
  - **Acceptable:** at least 100 fps average when holding 120 would visibly hurt the experience.
  - **Hard floor:** 60 fps on every device and in every view, including the 1% lows. The game never goes below it.
- **Look gate:** a fixed set of reference camera shots (start straight, a hairpin, the banked corner, the crest, an overhead) is rendered before and after each phase and reviewed side by side.
- **Drawing budget:** anything repeated along the track (barriers, boards, trees, fence posts) is drawn in batches with distance-based detail levels and flat stand-ins far away. Textures are compressed and mipmapped, and detail meshes fade out by distance.
- **Rendering:** this Mac has no hardware ray tracing. Newer Macs, the planned NVIDIA RTX 5080 PC and phones do, so the design should leave room for a ray-traced path later. For now, realism comes from what gives the most quality per millisecond:
  - lighting baked into the static environment (lightmaps and ambient occlusion);
  - reflection probes and screen-space reflections;
  - good shadows;
  - a photographic sky;
  - temporal anti-aliasing or upscaling if that buys headroom.
- **Assets:**
  - **Sources:** free CC0 assets (Poly Haven, ambientCG) for skies, ground textures, rocks and vegetation where they fit; everything else modelled in Blender by an agent, like the car.
  - **Credits:** every downloaded asset is listed in CREDITS.md.
  - **Large files:** high-resolution source assets and textures stay out of git for now (git-ignored, moving to Git LFS later). The committed game must still run without them, falling back to lighter assets, the way the detailed car model does.

## Phases

### 1. Sky and light
- **Sky:** a photographic HDRI sky and matching sun direction and colour; image-based lighting for the car paint and track.
- **Haze:** depth haze and aerial perspective toward the horizon.
- **Exposure:** tuned for the chosen mood.
- **Presets:** three lighting presets selectable in the tuning panel, the race settings and the menus: a sunny daytime afternoon (the default), an evening golden hour and night.
- **Status (built):** Poly Haven Kloofendal 48d Partly Cloudy (16K) for the afternoon, Qwantani Sunset (16K) for golden hour and Kloppenheim 02 (16K) for night. `sim/envbake` reads the HDR, finds the sun (direction, colour and its share of the light) and cuts the sky from the zenith to 10° below the horizon into tiles no wider than the 16384-pixel Metal limit, compressed to BC6H with mipmaps (`game/env/hd/sky/`, about 45 px per degree; 2048-wide fallbacks are committed). One sky shader (`scripts/world/sky.gdshader`) draws it and also feeds the 1024 radiance cubemap with the sun clamped out, so ambient light and reflections come from the same photograph while the directional light carries the sun. Presets are `SkyPreset` resources in `game/env/sky/` (`scripts/world/lighting.gd`). The landscape casts sun shadows through a coarse shadow-only copy drawn back-faces only, which matters most at golden hour. Golden hour uses Qwantani Sunset, a clear sky with thin lit cloud and a real sun disc 6° up; the sun is raised to 14° with the sky yawed 114° so it clears the grandstand at the free-drive start and casts long shadows down the main straight. Golden hour uses fixed-width filtering (`sun_angular_deg = 0`). At this angle, variable penumbra filtering let sunlight through the grandstand and erased the nearby car shadow on bright road. Golden hour is baked with `--cut-sun`: the photograph's sun and its aureole (everything within 4°) are replaced by a smooth fill from the sky on that circle, because the shader draws its own sun higher up, and the cloud-detail term (`grade_detail`, the band over its mip-5 blur) otherwise turned the photo sun's hot mip-5 texels into a visible rectangle around the sun. The sunny preset keeps its photo sun, which is its visible sun. The sky shader grades the visible sky warm everywhere, per the owner's brief that the whole sky glows orange: peach-lavender overhead (`sky_tint`), an orange-pink glow towards the horizon (`sky_dome`), orange and gold towards the sun (`sky_warmth`, with `warmth_base` spreading part of it all round). The radiance cubemap gets only a quarter of that grade (`cube_grade`), so shade stays filled by bluer sky light and reads cool against the 2500–3000 K sun, helped by a blue-violet `ambient_fill`. The sun has a larger shadow normal bias (`shadow_normal_bias` 3.5) so the coarse landscape shadow does not blotch the grazing-lit hills. `visible_gain` brightens only the visible sky. Golden-hour fog is depth fog starting at 80 m (about 25% at 1 km), so nearby objects and emissives are not veiled.
- **Night:** a near-black sky (the photograph at 0.4% energy, clamped so the moon and stars stay below visibility) with a dark brown-blue base and a faint warm glow dome over the venue; the moon is a dim, unshadowed directional light. The track is lit by a "floodlit corridor" term rather than many engine lights: `scripts/world/track_lights.gd` places light poles every 28 m on both sides, 4.5 m behind the barrier and at least 2 m behind every nearby barrier line (`behind_barriers`), clear of the floodlight towers and the pit side of the complex, then fills any stretch more than 26 m from a mast (16 m poles with three LED heads on a 3.6 m crossarm, drawn as MultiMeshes), and treats every pole, the floodlight towers, grandstand and pit roof edges and the pit-lane downlights as masts (position, aim, cone, power). At night it bakes a 4 m grid around the circuit holding the 8 strongest masts per cell (`flood_map_a/b`) and a mast table (`flood_masts`), passed as global shader uniforms. `scripts/world/flood.gdshaderinc` evaluates those 8 masts per pixel (inverse-square falloff, beam cone, a cut-off a few metres behind the mast's own barrier line so the grass beyond stays dark, Lambert diffuse plus GGX specular) and is added as emission at the end of the road, curb, terrain and furniture shaders, so the light is even along the track, brighter near masts, falls off beyond the fences and costs nothing by day (strength 0 returns at once). Cars are lit by six real spot lights that follow the masts nearest the camera and affect only the car layers, and each car darkens the corridor light under itself (`flood_cars`, a soft footprint). Pole lenses and tower lenses only glow towards the direction they aim (the lens normal flattened towards horizontal, so they are dim from below and behind), with per-module variation and half of the preset's lamp energy, and carry an additive halo sprite; the light colour is about 5600 K. Every car has emissive head and tail lights, a GT3 RS 4-point DRL and projector pattern, glare sprites that face the camera, a short red light behind for the tarmac, and low beams that light the road (`scripts/car/car_lights.gd`): one spot light per car between the headlamps, shaped by a projector texture built for that car from the light it should put on a flat road at each distance and side offset. LED and laser lamps (GT3 RS, Roadster) lay an even carpet over the road and verges, brightest down the middle, fading softly at the sides and ending at a hard cut-off at the car's `beam_reach` (45 m, 55 m); halogen lamps (the classic and box cars) give a warmer, shorter pool with a soft hot centre and edge (32 m). Each car's `beam_width`, `beam_color`, `beam_power` and `beam_halogen` set the rest. Godot maps a light projector only when the light has shadows on, so the beam has shadows enabled with `shadow_caster_mask` 0, which leaves its shadow pass empty; a distance attenuation of -1 cancels the 1/d of light grazing the road, so the 8-bit projector keeps its full range for the shape. The beams shine only where there are no track lights (the playground and runway; `CarLights.set_floodlit`, set by `DriveScene.goto`): on the floodlit circuit a grid of beams was distracting, so cars there keep only their emissive lamps. Only the 6 cars whose beams land nearest the camera get one, and a preset's `headlight_beam` sets their strength (night 1, golden hour 0.15). The DRLs stay emissive only. The brake light only lights on real brake input.
- **Shade fill:** with the sky as the only ambient source the shaded side of the pit lane and buildings read too dark next to sunlit surfaces. A preset's `ambient_fill` mixes a near-neutral term (the sky's average brightness, tinted by `fill_tint`, slightly blue) into the sky ambient (`ambient_light_sky_contribution` 0.3), raising the fill by about 1 + `ambient_fill` and pulling shade towards neutral (sunny 1.4 with SSAO 1.2; golden hour and night 0). In Max, SDFGI replaced that ambient, occluded the sky under the pit building (pit-lane asphalt near black) and bounced the grass onto every shaded wall (soffits, roller doors and booth backs read lime green), so Max now runs SSIL without SDFGI (`sdfgi` off; the SDFGI notes below describe the earlier Max). The soft bright strip on the pit-lane asphalt along the pit-wall stand plinth is the penumbra of the pit building's shadow ending at the plinth, not a light leak: it stays with shadow bias, SSAO, glow and fog each changed.
- **Marshal light panels:** an LED matrix shader (`furniture_led.gdshader`): round LEDs on a black panel with a frame, emission scaled per preset (`panel_scale`) so they bloom in daylight without glaring at night, and resolving to their average brightness when the dots get smaller than a pixel.

### 2. Surfaces
- **Asphalt:** a layered material with aggregate detail, large-scale colour variation, patch repairs and seams, so nothing visibly tiles.
- **Rubber and wear:**
  - a rubbered racing groove generated from the racing line;
  - marbles off-line;
  - skid marks at braking zones;
  - live tyre marks from the cars (fading over time).
- **Paint:** white edge lines, the start/finish line, grid boxes, pit-lane lines.
- **Curbs:** rebuilt as raised profiles with ridges and sausage curbs where appropriate, worn paint and rubber build-up, plus astroturf strips behind them.
- **Run-off:**
  - Gravel traps on the outside of fast corners and tarmac run-off with painted stripes elsewhere.
  - Gravel gets its own physics surface (deep drag, low grip) with matching sound and haptics.
  - **AI:** the AI is re-verified, since its off-track behaviour changes.
- **Grass and terrain:**
  - mown stripes near the track, longer and varied grass further out;
  - dry patches and dirt;
  - blending to rock on steep slopes.
- **Status (built):** see "Track surfaces" in [TRACKS.md](TRACKS.md). Course changes: curb height (up to 3.4 cm, 0.5 m ridges) is visual only and the physics surface stays flat, so the car and AI handling are unchanged on curbs; the pit-lane lines came with the pit lane in phase 3; run-off is tarmac with painted stripes at the slow corners and gravel at the fast ones, decided from the track geometry so the native physics, the AI tuner and the drawing agree. Textures are CC0 (CREDITS.md), packed as albedo+AO and normal+roughness+height, BC7 with mipmaps: 4K asphalt (the camera sees it from 1–2 m), 2K for the rest, 512 px fallbacks committed.

### 3. Trackside furniture
Modelled in Blender, then placed procedurally along the track spline:
- **Barriers:** Armco, tyre walls with belting, and concrete walls with catch fencing, all with collision.
- **Markers and signs:** 300/200/100 m braking boards, corner numbers and generic sponsor boards.
- **Buildings:** a pit building with garages and pit wall, empty grandstands, light towers, marshal posts (empty), a start gantry with working start lights, and flag poles with flags moving in the wind.

Cars hitting walls is new for the physics and the AI, so contact and AI behaviour are re-checked.
- **Status (built):** see "Trackside furniture" and "Pit lane and paddock" in [TRACKS.md](TRACKS.md). Everything is placed by rules from the track geometry and the AI speed plan (`scripts/world/furniture/`), so new tracks get it too: Armco with terminals, tyre walls (some painted) behind the gravel and at the end of the tarmac run-off, concrete walls with catch fence along the main straight, a pit wall, pit building and 13.5 m pit lane on the inside of the lap (on a terrain pad flattened in `elevation.rs`, driven as road), two grandstands, a start gantry, braking boards, corner numbers, sponsor boards, marshal posts, floodlights and flags. Course changes and findings:
  - **Collision:** box proxies from a committed catalogue on their own physics layer, so the physics is identical with or without the high-resolution models; without them the layout is drawn as plain boxes. In 12-car Pro races (seeds 1–6, 3 laps) the AI touched a wall twice in 72 car-races, both at low speed after a spin (6 and 16 km/h), with one extra rescue; seeds 2–6 were identical with and without furniture. `tests/wall_hit.gd` drives into each barrier type at 120–250 km/h: no car passes through or rolls, and cars slide along the wall (friction 0.3).
  - **Start lights:** five columns, one every 0.6 s over the 3.5 s countdown, all out at the start; the HUD now shows the same five lights from `RaceDirector.start_lights()`.
  - **Catch fence:** kept alpha blended. Alpha to coverage without MSAA drops the mesh entirely and alpha hash is visibly noisy (crops in `logs/env/phase3/crops/`); the blended fence costs nothing measurable (drawing it as a discard-only cutout did not change the frame rate), so there was nothing to gain.
  - **Phase 2 fixes:** run-off stripes are faded red and white; the turf behind the curbs is a textured artificial turf (ambientCG Carpet 010).
  - **Frame rate** (screen locked, so measured in a 3456x2106 window rather than fullscreen; `logs/env/phase3/fps/summary.txt`): the furniture costs about 0.5 ms a frame. Chase view sunny 68–69 fps average, 61–62 1% low (70–72 and 63–64 without furniture); cockpit 80 and 67 (unchanged); golden hour 67 and 57.5 (70 and 61.6 without). Golden hour therefore dips below the 60 fps floor in the 1% lows. The cost is the barriers (removing them recovers it: about half geometry across the depth, shadow and colour passes, half per draw); the fence, grass tufts, buildings, boards and shadows from the furniture are each within measurement noise. The frame without furniture is already about 14 ms at native resolution, so the frame-rate pass needs to find time in the base frame.

### 4. Scenery
- **Vegetation:** trees and bushes as photogrammetry or high-quality models, with detail levels and flat stand-ins far away.
- **Ground detail:** rocks, fences, service roads, maintenance buildings.
- **Distance:** terrain extended past the current edge, with distant hills or a mountain backdrop, so the world never visibly ends.

### 5. Effects
- **Off-track:** tyre smoke under wheelspin, lock-ups and slides; dust and gravel spray off-track.
- **Air:** heat shimmer over the track on hot presets; insects and debris kept minimal.
- **Opponents:** all effects also work on the opponents at 120 fps.

### 6. Lighting quality pass
- **Static lighting:** baked lightmaps and ambient occlusion for the static environment.
- **Reflections:** reflection probes along the track; screen-space reflections tuned for the car and any wet areas.
- **Shadows:** cascades tuned for the new objects.
- **Upscaling:** test MetalFX or FSR upscaling and temporal anti-aliasing against the current SMAA, to buy back frame time if needed.

### Frame-rate pass (December 2026)
Measured fullscreen at 3456x2168 with the screen unlocked, the load checked before every run, two 30 s runs per configuration (the spread between repeats was 0.1–0.8 fps), 12 cars, `tests/race_fps.gd`. Logs, shots and crops are in `logs/perf/`.
- **Tools:** Godot's GPU timers return 0 on Metal, so the GPU frame is broken down with Xcode's Metal System Trace (`xctrace record --template 'Metal System Trace' --attach <pid>`), which times every render and compute encoder. `race_fps.gd` now also takes `ABLATE=` (flatten or swap named shaders, or hide `cars`/`furniture`), `CPUPROBE=1` (script and physics time per frame), `FRAMELOG=file.csv` (frame time against track position) and `PROFILE=1` (engine timestamps, empty on Metal).
- **Where the time goes:** the frame is GPU-bound; the GPU is busy 97% of the time and the Fragment channel 85%. At a quarter of the resolution the same race runs at 223 fps, so the CPU is not the limit. Golden-hour chase view before the pass (14.9 ms a frame):

| Pass | GPU ms |
| --- | --- |
| Opaque colour pass | 7.6 (shadow filtering 2.6 of it, the soft sun penumbra alone 1.45; road material 1.7, terrain 1.1, fog 0.35, cars 0.3; lighting and sky reflections with flat materials and no shadows 2.4) |
| Depth prepass with normals for SSAO (road and terrain shaders run a second time) | 1.3 + 0.55 vertex |
| Shadow cascades (four) | 0.6 + 0.75 vertex |
| SSAO compute | 0.97 |
| Glow compute | 0.51 |
| Tonemap with the glow composite | 1.39 |
| SMAA (three passes) | 0.89 |
| Sky, transparent, HUD, present, uploads | 0.35, 0.17, 0.15, 0.18, 0.39 |

  CPU (Time Profiler on the main thread): about 5.9 ms of work a frame, of which script `_process` 0.6 ms (HUD, line view, tyre marks, camera), physics callbacks 0.9 ms (1.7 steps of 0.54 ms, including the native race step at about 0.15 ms), the Metal driver 1.2 ms and Godot's culling and submission the rest. The overlay planner rebuilds in 0.4 ms five times a second. Engine audio synthesis runs on the audio thread (12% of a core).
- **Adopted** (each judged on 100% crops of the fixed-camera reference shots, which repeat to within a few pixels; the chase shots differ from run to run because the car settles differently, so they are not used for the pixel check):
  - **Glow upscale linear instead of bicubic** (`glow_bicubic`): −0.6 ms (tonemap 1.39 → 0.96 ms). Mean difference 0.000–0.009 levels on the fixed shots, at most one level in the crops (`logs/perf/crops/glow_linear/`).
  - **SSAO quality Low instead of High** (`ssao_quality` 0, still half resolution, same radius and intensity): −0.7 ms (SSAO compute 0.97 → 0.38 ms). Medium was checked first (−0.45 ms) and then Low against Medium (−0.25 ms, which lifts the golden-hour 1% low from 58–59 to 60). Both steps measure under 0.1 level of mean difference on the fixed shots, with p99 at most 1 level; in the crops the AO under the grandstand roof, the Armco and the car's wheel arches cannot be told apart (`logs/perf/crops/ssao_medium/`, `logs/perf/crops/ssao_low_vs_original/`).
  - **Terrain and curbs split into tiles** (128 m and 64 m, `MeshTiles`): identical triangles and output, but the camera and shadow passes now cull them, cutting 0.5 M of 3.2 M primitives a frame and 0.14 ms of vertex work. It does not change the frame rate here because vertex work overlaps the fragment-bound passes, but it helps views and devices that are vertex-bound. It adds about 0.5 s to the track build.
  - **Together** about −1.1 ms in the golden chase view.
  - **Look check of the whole set:** original against final on every fixed-camera reference shot: mean difference at most 0.25 level and p99 at most 2 levels, except the two start-gantry shots (mean 0.3–0.55, p99 3–5) whose differences are the waving flags (`logs/perf/crops/final/`, shots in `logs/perf/shots/before` and `logs/perf/shots/final`).
- **Rejected:**
  - **MetalFX temporal** costs about 6 ms at this output size on the M1 Max: 48.5 fps at scale 1.0, 60 at 0.85, 67 at 0.77, never faster than native with SMAA. **FSR 2** at 0.85: 50.5 fps.
  - **Cascade blending off:** −0.75 ms, but the shadow visibly ends at a cascade boundary (`logs/perf/crops/shadow_noblend/`).
  - **Soft Medium shadow filter** (3): +1.7 ms with the 1% low falling to 50 fps; a Max-tier setting.
  - **Shader micro-optimisations:** skipping texture fetches the output does not use (anti-tiling samples at weight 0 or 1, road paint wear off the lines, patch work outside the patch) left the opaque pass unchanged (7.64 → 7.67 ms). The cost is occupancy, not fetch count: deleting code helps (the road's patch, crack, marble and skid code is 0.66 ms even where it does nothing), but a stripped road variant for the plain stretches would apply to only 19% of the lap, about 0.1 ms.
  - **SSAO blur 1 pass, shadow distance 200 m:** no measurable gain.
- **Results** (average fps / 1% low; chase, cockpit and overlay rows are the mean of two 30 s runs; the other views are single 20 s runs whose "before" uses the old settings in the same session; `logs/perf/before`, `logs/perf/final`, `logs/perf/views`, `logs/perf/final_views`):

| View | Sunny before | Sunny after | Golden before | Golden after |
| --- | --- | --- | --- | --- |
| Chase | 67.9 / 61.6 | 73.2 / 65.4 | 67.2 / 57.6 | 72.9 / 61.1 |
| Chase with planner overlay | 67.8 / 61.2 | 72.6 / 64.7 | 67.2 / 57.4 | 72.7 / 61.0 |
| Cockpit | 79.3 / 68.6 | 86.9 / 74.1 | 78.6 / 67.3 | 89.5 / 76.1 |
| Far chase | 68.8 / 62.3 | 73.3 / 65.5 | 67.6 / 57.6 | 72.6 / 60.8 |
| Hood | 72.5 / 61.9 | 76.7 / 65.3 | 71.4 / 56.6 | 77.5 / 60.7 (30 s runs) |
| Bumper | 74.6 / 60.9 | 80.9 / 68.9 | 72.5 / 58.1 | 79.3 / 61.9 |
| Overhead (only with the planner overlay) | 60.2 / 53.3 | 63.6 / 57.4 | 60.0 / 52.9 | 64.2 / 56.8 |

- **Policy status:** every driving view now holds the 60 fps floor including the 1% lows, but with little margin at golden hour (60.6–61.9). The overhead debug view does not (57); its frame is almost all terrain within the 25–40 m detail band, where the terrain shader costs 4 ms and shadows 3.8 ms. Neither 120 nor 100 fps is reached: the remaining frame is about 13.7 ms in the chase view, and closing the gap to 10 ms needs visible trade-offs (from the table in section 7: the soft sun penumbra 1.6 ms, SSAO 1.5 ms, glow 1.15 ms, SMAA 0.9 ms, fog 0.6 ms), cheaper road and terrain materials (3.6 ms with the full material set against flat shading, paid twice where SSAO needs the prepass normals), or a faster GPU. The CPU is not a limit (about 6 ms of main-thread work).
- **Known issue found during the runs:** two of about 100 launches crashed at start-up (signal 11) in the audio bank's worker thread, `scripts/audio/audio_bank.gd:112` (`EngineSynth.render_pop`), before the race started.

### 7. Graphics quality tiers
Built after the frame-rate pass, once the default look runs at about 100 fps and the game is as optimised as it can be.
- **Max:** the most perfect visual fidelity, with every feature at full quality regardless of cost on this Mac (bounce lighting, screen-space reflections, the highest shadow and sky reflection quality, full-resolution effects, the highest-resolution textures). It is meant for stronger hardware and screenshots, and should still run reasonably here because the underlying work is already optimised.
- **Default (High):** the best look on this Mac at about 100 fps or more, never below 60.
- **Lower tiers:** for weaker devices such as phones, targeting 60 fps.
- **Settings:** each setting is a single switch per tier, selectable in the tuning panel.
- **Status (December 2026):** built. The tiers are the tables `LOW`, `MEDIUM`, `DEFAULT` and `MAX` in `scripts/world/graphics.gd`, one key per switch in each. They are chosen with the tuning panel's World → graphics row (0 low, 1 medium, 2 default, 3 max; saved with the race settings like the lighting row) or with `GFX_TIER=`, which wins over the saved row. `GFX_SET=key=value,…` still overrides any key on top of the tier. Switching in the panel applies live: viewport, shadow, SSAO/SSIL/SSR/SDFGI, sky, detail-fade and probe settings change at once; detail-level ranges and furniture shadow casting are walked and rescaled; the anisotropic detail samplers swap the road, curb, terrain and furniture shaders for a variant (one shader compile hitch). Three settings are project-wide because Godot reads them only at start-up: sky GGX samples are 64 in every tier (the sky is static, so this costs nothing per frame; the fixed shots of Default differ from the committed ones by at most 0.3 level mean), and the reflection atlas stays at 256 px because probes that update every frame require it (the 512 px in the Max spec is refused by the engine).
- **Switches:** one key each in every tier table. Measured cost on this Mac, relative to Default, golden-hour chase view, 12 cars, native resolution (from Metal System Trace or interleaved 20 s runs; single-run values are ±1 ms):

| Key | Default | Alternative | Frame time | Visible effect |
| --- | --- | --- | --- | --- |
| `shadow_soft_quality` | 1 (Very Low) | 2 (Soft Low) | +0.5 ms | no visible difference under MetalFX, which averages the per-frame filter noise (`logs/env/flicker/soft*`); Default used 2 with SMAA |
| | | 3 (Soft Medium) | about +2.3 ms | smoother sun penumbra close up; Max |
| `shadow_sun_size` | on (0.53°/0.8° sun) | off | −1.6 ms (−2.0 ms overhead) | hard-edged shadows |
| `shadow_atlas` | 4096 | 8192 | +1.3 ms | sharper shadows and thin casters; Max (16384 per the Max spec) |
| `shadow_blend_splits` | on | off | −0.75 ms | shadows end visibly at cascade boundaries; keep on |
| `shadow_distance` | 260 m | 200 m | no measurable change | |
| `shadows` | on | off | −2.7 to −3.8 ms | no sun shadows; lowest tiers only |
| `ssao_quality` | 0 (Low, half res) | 2 (High) | +0.7 ms | none visible at native Retina resolution |
| `ssao` | on | off | about −1.5 ms (half of it is the prepass writing normals) | no contact shadows |
| `ssil` | off | on | about +2.2 ms | bounce light; Max |
| `ssr` | off | on | about +1.8 ms | reflections on paint and wet areas; Max |
| `glow_bicubic` | off | on | +0.6 ms | none visible |
| `glow` | on | off | −1.15 ms | no bloom on lamps, sun glints and the sky |
| `fog` | on | off | −0.6 ms | no aerial haze |
| `aa`, `scale` | metalfx, 0.77 | smaa, 1.0 | −0.5 ms chase, −1.2 ms cockpit | crisper but crawling fences, rails, lattices and distant poles; the over-sharp look |
| | | taa (Godot's own, 1.0) / taa_fxaa / taa_smaa | +1.9 / +2.3 / +2.7 ms over metalfx 0.77 (chase 60 fps, 1% low 54) | stable like MetalFX but below the 60 fps floor here |
| | | metalfx 0.85 / 1.0 | +1.7 / about +5 ms | slightly sharper; 1.0 is the Max setting |
| | | fsr2 (scale 0.85) | +5 ms | |
| `lod_fade` | on | off | −0.4 ms | detail levels and far ends switch with a hard pop |
| `scale` | 1.0 | 0.25 | 223 fps instead of 71 | resolution; for profiling only |

- **Max-only switches:** measured on Max, sunny chase view, single 10 s runs, each relative to Max without the car probe and SDFGI (47.6 ms, 21 fps); `logs/env/tiers/fps/a_*`, `v_*`, `w_*`:

| Key | Max | Set back to | Frame time saved | Visible effect |
| --- | --- | --- | --- | --- |
| `car_probe` | on, every frame, shadows, 300 m | off | about 58 ms without SDFGI (9.4 → 21 fps), 54 ms with it (7.3 → 12 fps) | fence, wall and road recognisable in the doors; paint reads darker because it reflects the road and wall instead of only the sky |
| `car_probe_shadows` | on | off | about 46 ms of the 58 | shadowed areas appear lit in the paint reflections |
| `car_probe_interval` | 0 (every frame) | 7 (one face a frame, probe moved every 7 frames) | about 44 ms, 1% low 8.9 fps | reflections lag the car by 7 frames |
| `car_probe_distance` | 300 m | 100 m | none measurable | |
| `sdfgi` | on (6 cascades, 0.2 m, occlusion, 96 rays, 1-frame light update) | off | about 36 ms in Max (+9.4 ms when added to Default) | sky light no longer leaks under roofs, into the cabin, arches and the Armco shadows; a faint yellow bounce on the pit canopy glass |
| | | 32 rays with 4-frame light updates; 0.4 m cells; half-resolution GI; 4 cascades with 32 rays | 5.6, 5.6, 2.4, 7 ms | not compared visually yet |
| `shadow_soft_quality` | 5 (Soft Ultra) | 2 | 5.8 ms | clean penumbra on roof trusses and the car shadow |
| `shadow_atlas` | 16384 | 4096 | 2.4 ms | sharper thin casters; the 16-bit 16K atlas is 512 MB; Max uses 5.9 GB of video memory in all against 2.1 GB at Default (32 GB machine; below 12 GB the atlas falls back to 8192) |
| `ssil` | Ultra, full resolution | off | 6.8 ms | colour bleed and extra contact darkening |
| `ssr` | 256 steps, full resolution | off | 3.6 ms | road and curbs in the lower body |
| `ssao_quality`, `ssao_half` | 4 (Ultra), full resolution | 0, half | 2.8 ms | slightly crisper contact shading |
| `aa` | metalfx, scale 1.0, mip bias −0.5 | smaa | 5.8 ms | see the anti-aliasing decision below |
| `lod_scale`, `furniture_shadows_all`, `mesh_lod_threshold` | 3, on, 0 | 1, off, 1 | 0.6 ms | furniture keeps full detail three times further |
| road and terrain detail fade | 120–180 m | 22–34 / 25–40 m | 1.1 ms | asphalt and grass detail visible to the next corner |
| `shadow_distance` | 400 m | 260 m | none measurable | |
| `aniso_detail` | on | off | within noise | sharper normal and roughness detail at grazing angles |

- **What each tier sets** (keys not listed are the same in every tier: `rt` is off everywhere and reserved for when the engine ships ray tracing on Metal):

| Switch | Low | Medium | Default | Max |
| --- | --- | --- | --- | --- |
| Anti-aliasing, scale | FXAA, 0.75 with FSR 1 | FXAA, 1.0 | MetalFX temporal (FSR 2 off Apple), 0.77 | MetalFX temporal (FSR 2 off Apple), 1.0, mip bias −0.5 |
| Anisotropic filtering | 4x | 8x | 16x on albedo | 16x on every surface, furniture and car sampler; debanding on |
| Detail-level ranges, mesh LOD threshold | ×0.5, 2 px | ×0.75, 1 px | ×1, 1 px | ×3, 0 px |
| Detail-level transitions (`lod_fade`) | dithered cross-fade | dithered cross-fade | dithered cross-fade, re-randomised each frame for the temporal resolve | as Default |
| Sun shadow atlas, splits, blending | 2048, 2 at 15%, off | 4096, 2 at 15%, on | 4096, 4 at 6/18/45%, on | 16384, 4 at 4/12/35%, on |
| Shadow distance, filter, sun size | 120 m, hard, off | 200 m, Very Low, on | 260 m, Very Low, on | 400 m, Ultra, on; bias 0.03, normal bias 1.0; every furniture level casts |
| Positional shadows (none in the scene yet) | 1024, hard | 2048, Very Low | 4096, Medium | 8192, Ultra |
| SSAO | off | Low, half | Low, half | Ultra, full, adaptive 1.0 |
| SSIL, SDFGI, SSR | off | off | off | on (Ultra full; 6 cascades; 256 steps full) |
| Reflection probes | none | none | none | one following the watched car (every frame, 30 m, shadows, only cars receive it), static ones over the pit lane and the grandstand (box projection, updated on load and preset change) |
| Sky reflection size | 256 | 512 | 1024 | 2048 |
| Glow, upscale | off | on, linear | on, linear | on, bicubic |
| Road / terrain detail fade | 14–22 / 15–24 m | 18–28 / 20–32 m | 22–34 / 25–40 m | 120–180 m |

- **Results** (average fps / 1% low, fullscreen 3456x2168, 12 cars, mean of two 30 s runs, the spread between repeats under 0.5 fps; `logs/env/tiers/fps/`):

| Tier | Chase sunny | Chase golden | Cockpit sunny | Cockpit golden |
| --- | --- | --- | --- | --- |
| Low | 172.2 / 140.6 | 176.0 / 143.4 | 184.6 / 144.5 | 187.7 / 146.5 |
| Medium | 87.5 / 77.1 | 88.7 / 76.2 | 104.7 / 88.2 | 108.2 / 91.6 |
| Default | 69.5 / 62.9 | 70.1 / 63.0 | 76.5 / 67.2 | 78.0 / 68.0 |
| Max | 7.3 / 6.8 | 9.5 / 6.3 | 7.3 / 6.7 | 10.2 / 9.2 |
| Max without car probe and SDFGI (10 s runs) | 21.0 / 19.1 | 20.0 / 18.1 | 20.8 / 19.8 | |

  Default was 73.3 / 65.5, 72.9 / 60.8, 86.7 / 73.5 and 89.2 / 75.7 before the flicker and pop pass below (SMAA at native resolution, hard detail-level switches; re-measured on the day, same as the frame-rate pass); the Low, Medium and Max rows predate it. Low and Medium are meant for phones and weaker machines and could not be tested on one; on this Mac Medium takes 84% of Default's frame time and Low 42% (most of Low's saving is the 0.75 render scale, no SSAO, no glow and hard two-split shadows). A phone renders far fewer pixels than this 7.5-megapixel display, so the per-pixel savings carry over, but whether Medium holds 60 fps on a given phone needs a device run; a phone build would also use the Mobile renderer, whose cost profile differs. Max is far below the 30 fps the Max spec hoped for: per the owner it is the tier where cost on this Mac is not a concern, so it keeps the spec's settings, and the switches above show where to trade if it should be drivable here (no probe shadows and SDFGI's cheaper ray and light settings change little).
- **Anti-aliasing for Max: MetalFX temporal at scale 1.0.** On still frames it resolves the far catch fence, the floodlight ladders, guy wires and the grandstand seats that SMAA breaks into dots and dashes, and it stops them crawling (`logs/env/tiers/aa/still_*`). In pans at about 120 km/h (frames captured at a 60–75 fps time step, `logs/env/tiers/aa/pan_*`) it shows no ghost trails behind the car or the wing; the alpha-blended catch fence close to the camera and fine asphalt texture are softer than with SMAA while moving, which reads like mild motion blur. The fence stays alpha-blended. FSR 2 is the fallback off Apple hardware.
- **Car grounding:** Driving cars cast a continuous sun shadow from a closed body mesh and four wheel cylinders, with the moving wing kept separate. Cockpit view restores the actual meshes. One extra draw per car shades the road under the body and tyres, fading as they lift and easing off under the floodlights. Set `CONTACT_SHADOW=0` to compare. Car meshes are `GI_MODE_DYNAMIC` in Max so they receive SDFGI without being written into it. With SDFGI the wheel arches, the underside and the cabin go properly dark and the Armco and grandstand shadows deepen. At 65–193 km/h (bursts at 9–49 s and above 180 km/h, `logs/env/tiers/sdfgi_speed/`) there were no blotches, light leaks or visible cascade lag between consecutive frames; the AI did not reach 250 km/h in these runs. The car probe first lit the road in a moving 30 m square around the car and made it visibly brighter; limiting its `reflection_mask` to the car layers fixed that (cars are on layer 2, the watched car on layer 20 so the probe does not see itself). The static probes first brightened the pit floor and the road at their box edge, because a probe's own ambient replaced the sky ambient; with ambient off and the boxes kept off the track they only add local reflections, at no per-frame cost.
- **Crops:** Default against Max at 100% in `logs/env/tiers/crops/`; full shots per tier in `logs/env/tiers/<tier>/`.
- **Flicker and pop pass (December 2026):** the owner saw trackside objects flicker (some with the camera still, others while moving) and look over-sharp, and floodlight masts vanish and pop back in. Evidence, frame sequences and videos in `logs/env/flicker/` (`before/`, `after/`, `*_before.mp4`, `*_after.mp4`, `flood_strip_*`, `*_heat.png`), recorded with `tests/flicker_capture.gd` (renders off-screen at 3456x2168 into a sub-viewport, so it keeps working when the window is covered; run it with `--fixed-fps 60`; `ONLY=flood,garage_static,garage_car,fence_pass,grid,race`).
  - **Stationary flicker** came from the chase camera, not the models: its speed-based field of view moved by about 0.00001° a frame while the car stood still, and every change refits the sun's shadow cascades, so fine shadows (fence posts, rails, the pit wall) re-rasterised each frame. Shadow bias, filter quality, SSAO and the car itself made no difference; freezing the camera did. `chase_camera.gd` now changes the field of view only when it moves by 0.01° or more; the flicker in the parked view dropped from 0.49% of pixels to 0.01% (`logs/env/flicker/before_garage_car_heat.png` against the after one). A free camera at the garages shows no flicker in either version, so the pit-building dividers themselves were not z-fighting in these runs.
  - **Detail levels cross-fade:** furniture levels and their far ends now fade over ±10% of the switch distance with a dither (`lod_fade` in the tier tables). Each instance fades by its own distance in the furniture shader (`lod_fade` instance uniform), the next level fills exactly the pixels the previous one leaves, and the multimesh cell is culled only once all its instances have faded, so a 40 m cell no longer switches as one. Faded-out instances collapse in the vertex shader. With a temporal resolve the dither pattern changes every frame and reads as a blend. The tower and building classes switch later (160/480 m and 220/700 m, far ends at the camera's 4000 m) so tall silhouettes keep their detail in view. Car parts with a detail range (cabin, discs, calipers, branding, underbody) dither out over ±15% of their range through a distance-faded copy of their material, except the paint and lamp materials, which stay per car. Before, the hard switches were measured from each mesh's bounding-box centre, which differed between levels by up to 4 m on the floodlight, so a level could be missing for several frames; most of the floodlight's missing mast was the import re-decimating the hand-built levels, fixed in the assets (`flood_strip_120m_*`).
  - **Anti-aliasing:** Default now uses MetalFX temporal at 0.77 render scale. It holds thin geometry steady and gives the soft, solid edges the owner asked for, at 0.5 ms more than SMAA in the chase view and 1.2 ms in the cockpit. Godot's own TAA at full resolution looked as stable but cost 1.9 ms more again and put the chase view at 60 fps with 1% lows of 54, below the floor, so it is not used; Medium keeps FXAA because MetalFX there costs 1.6 ms (72 instead of 81 fps), too much for the weaker devices it is for. To pay for the resolve the sun filter dropped to Very Low, which looks the same under MetalFX. No ghost trails were seen behind fast cars, the wing, the wheels, the racing-line arrows or the tyre marks, in the chase or cockpit view (`race_chase_*`, `race_cockpit_*`); kerbs right next to the camera are a little softer while moving. The catch fence stays alpha-blended: it casts no shadow and its mipmapped alpha resolves smoothly, where alpha hash would add noise and alpha-to-coverage needs MSAA. Grime on barriers and buildings was halved (0.15 and 0.12).
  - **Car mesh detail levels:** the car imports keep Godot's generated levels; at the 1 px threshold the grid at 15–60 m looks the same as with them off (`mesh_lod_threshold=0`), and the car has no hand-built levels for them to fight with.

### Later
- Weather: a wet track with reflections, spray and drying lines.
- People.
- More tracks reusing the same materials and furniture.

## Decisions (owner)

- **Mood:** sunny afternoon as the default, plus an evening golden-hour preset.
- **Downloads:** CC0 assets from Poly Haven and ambientCG may be downloaded.
- **Large files:** large assets stay out of git for now.
- **Time:** multi-hour runs are fine. If usage runs out, work resumes when it resets.
- **Execution:**
  - **Look and surfaces:** phases 1–2 are run by an engineering agent.
  - **Furniture models:** phase 3's models are built in Blender by a modelling agent in parallel.
  - **Review:** each phase is reviewed against the gates above before it is committed.
