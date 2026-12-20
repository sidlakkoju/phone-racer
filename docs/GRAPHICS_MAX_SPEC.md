# Max graphics tier: review and spec

The original review from 2026-12-01 documents the design of Max. The Ultra RT and Path tiers are described under [Hardware ray tracing](#hardware-ray-tracing). The Max table in section 3 uses keys from `Graphics.DEFAULT` where available.

Max is the tier from section 7 of [ENVIRONMENT_PLAN.md](ENVIRONMENT_PLAN.md): every feature at full quality regardless of cost on this Mac, for the RTX 5080 PC, newer Macs and screenshots. It is exempt from the 100/120 fps policy. The only frame-rate requirement proposed here is that it stays usable on the M1 Max (target 30 fps or better at native resolution, 60 with MetalFX at 0.67 scale).

## How this was reviewed

- **Existing shots:** `logs/env/phase0..3/`, `logs/env/phase3/specials/`, `logs/env/phase3/crops/`, `art/env/renders/`.
- **New shots:** two short 1280x800 windowed runs (about 90 s and 40 s) with a throwaway script outside the repo. One compared today's settings with a "Max preview" (SDFGI, SSR, SSIL, 16K shadow atlas, Ultra soft shadows, full-resolution Ultra SSAO, then volumetric fog), the other compared anti-aliasing modes on the same distant view. No game file was changed.
- **Evidence:** crops are in `logs/env/max_review/` (git-ignored); the full preview frames are in `logs/env/max_review/preview/` named `<preset>_<base|max|maxvol>_<shot>.png`.
- **Reference photos:** `art/env/reference/graphics/` (git-ignored, Wikimedia Commons): three 992 GT3 RS photos, three Red Bull Ring race photos, a Suzuka lock-up with tyre smoke, a Brands Hatch kerb, a gravel trap, a Sebring night shot with glowing brakes, a Hockenheim Supercup shot.
- **Original review** used `4.7.2.stable.official.ed1daf0bf`. Its class reference was dumped with `godot --doctool` and checked for every setting named below. Current builds use [Godot 4.8 stable](../README.md#quick-start).

**Not measured:** GPU cost. `RenderingServer.viewport_get_measured_render_time_gpu` returns 0 on the Metal driver, and a benchmark was running on the machine, so every cost below is an estimate to be confirmed with `tests/race_fps.gd`. The second capture run overlapped another agent's `env_shots.gd` run at about 21:05; any benchmark sample from that minute should be discarded.

## Hardware ray tracing

The desktop Ultra RT preset extends Max on Godot 4.8 with Vulkan, Forward+, ray queries and device buffer addresses. The original four settings keep their save indices. A device without those features clamps a saved Ultra RT selection to its own highest tier. Keep the phone catalog unchanged.

The camera compositor in [tools/desktop/rt](../game/tools/desktop/rt/) runs after opaque shading and before glass and spray. It builds a bottom-level acceleration structure for each unique triangle batch. The top level references the placed scenery, moving cars and their articulated parts. The render thread receives interpolated transforms each frame. Static track meshes survive changes of car, camera and weather. Removing the tier releases the ray scene and restores the existing camera effects.

- Trace glossy reflections against track geometry, simplified foliage and the current field. Sample the rendered image for visible hits. Outside the image, shade the hit triangle from its material, orientation and sun visibility. The sky, reflection probes, screen-space reflections and local car mirror remain available.
- Sample the solar disc for visibility and trace a short diffuse bounce for contact shading and color transfer. The casts supplement the existing shadow maps and indirect lighting. Branch clusters approximate foliage. Transparent fence netting and the rain particles are outside the ray scene.
- Trace at half width and height. Use paired samples on close surfaces, motion vectors for history and depth and normal weights to recover the full-size image. Thin highlights can still shimmer in motion.
- Validate with `PHONE_RACER_PORT=0 PHONE_RACER_NO_SAVE=1 GFX_TIER=rt godot --path game --rendering-method forward_plus --resolution 1920x1080 --fixed-fps 30 --script res://tools/desktop/rt/scene_test.gd`. The test changes an off-camera car from red to blue and reads the reflected color back from the other door. The geometry test in the same folder runs headless, as does `res://tests/rt_tier_test.gd` for the fallback. With Vulkan, the tier test also exercises cleanup and reselection.

On Linux the pipeline cache now saves after 64 MiB of growth. With the 3 MiB default, a cache write blocked a frame for about 55 ms during the first cockpit race on both Max and Ultra RT. The higher threshold reduces writes during driving. Godot still saves changes at shutdown.

### Path lighting

Choose **Path** after Ultra RT or use `GFX_TIER=path`. It uses the same hardware feature checks and appends one save index. Switching between traced presets rebuilds the compositor. Changing the camera restores its environment and cull mask and invalidates the light history.

- The active camera uses a neutral Forward+ material pass. It excludes the sun and disables SSAO, SSIL, SSR and the local road mirror. The path integrator supplies direct sun, diffuse bounce light and glossy reflections. The primary depth and normals retain fine surfaces such as grass and cabin trim. Decals, lamps, local light textures, atmospheric effects, transparent rain, spray and HUD still use Godot's renderer.
- Trace from the eye, sample the solar disc for visibility, and follow paired diffuse directions and a separate glossy branch. Each walk can hit up to four more surfaces. Use Fresnel sampling for secondary reflections, Russian roulette after two hits and the current sky for misses. Secondary materials are approximations. Energy clamps, extra foliage transmission and a minimum cabin exposure trade physical accuracy for stability and readability.
- The canopy uses the branch geometry and interpolated UVs for alpha tests in ray queries. Holes admit light and let rays reach geometry behind the leaves. Individual verge blades and far tree silhouettes remain raster details. Glass uses a separate reflected path, blended after transparency so the cabin cannot darken the reflected sky.
- Path lighting targets 1.44 million eye samples per frame, capped at the native dimensions and with a minimum of three fifths of each dimension (2064 × 864 for 3440 × 1440). Geometry and material detail use the full primary buffer. Signed depth separates moving cars from stationary surroundings during reprojection. Compare a tracked vehicle against camera-relative depth and reject changes in surface finish for the glossy history. The reconstruction filter expands on fast-moving vehicle pixels to suppress noise in spinning wheels.
- Run the Vulkan scene test above with `GFX_TIER=path`. Alongside the off-camera paint check, it reads back diagnostic pixels for primary hits and diffuse and glossy paths reaching at least two more surfaces. The tier test exercises both directions of a live switch. Use a real-time race with VSync disabled for performance checks. Fixed-step movie capture measures image quality only.

### iPhone Metal ray tracing

- On an iOS device, require the Metal Mobile renderer, `supportsRaytracing` and [Apple GPU family 9 or newer](https://developer.apple.com/documentation/metal/improving-your-games-graphics-performance-and-settings). The opt-in setting lives in the local race preferences. The phone controller cannot change it. [The native extension](../sim/godot/src/metal/) calls Metal directly. The [iOS startup code](../tools/ios/metal_sync.cpp) enables native hazard tracking before Godot creates the shared texture.
- The render thread submits a Metal command buffer on Godot's own queue. An independent 512 × 240 texture feeds both road shaders before the regular 3D pass and MetalFX upscaling. The native kernel compiles asynchronously on first use. Regular road lighting remains active until the first complete dispatch. No CPU readback is required during play.
- Trace camera rays against the circuit and pit geometry. In rain, bounce toward the nearest visible surface of a car, including geometry outside the camera frame. The water film, Fresnel response and pavement normals control the reflected light. On dry roads four short visibility rays estimate how much skylight the cars block. Scenery reflections and indirect bounces are outside this pass.
- Each track and car model has a shared triangle acceleration structure. Up to twelve car instances follow their interpolated poses and current paint. Reduced meshes keep the reflected wheels and moving panels in a fixed pose. The ordinary road shaders resume in Low Power Mode, under serious or critical thermal pressure, or on a Metal failure.
- On a Mac with Apple silicon, run `GODOT_MTL_SYNC_MODE=none GFX_MOBILE=1 GFX_METAL_RAYS_TEST=1 PHONE_RACER_PORT=0 PHONE_RACER_NO_SAVE=1 godot --path game --rendering-driver metal --rendering-method mobile --script res://tests/metal_scene_test.gd`. The sync mode matches the device's native hazard tracking. The Mac-only test flag permits software ray queries. Set `METAL_SHOTS` to an existing folder to capture on/off pairs. This validates ray output but cannot measure physical iPhone performance.
- For a device comparison with [mobile_bench.gd](../game/tests/mobile_bench.gd), run `BENCH=race BENCH_LIGHTING=3 BENCH_OPP=11 BENCH_CAR=2 BENCH_SECONDS=40` twice with `BENCH_METAL_RAYS=0` and `BENCH_METAL_RAYS=1`. Use separate log names. Compare frame times, 1% lows and thermal state. Check the logged fraction of frames with the ray texture bound, since throttling can suspend the pass mid-run.

## Original Godot 4.7 constraints

- **Hardware ray tracing is plumbing only.** 4.7 added acceleration structures and ray-tracing pipelines to `RenderingDevice` (`blas_create`, `tlas_create`, `raytracing_pipeline_create`, `raytracing_list_trace_rays`; feature flags `SUPPORTS_RAY_QUERY` and `SUPPORTS_RAYTRACING_PIPELINE`; GH-99119, refactored in GH-118044). The API is marked experimental and the coverage found describes it as Vulkan only.
- **No built-in effect uses it.** `Environment` in 4.7.2 has no ray-traced GI, reflections, shadows or AO. The GI choices are still SDFGI, VoxelGI, LightmapGI, SSIL and reflection probes.
- **On this Mac it is unavailable.** Queried at runtime on the Metal driver: `SUPPORTS_RAY_QUERY = false`, `SUPPORTS_RAYTRACING_PIPELINE = false`, `SUPPORTS_HDR_OUTPUT = true`.

Other 4.7 changes that matter here: HDR output (macOS, iOS, Windows with D3D12, Linux Wayland), `AreaLight3D`, clearcoat that is now energy-conserving and picks up sky and probe reflections, and `DrawableTexture2D`. 4.6 rewrote screen-space reflections (Hi-Z tracing; `environment_set_ssr_roughness_quality` is now a no-op and warns). There is still no built-in motion blur.

What each realistic alternative would fix here:

| Technique | Works with a track built at runtime | What it fixes in this game | Verdict for Max |
| --- | --- | --- | --- |
| SDFGI | Yes, fully real time | Sky light no longer leaks under the grandstand roof, into the garages, wheel arches and under the car; bounce from grass and red curbs; rough reflections of the surroundings | Use. Seen working in the preview frames. Needs a check at 250 km/h for cascade popping |
| VoxelGI | Yes, `bake()` works in exported builds if the geometry exists first | Sharper, more stable GI in a small volume | Fallback for the pit straight only if SDFGI pops; at 512 subdivisions a 250 m volume is 0.5 m voxels |
| LightmapGI | No. Baking is editor only and the track is generated in code | Would give the best static AO and bounce | Not for Max until tracks are saved as scenes. Future note |
| Reflection probes | Yes | Local reflections on paint and glass (fence, grandstand, curbs, other cars) that the sky cubemap cannot give | Use: one probe that follows the player's car, plus static ones at the pit straight |
| SSR | Yes | Contact reflections: the road and curbs in the lower body, the car in pit-building glass, the wet track later | Use at full resolution |
| SSIL | Yes | Short-range colour bleed (curb red on a white sill) and extra contact darkening | Use at Ultra |
| SSAO | Yes | Contact shading at tyres, barriers on grass, fence posts | Use at Ultra, full resolution |
| Contact shadows | No engine feature | Tyre-to-road contact | Do it with a blob decal under each tyre and the body |

## 1. Realism gaps, ranked by how visible they are

Each entry: what is wrong, evidence, the fix in Godot 4.7, the tier, the expected cost and how to verify. "Default" means it is cheap enough to belong in the normal tier as well, usually at lower density.

### 1. The world is empty and visibly ends

- **Problem:** there is no vegetation at all, no tree line, no distant terrain. Every horizon is a smooth green hill against the sky photograph, and from above the landscape is a square with the proving-ground grid beside it. The reference circuits are defined by dark tree masses, fields and buildings behind every corner (`art/env/reference/graphics/redbullring_elms.jpg`). The cumulus sky also casts no cloud shadows on the hills, so they are lit perfectly evenly.
- **Evidence:** `logs/env/max_review/01_bare_hills.png`, `logs/env/max_review/02_world_edge.png`.
- **Fix:** this is phase 4 of the environment plan and it is the single largest gain.
  - Trees and bushes as MultiMesh with three detail levels and an octahedral impostor beyond 150 m; tree lines placed by rule behind the barriers and on ridge lines; two-sided leaf shading with `backlight` for sun through foliage.
  - Terrain extended to about 4 km with a low-detail outer ring, and the proving ground hidden when a track is loaded.
  - Cloud shadows: a scrolling soft mask sampled in world space by the terrain, road and furniture shaders through a global shader uniform, multiplying direct sun only.
- **Tier:** Default (with detail levels). Max raises density, removes the impostor distance cap, and lets all tree detail levels cast shadows.
- **Cost:** large asset and placement job. Runtime in Max perhaps 2-4 ms with shadows.
- **Verify:** `fast_corner`, `skyline`, `overhead` and `catch_fence_far` shots show no bare horizon and no terrain edge from any drivable position or camera.

### 2. The car does not sit in the scene

- **Problem:** the body and glass reflect only the sky photograph. The fence, wall, grandstand, flags, curbs and road are missing from the paint, so the car reads as pasted in. Sky light leaks into the wheel arches, the diffuser and under the floor, which are mid-grey where the reference car is black (`art/env/reference/graphics/gt3rs_992_track_a.jpg`). There is no dark contact patch where the tyres meet the road.
- **Evidence:** `logs/env/max_review/04_car_body.png`, `logs/env/max_review/03_tyre_wheel_base.png` against `03_tyre_wheel_maxpreview.png` (the arch and barrel go properly dark with SDFGI and full-resolution Ultra SSAO).
- **Fix:**
  - A `ReflectionProbe` parented to the player's car: `update_mode = ALWAYS`, 30 m box, `box_projection` off, the car's own layers excluded by `cull_mask`, `enable_shadows` on, `ambient_mode` disabled. Reflection atlas at 512 px.
  - SSR on at full resolution for the road and curbs in the sills and bumper.
  - SDFGI on (settings in section 3), with every car mesh set to `GI_MODE_DYNAMIC` so the cars receive it without smearing into the distance field.
  - A soft multiply blob under each tyre and one under the floor (a `Decal` on the ground layer, or a quad in the tyre-mark batch), fading with ride height.
- **Tier:** probe, SSR and SDFGI are Max. The contact blobs and full-resolution SSAO near the car are Default candidates.
- **Cost:** the always-updating probe redraws the scene for six faces and is the most expensive single item (estimate 3-6 ms here). SDFGI 2-4 ms, SSR 1-2 ms.
- **Verify:** repeat `car_closeup` and the low wheel shot beside the catch fence: the fence and wall must be recognisable in the door and rear quarter, the arch interior must be near black, and there must be no light gap under the tyre.

### 3. Tyres, wheels and brakes are untextured

- **Problem:** the tyres are a pale, uniform grey with no sidewall lettering, tread or shoulder, lit almost as bright as the paint. Real tyres are the darkest thing on the car (albedo about 0.03) with a satin sidewall. Brake discs are flat grey with no drilled or swept surface, and nothing glows under braking.
- **Evidence:** `logs/env/max_review/03_tyre_wheel_base.png`.
- **Fix:** a tyre material with albedo 0.03-0.05, roughness 0.55 on the sidewall and 0.8 on the tread, and a normal map with sidewall text and Cup 2 R tread; a disc material with a radial anisotropic swept finish (`anisotropy_enabled`, flow map) and drilled holes in the normal and AO; a disc emission driven by a simple temperature model (heat from brake power, cooling with speed; visible orange from about 550 °C, as in `brake_glow_sebring.jpg`).
- **Tier:** Default. Max adds 4K tyre textures and keeps discs and calipers visible to 200 m (70 m today).
- **Cost:** negligible at runtime.
- **Verify:** low wheel shot in both presets; a 250-80 km/h stop at golden hour shows the glow build and fade.

### 4. Sun shadows are grainy and coarse

- **Problem:** shadow edges are ragged and noisy. `soft_shadow_filter_quality=2` is "Soft Low" in the engine's enum (0 hard, 1 very low, 2 low, 3 medium, 4 high, 5 ultra), with a 4096 atlas shared by four splits over 260 m.
- **Evidence:** `logs/env/max_review/05_shadow_edge.png`. Compare `preview/sunny_base_start_chase.png` with `preview/sunny_max_start_chase.png`: the grandstand roof trusses and the car shadow become clean at 16K and Ultra.
- **Fix:** Max uses a 16384 atlas, Soft Ultra, the real 0.53° sun size (penumbra widens with distance), splits at 0.04/0.12/0.35 over 400 m with blending on, `shadow_bias` and `shadow_normal_bias` retuned for the finer texels, and shadow casting on every furniture detail level. If temporal AA is active, the filter noise is also integrated over frames.
- **Tier:** Max. Default should try Soft Medium (3), which may be nearly free.
- **Cost:** 16K is four times the 8K shadow fill and about 512 MB of 16-bit depth; estimate 2-4 ms. Fall back to 8192 below 12 GB of video memory.
- **Verify:** `05_shadow_edge` crop shows a smooth penumbra with no grain; the catch fence mesh casts a readable shadow at 10 m; no peter-panning under the tyres.

### 5. Golden hour is not golden

- **Problem:** the preset reads as an overcast dusk. In the chosen sky photograph the sun sits behind cloud, so there is no warm key light, no long shadows and no rim on the car. The asphalt goes nearly black, and looking toward the sun the road shows one thin orange streak instead of a broad glare. There is no bloom around bright sky and no light shafts.
- **Evidence:** `logs/env/max_review/06_golden_flat.jpg`, `06_golden_car.png`, `06_golden_to_sun.png`.
- **Fix:**
  - Replace the golden sky with a CC0 photograph that has a clear low sun (Poly Haven has several at 5-12° elevation), or keep it and rename the preset "Dusk". With a visible sun, `sim/envbake` gives a strong warm key (expect a sun-to-sky ratio well above today's).
  - Raise asphalt specular response at grazing angles: the rubbered line should be clearly glossier (roughness about 0.35) than the aggregate so the racing line shines toward a low sun, as it does in every low-sun circuit photograph.
  - Volumetric fog in this preset for shafts through the grandstand and trees (density about 0.0015, anisotropy 0.7, length 800 m). The preview at 0.004 was too milky: `preview/golden_maxvol_start_chase.png`.
  - Glow with wider levels so the sun disc and headlights bloom; floodlights as real lights (see the settings table).
- **Tier:** the new sky and the roughness change are Default. Volumetric fog is Max.
- **Cost:** volumetric fog 1-2 ms at the larger froxel grid.
- **Verify:** `golden_car_closeup` shows a warm rim and a long shadow; `golden_skyline` shows a broad road glare toward the sun.

### 6. Grass is a flat photograph

- **Problem:** lawn and meadow are textures on a smooth surface. At driver eye height there are no blades, no silhouette against the curb or the Armco, and the mown stripes are barely visible. The few weed tufts at barrier feet stand out as isolated cards.
- **Evidence:** `logs/env/max_review/07_grass_flat.png`.
- **Fix:** instanced grass blades (one MultiMesh per terrain cell, vertex-shader wind, colour and height taken from the terrain shader's own lawn/meadow/dry/dirt masks so the blades match the ground), short and dense in the mown band, long and sparse in the meadow, none on turf, gravel or run-off. Density fades with distance and the ground texture takes over.
- **Tier:** Default to 40 m at low density. Max to 150 m at about four times the density, with blade shadows in the first split.
- **Cost:** Max estimate 2-3 ms; this is mostly vertex work and overdraw.
- **Verify:** `armco_run` and `turf_chase`: the grass edge against the curb and under the Armco is a ragged silhouette, and no density ring is visible while driving.

### 7. Painted and loose surfaces look printed

- **Problem:**
  - **Curbs:** the wear is a blobby noise pattern and the 6 mm ridges are invisible, so the curb is a flat sticker. Real curbs are clean, saturated paint with tyre scuffs along the driven edge and dirt in the troughs (`lockup_smoke.jpg`, `kerb_brands_hatch.jpg`).
  - **Tarmac run-off:** the red and white stripes break up like digital camouflage. Real painted run-off is crisp and saturated, with wear only in arcs where cars run wide (`redbullring_elms.jpg`).
  - **Gravel:** a flat beige plane with a moiré rake pattern, no stones, no depth, no ruts.
  - **Edge line:** wear is hard-edged speckle.
- **Evidence:** `logs/env/max_review/08_curb.png`, `09_runoff_noise.png`, `10_gravel.png`.
- **Fix:**
  - Curbs: real sawtooth geometry (25-50 mm steps, mesh step 3 cm instead of 12.5 cm), wear moved from noise to tyre-path masks, and a dirt and rubber layer in the troughs.
  - Run-off: clean paint with a clearcoat-like roughness of 0.45, wear driven by distance from the racing line.
  - Gravel: the height channel already packed in `gravel_nh` used for parallax occlusion mapping within 20 m (8-32 layers), stone-scale normal detail, self-shadowing, and later a displaced mesh that keeps ruts where cars have been.
  - All `_nh` samplers switched to `filter_linear_mipmap_anisotropic` (only the albedo samplers are today), which keeps normal and roughness detail at grazing angles.
- **Tier:** the paint and wear changes and the anisotropic samplers are Default. Curb geometry is Default if the triangle count allows. Parallax gravel is Max.
- **Cost:** parallax 0.5-1 ms where gravel fills the view.
- **Verify:** `turf_closeup`, `hairpin_chase`, `fast_corner` against the three reference photos.

### 8. Asphalt is uniform beyond the first 30 m

- **Problem:** the road's normal detail and its per-pixel roughness fade out between 22 and 34 m (25-40 m on the terrain), so most of the visible track is one flat grey with constant roughness. Real asphalt shows strong tone differences between the rubbered line, the clean aggregate off line, repairs of different ages and joints, visible hundreds of metres ahead, plus sparkle from the aggregate in direct sun.
- **Evidence:** `logs/env/max_review/12_asphalt_far.png` against `redbullring_elms.jpg` and `lockup_smoke.jpg`.
- **Fix:** Max moves the detail fade to 120-180 m and relies on anisotropic filtering for stability; stronger macro albedo variation (today plus or minus 13%, real surfaces vary by 30% or more); patches with visibly different age and roughness; a glint term from the normal map at sun-facing angles. Texel density is already right for the chase camera (4K over 3.2 m is about 0.8 mm per texel, one texel per pixel at 2 m on this display); an 8K asphalt set only helps the bumper camera and displays wider than 3456 px.
- **Tier:** the variation changes are Default. The long detail distance is Max.
- **Cost:** about 1 ms of extra texture sampling.
- **Verify:** `crest_chase` and `banked_chase`: the racing line, patches and joints stay readable to the next corner, with no shimmer in motion.

### 9. Thin geometry breaks up at distance under SMAA

- **Problem:** with SMAA the catch fence becomes dots, guy wires and floodlight ladders stipple, and the gantry lettering is unreadable. These crawl in motion.
- **Evidence:** the same frame in seven modes: `logs/env/max_review/13_aa_smaa.png`, `13_aa_taa.png`, `13_aa_taa_smaa.png`, `13_aa_fsr2.png`, `13_aa_metalfx.png`, `13_aa_msaa4_smaa.png`, `13_aa_msaa8.png`. FSR 2 at scale 1.0 resolves the fence, the wires and "START / FINISH"; MetalFX temporal at 1.0 is close and a little softer; plain TAA is stable but blurs the lettering away; MSAA 4x with SMAA is between SMAA and the temporal modes.
- **Fix:** Max uses a temporal upscaler as native-resolution anti-aliasing: MetalFX temporal on Apple hardware, FSR 2 elsewhere, both at `scaling_3d_scale = 1.0`, with `texture_mipmap_bias = -0.5`. A screenshot mode adds 1.5x supersampling (bilinear scaling with SMAA).
- **Risks to test before committing:** ghosting behind the car and wing in fast pans; the alpha-blended fence, tyre marks and smoke write no motion vectors and may smear; the tachometer needle. If the fence smears, switch it to alpha scissor under temporal modes (temporal accumulation removes the noise that ruled out alpha hash before). The non-temporal fallback is MSAA 8x with alpha to coverage on the fence plus SMAA.
- **Tier:** Max. Worth testing for Default as well, since MetalFX at 0.77 scale may be both faster and cleaner than SMAA at native.
- **Cost:** FSR 2 or MetalFX at 1.0 about 1.5-2.5 ms at 3456x2168.
- **Verify:** `catch_fence_far` stills, then a recorded 5 s pan at 200 km/h stepped frame by frame for ghost trails.

### 10. Nothing shows speed or tyre abuse

- **Problem:** there is no motion blur of any kind, wheels at speed show sharp strobing spokes, and there is no tyre smoke, dust, gravel spray, grass cuttings or heat haze (phase 5 is unbuilt). A lock-up in the reference produces thin blue-white smoke that hangs and drifts (`lockup_smoke.jpg`).
- **Evidence:** no frame in `logs/env/` contains any of these; `preview/sunny_base_hairpin_chase.png` shows a sliding car with marks but nothing in the air.
- **Fix:**
  - **Motion blur:** a `CompositorEffect` using the engine's motion vectors (they exist whenever a temporal mode is on) with per-object and camera blur, shutter 180° at the display rate, the player's car excluded in chase views so it stays sharp while the world streaks. A community add-on implements this approach for Godot 4; check its licence and 4.7 support before adopting it.
  - **Wheels:** above about 600°/s cross-fade the spokes to a pre-blurred wheel (rotationally blurred textures rendered in Blender at three speeds); the disc's drilled pattern blurs the same way. Tyre sidewall text blurs through the same texture set.
  - **Smoke and dust:** one shared `GPUParticles3D` per effect fed by `emit_particle()` from every car's wheels, strength from the same slip and lock values that drive the tyre marks; soft depth fade; lit by the sun and sky and darkened inside shadows; six-way-lit flipbook textures so smoke has volume at golden hour.
  - **Gravel and grass:** small mesh stones with ground collision (`GPUParticlesCollisionHeightField3D`), dust clouds, grass and dirt dragged back onto the road as marks.
  - **Heat haze:** a refraction layer over the road beyond 60 m in the sunny preset and behind exhausts.
- **Tier:** smoke, dust and spray are Default at low counts. Motion blur, wheel blur, six-way lighting, particle shadows and heat haze are Max.
- **Cost:** motion blur 1-2 ms; particles 1-3 ms with many cars sliding.
- **Verify:** a scripted lock-up, a power slide and a gravel excursion captured from the chase and a trackside camera; frame-step the wheel blur transition for popping.

### 11. Cockpit

- **Problem:** the A-pillar, roof lining and door card are visibly faceted and mis-shaded, the mirrors are blank grey rectangles, surfaces are a single flat black with no leather, Alcantara or carbon response, there is no windscreen reflection of the dash, no dirt or tint band, and exposure does not adapt between the dark cabin and the bright track.
- **Evidence:** `logs/env/max_review/11_cockpit.jpg`.
- **Fix:** repair normals and add geometry on the pillar, roof and door (Blender); fabric, leather and carbon materials with normal maps; working mirrors (two `SubViewport` cameras at reduced resolution, or planar probes); a faint dash reflection and dirt layer on the windscreen; auto exposure limited to about plus or minus 1 stop in cockpit views.
- **Tier:** mesh and material fixes Default. Mirrors at full rate and resolution Max (half rate and 256 px in Default).
- **Cost:** two mirror views cost roughly 15-25% of a frame each at reduced detail.
- **Verify:** `cockpit` and `cockpit_zoom` in both presets.

### 12. Glass

- **Problem:** windows are a uniform clear film: no Fresnel reflection, no tint, no edge frit, and the cabin is fully lit behind them. The reference glass is dark and mirror-like at glancing angles.
- **Evidence:** `logs/env/max_review/15_glass.png` against `gt3rs_992_track_a.jpg`.
- **Fix:** roughness 0.02, specular 0.5, alpha from Fresnel (about 0.25 facing, 0.9 at glancing), a slight green-grey tint, a frit band texture, and the cabin darkened by SDFGI or a baked interior occlusion. With the car probe and SSR the glass then carries real reflections.
- **Tier:** Default.
- **Cost:** negligible.
- **Verify:** `car_closeup` from three angles.

### 13. Paint, carbon and metal response

- **Problem:** the paint is set to metallic 0.6 and roughness 0.32, which gives a satin, slightly dirty look. Highlights are broad and there is no flake. Carbon parts are flat dark grey with a faint weave. Exhaust tips and wheel faces lack crisp reflections.
- **Evidence:** `logs/env/max_review/04_car_body.png` against `art/env/reference/graphics/gt3rs_992_b.jpg` and `gt3rs_992_c.jpg`.
- **Fix:** base roughness 0.5 with metallic 0 for solid colours (0.8 with a flake normal map for metallics), clearcoat 1.0 at roughness 0.03 with a very faint orange-peel normal; 4.7's clearcoat now reflects probes and conserves energy, so this responds properly once gap 2 is fixed. Carbon with an anisotropic weave normal and its own clearcoat. Per-colour presets.
- **Tier:** Default. Max adds the flake and orange-peel maps at 4K.
- **Cost:** negligible.
- **Verify:** a turntable of eight angles in both presets beside the reference photos.

### 14. Tyre marks

- **Problem:** the live marks work, but:
  - each segment has a fixed sine groove pattern and overlapping ends, so long marks show a beaded, ribbon-like look;
  - darkness tops out at about 0.68 in one pass and depends only on slip, not on load or speed;
  - marks fade after 90 s, where real rubber stays for the session and the line builds up;
  - lock-ups, power slides and understeer scrub all look the same;
  - marks sit above the road, so they do not change its roughness or normal.
  The baked skid marks in the road shader are uniform soft bands of equal width.
- **Evidence:** `logs/env/max_review/14_tyre_marks.png` against `lockup_smoke.jpg` and `redbullring_elms.jpg` (many thin, sharp, overlapping arcs of different darkness).
- **Fix:** darkness from sliding power (load times slip speed); width from the contact patch (narrower under lock-up, wider and feathered on the loaded outer edge in a slide); ABS marks as dashes at the ABS rate; no fade in Max, with rubber accumulating into a per-track mask. Draw marks into track-space textures (4.7's `DrawableTexture2D`, tiled along the lap at about 2 cm per texel) that the road shader reads, so rubber changes albedo, roughness and normal strength, never sorts wrongly and costs nothing per segment. Marks on curbs and paint are darker; dirt and grass trails come back onto the road.
- **Tier:** the physical darkness and width rules are Default. The persistent mask is Max (Default keeps the fading quads).
- **Cost:** a few 8K single-channel textures; under 0.5 ms.
- **Verify:** a scripted lock-up, slide and five-lap run; the line visibly darkens lap by lap.

### 15. Buildings and furniture up close

- **Problem:** the grandstand and pit building are convincing at 150 m but flat at 30 m: window glass has no reflection or interior, shutters and concrete repeat, the seats are a texture, and floodlights are emissive only, so nothing is lit by them at golden hour.
- **Evidence:** `logs/env/max_review/16_pit_building.png`, `logs/env/phase3/specials/floodlight_1.png`.
- **Fix:** glass with SSR and probe reflections and a dark interior card; a second detail texture on concrete; static `ReflectionProbe`s with box projection for the pit lane and grandstand; in Max, floodlights and garage interiors as `AreaLight3D` or spot lights with shadows inside 150 m.
- **Tier:** materials Default. Real lights and static probes Max.
- **Cost:** 1-3 ms at golden hour with shadowed lights.
- **Verify:** `start_gantry`, `overhead_pits`, `floodlight_1`.

### 16. Depth, haze and exposure

- **Problem:** aerial perspective is weak (the far hill has the same contrast as the near one), fog colour is a constant, glow uses the Soft Light blend, and the image is SDR only.
- **Evidence:** `logs/env/max_review/01_bare_hills.png`; `preview/golden_maxvol_start_chase.png` shows how much depth haze adds, although too strongly.
- **Fix:** fog colour taken from the sky photograph's horizon per preset; slightly higher density with height falloff; glow blend changed to Screen with levels 1-6 (Soft Light is one of the features the engine documents as incompatible with HDR output); HDR output in Max on displays that support it (`display/window/hdr/request_hdr_output`, `use_hdr_2d`), which lets sun glints, brake lights and the sky exceed paper white on the MacBook's XDR panel; AgX stays.
- **Tier:** fog and glow changes Default. HDR output Max.
- **Cost:** none measurable.
- **Verify:** side by side on the XDR display; check the HUD brightness under HDR.

### 17. Frame pacing and pan stability

- **Problem:** not measured in this review. With temporal anti-aliasing and motion blur, any mismatch between the camera's and the car's interpolation shows up as doubled edges in fast pans, and Max will run below the display rate on this Mac.
- **Fix:** keep camera and car on the same interpolated transform each frame; in Max cap the frame rate to an integer divisor of the display rate (120, 60, 40, 30) and keep V-Sync on; warm up shader pipelines at load so first sight of smoke or gravel does not hitch.
- **Tier:** all tiers.
- **Verify:** the frame-time log of `race_fps.gd` (99th percentile within 1.5 times the median) and a frame-stepped pan recording.

## 2. Technique notes that apply across gaps

- **SDFGI at speed:** cascades recentre as the camera moves. At 70 m/s the smallest cascade scrolls constantly, which can pop or lag. Test first; if it does, raise `sdfgi_min_cell_size` to 0.4 and rely on SSAO and SSIL for fine contact, or use a load-time VoxelGI for the pit straight.
- **What contributes to SDFGI:** check that the furniture MultiMeshes and the runtime-built road and terrain meshes are included (static GI mode); cars, flags and particles must be dynamic.
- **Reflection priority on the car:** car probe first, SSR on top, SDFGI and sky as the fallback. Other cars appear only in the probe and SSR.
- **Tier switching:** atlas sizes, SSAO/SSIL quality, scaling mode and glow can change at runtime through `RenderingServer`; SDFGI cascade count, probe creation, grass density and texture set should apply on the next track load.
- **Texture streaming:** the engine has none, so Max texture sets load fully. Budget about 3-4 GB of video memory for Max; check before adding 8K sets.

## 3. Max tier settings

Keys in `code` are `Graphics.DEFAULT` keys that existed when this was written; "new" marks keys to add. The Default column is today's value.

### Anti-aliasing, scaling and filtering

| Setting | Default today | Max |
| --- | --- | --- |
| `aa` | `smaa` | `metalfx` on Apple, `fsr2` elsewhere; screenshot mode `smaa` with supersampling |
| `scale` | 1.0 | 1.0 (screenshot mode 1.5) |
| FSR sharpness (new) | n/a | 0.2 |
| Texture mipmap bias (new) | 0.0 | -0.5 with temporal modes, 0.0 otherwise |
| `aniso` | 16x (project setting index 4; confirm) | 16x, and every `_nh` and furniture sampler marked anisotropic |
| Debanding (new) | sky shader only | viewport `use_debanding` on |
| Screen-space roughness limiter | engine default (on, 0.25, 0.18) | on |
| MSAA | off | off (8x only in the non-temporal fallback) |

### Sun shadows

| Setting | Default today | Max |
| --- | --- | --- |
| `shadow_atlas` | 4096 | 16384 (8192 below 12 GB video memory) |
| 16-bit atlas | on | on |
| `shadow_splits` | 4 | 4 |
| Split positions (new) | 0.06 / 0.18 / 0.45 | 0.04 / 0.12 / 0.35 |
| `shadow_blend_splits` | on | on |
| `shadow_distance` | 260 m | 400 m |
| `shadow_soft_quality` | 2 (Soft Low) | 5 (Soft Ultra) |
| `shadow_sun_size` | preset value (0.53° sunny, 0.8° golden) | preset value |
| `shadow_blur` | 1.0 | 1.0 |
| Bias, normal bias (new) | engine defaults | retune for 16K (start at 0.03 and 1.0) |
| Furniture shadow casting (new) | detail level 0, some level 1 | all levels |
| Grass and tree shadows (new) | none | first two splits |
| Positional shadow atlas (new) | 4096 default | 8192, Soft Ultra (for floodlights and garages) |

### Ambient occlusion and indirect light

| Setting | Default today | Max |
| --- | --- | --- |
| `ssao` | on | on |
| `ssao_quality` | 2 (Medium) | 4 (Ultra) |
| `ssao_half` | on | off |
| `ssao_blur` | 2 | 2 |
| SSAO radius, detail, horizon | 1.2, 0.6, 0.06 | 1.2, 0.6, 0.06 |
| `ssil` | off | on, Ultra, full resolution, 4 blur passes, radius 5, intensity 1.0 |
| SDFGI (new) | off | on |
| SDFGI cascades, min cell | n/a | 6, 0.2 m |
| SDFGI occlusion, sky light | n/a | on, on |
| SDFGI Y scale | n/a | 75% |
| SDFGI bounce feedback, energy | n/a | 0.5, 1.0 |
| SDFGI probe rays | n/a | 96 |
| SDFGI converge, light update | n/a | 30 frames, 1 frame |
| GI half resolution | n/a | off |
| Car GI mode (new) | static (engine default) | dynamic |
| Ray tracing `rt` | off | off (enabled in Ultra RT and Path) |

### Reflections

| Setting | Default today | Max |
| --- | --- | --- |
| `sky_radiance` | 1024 | 2048 |
| Sky process mode | Quality | Quality |
| Sky GGX samples, roughness layers | 32, 8 | 64, 8 |
| `ssr` | off | on |
| SSR max steps, fade in, fade out, depth tolerance | n/a | 256, 0.15, 2.0, 0.2 |
| SSR half size | n/a | off |
| Car reflection probe (new) | none | on, updates every frame, 30 m, shadows on |
| Static probes (new) | none | pit lane and grandstand, box projection, update once |
| Reflection atlas size, count | 256, 64 | 512, 64 |
| Specular occlusion | on | on |

### Atmosphere, exposure and post

| Setting | Default today | Max |
| --- | --- | --- |
| Tonemapper | AgX | AgX |
| Exposure, white | per preset | per preset; auto exposure plus or minus 1 stop in cockpit views |
| `fog` | exponential, aerial 1.0 | same, colour from the sky horizon |
| Volumetric fog (new) | off | on at golden hour (density 0.0015, anisotropy 0.7, length 800 m), off or 0.0005 when sunny |
| Volumetric volume size, depth, filter | n/a | 192, 128, on |
| `glow` | on, Soft Light, bloom 0.02 | on, Screen, levels 1-6, bloom 0.02 |
| `glow_bicubic` | on | on |
| HDR output (new) | off | on where the display supports it |
| Motion blur (new) | none | on, 180° shutter, player car excluded in chase views |
| Depth of field (new) | none | photo and replay cameras only: circle bokeh, High quality, jitter on |
| Heat haze (new) | none | on in the sunny preset |

### Geometry, detail levels and textures

| Setting | Default today | Max |
| --- | --- | --- |
| Mesh LOD threshold | 1 px | 0 (no automatic simplification) |
| Furniture ranges | barriers 70/180/700 m, boards 55/140/420 m, props 90/260/1600 m, buildings 180/520/4000 m | first two ranges of each class multiplied by 3 |
| Car part ranges | interior 45 m, discs and calipers 70 m, underbody 120 m | 150 m, 200 m, 300 m |
| Road detail fade | 22-34 m | 120-180 m |
| Terrain detail fade | 25-40 m | 120-180 m |
| Parallax on gravel (new) | none | on within 20 m, 8-32 layers |
| Grass blades (new) | none | to 150 m, about 4 times Default density |
| Trees (new) | none | full density, impostors beyond 400 m, shadows on |
| Surface textures | 4K asphalt, 2K others | 4K all (8K asphalt optional) |
| Furniture textures | 4K barrier and building atlases | 4K, plus a tiling detail layer |
| Sky | 16K and 20K | same |
| Tyre marks | 16384 fading quads, 90 s | persistent track-space mask |
| Particles (new) | none | smoke, dust, gravel, grass; six-way lit; about 4000 live |
| Mirrors (new) | none | two views, 512 px, every frame |

## 4. Asset upgrades needed

| Asset | Why | Source |
| --- | --- | --- |
| Trees (3-4 species, 3 detail levels plus impostor), bushes, hedges | Gap 1 | Poly Haven CC0 models, or modelled in Blender |
| Distant terrain ring and a backdrop tree line | Gap 1 | Generated in `sim` |
| Cloud shadow mask (tiling, 2K) | Gap 1 | Generated |
| Golden-hour sky with a clear low sun | Gap 5 | Poly Haven CC0, through `tools/env/build_env_assets.sh` |
| Tyre textures (sidewall and tread normal, roughness), 4K | Gap 3 | Authored in Blender |
| Brake disc normal and anisotropy flow map | Gap 3 | Authored |
| Blurred wheel and disc textures at three speeds | Gap 10 | Rendered from the car's Blender file |
| Smoke, dust and spray flipbooks with six-way lighting, 8x8 frames | Gap 10 | Simulated and rendered in Blender |
| Gravel stone and grass-clipping meshes | Gap 10 | Modelled |
| Grass blade mesh set and density maps | Gap 6 | Modelled; masks from the terrain shader rules |
| 4K lawn, meadow, gravel, turf, rock, dirt sets | Section 3 | Already downloaded as sources; repack at 4K |
| Curb profile mesh and tyre-path wear masks | Gap 7 | Generated in `track_surfaces.gd` |
| Cockpit mesh repair and leather, Alcantara, carbon materials | Gap 11 | Car Blender file |
| Glass frit and windscreen dirt masks | Gaps 11, 12 | Authored |
| Paint flake and orange-peel normals, carbon weave | Gap 13 | Authored or CC0 |
| Concrete and metal detail textures, building interior cards | Gap 15 | ambientCG CC0 |

Every downloaded item goes in CREDITS.md, and high-resolution versions stay out of git with a light fallback, as today.

## 5. Implementation order

Ordered so that each step is visible on its own and the cheap Default wins land first.

1. **Tier plumbing.** A `Graphics.MAX` dictionary beside `DEFAULT`, selectable in the tuning panel and by `GFX_TIER=max`, plus the new keys from section 3. Reference shots rendered per tier into `logs/env/max/`.
2. **Settings-only Max.** Shadow atlas, soft quality, splits and distance; SSAO Ultra at full resolution; SSIL; SSR; sky radiance 2048; glow to Screen; anisotropic `_nh` samplers; detail fade distances; detail-level ranges. No new assets. Check against the preview frames.
3. **Anti-aliasing.** MetalFX and FSR 2 at scale 1.0 with the pan and fence ghosting tests; decide the fence's alpha mode under temporal modes.
4. **Car grounding.** Car GI mode, SDFGI with the speed test, the car reflection probe, contact blobs.
5. **Car materials.** Tyres, discs, glass, paint and carbon; brake glow.
6. **Surface fixes.** Curb geometry and wear, run-off paint, edge-line wear, asphalt variation and line gloss, gravel parallax.
7. **Golden hour.** New sky, exposure, volumetric fog, floodlights as real lights.
8. **Tyre marks.** Physical darkness and width, then the persistent mask.
9. **Effects.** Smoke and dust first, then gravel and grass spray, then heat haze.
10. **Motion blur and wheel blur.**
11. **Grass blades.**
12. **Scenery (plan phase 4).** Trees, distant terrain, cloud shadows. Largest job; it can run in parallel from step 2 because it is mostly assets and placement.
13. **Cockpit.** Mesh repair, materials, mirrors, auto exposure.
14. **HDR output** and the screenshot mode (supersampling, depth of field).
15. **Measure.** `race_fps.gd` at Max in both presets and both views; record the result in ENVIRONMENT_PLAN.md and set the frame cap.

Steps 5, 6, 8 and the low-count part of 9 improve Default as well and should be measured against the 100 fps policy when they land.
