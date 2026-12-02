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
- **Presets:** two lighting presets selectable in the tuning panel: a sunny daytime afternoon (the default) and an evening golden hour.
- **Status (built):** Poly Haven Kloofendal 48d Partly Cloudy (16K) for the afternoon and Kloppenheim 06 (24K, kept at 20K) for golden hour. `sim/envbake` reads the HDR, finds the sun (direction, colour and its share of the light) and cuts the sky from the zenith to 10° below the horizon into tiles no wider than the 16384-pixel Metal limit, compressed to BC6H with mipmaps (`game/env/hd/sky/`, about 45 and 57 px per degree; 2048-wide fallbacks are committed). One sky shader (`scripts/world/sky.gdshader`) draws it and also feeds the 1024 radiance cubemap with the sun clamped out, so ambient light and reflections come from the same photograph while the directional light carries the sun. Presets are `SkyPreset` resources in `game/env/sky/` (`scripts/world/lighting.gd`). The landscape casts sun shadows through a coarse shadow-only copy drawn back-faces only, which matters most at golden hour.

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
