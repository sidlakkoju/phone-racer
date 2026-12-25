# Tuning AI racers for a track

Adding a track should not need anyone, human or LLM, to hand-tune the AI. Almost everything about the AI is track-agnostic: the planner, the controller, the racing rules and the skill model. What a track needs is a racing line, how hard to push in each corner, and a calibration of the skill levels. `tools/tune_track.sh` produces all three automatically.

## Pipeline

```bash
tools/tune_track.sh
```

The pipeline is native Rust (`sim/tune`, binary `racer_tune`) built on the same simulation core the game runs (`sim/core`), and it tunes for one car's factory tuning, `game/cars/$CAR/factory_tuning.tres` (`CAR` defaults to `gt3rs`; retune after changing the car, for example its tyre grip): the car model, racing line, planner, controller and race rules. Each candidate is driven as a solo ghost lap in its own simulation, so a whole generation is evaluated in parallel on every core. On an M1 Max the full pipeline takes about 70 seconds; the GDScript tuner it replaced took 1.5–2 hours.

1. **Racing line seed.** A minimum-curvature line: the track's lateral offsets are smoothed at several scales (48 down to 2 samples) with a fourth-order energy, clamped to the usable width, then refined against a quasi-static lap-time model. Cached in `game/ai/racing_line.tres`.
2. **Evolution, conservative margins** (stage s1, 4 islands × 16 × 40 generations). CMA-ES over a genome of:
   - racing-line offsets at 28–40 knots (a periodic spline added to the seed line, then lightly smoothed so the line never zig-zags from sample to sample);
   - a speed multiplier and a braking multiplier per corner;
   - global grip and braking use, steering bandwidth, yaw-rate gain, rear-slip tolerance, front slip-angle window, and how much grip to trust at the track edge.

   Fitness is lap time plus penalties for grass, spins and resets.
3. **Evolution, full legal width** (s2, s3). The same process from the previous best, with the line allowed onto the whole road and then the kerbs, and 40 line knots.
4. **Robust stage** (s4). Each candidate drives two laps on each of four seeds with a little pace noise, plus one lap each at Rookie-like and Pro-like grip (factors 0.75 and 0.88, `LEVEL_CHECKS`), plus a short 4-car race at Alien level (`TRAFFIC`). Fitness is the worst lap plus heavy penalties for grass, spins, resets and contacts at any of those, so the setup also works for the slower levels and in traffic, not just alone at the limit.
5. **Verification.** The winner drives 3 laps on 10 seeds; every lap must be clean.
6. **Level calibration.** The tuned car drives laps at a sweep of grip factors (0.72 to 1.0), and the level factors are interpolated so that Rookie, Amateur, Pro, Expert and Alien sit 15%, 10%, 6%, 3% and 0% off the AI-optimal lap.
7. **Install** (with `INSTALL=1`). `game/ai/$CAR/track_tune.tres` (the previous one is kept in `logs/tune/`). Each car has its own tune, so retuning one car never changes another car's AI.

`racer_tune` also has `stage`, `verify` and `levels` modes for running one step; settings come from environment variables (`OPT=cem|cma`, `POP`, `ISLANDS`, `GEN_SCALE`, `ROBUST_SEEDS`, `THREADS`, `SEED`). Runs are deterministic for a given seed.

The best lap the evolution finds is the track's **AI-optimal lap**: the benchmark the levels are calibrated against, rather than any one person's laps.

## One simulation core

The Rust core is a port of the GDScript game code, checked against Godot traces (`cargo test --release` in `sim/`): the car matches the GDScript/Jolt car to about 1e-5 m/s per tick and within millimetres over whole manoeuvres, and the racing line has the same shape, with speeds within 0.01% and the lap time within 0.001%. The game loads the same core as a GDExtension (`sim/godot`, installed to `game/bin` by `tools/build_native.sh`), so the tuner and the game drive the same car with the same AI. In the game Jolt still integrates the bodies and handles car-to-car contact; the tuner integrates the body itself and runs without contact, since ghost laps are solo.

## Adapting to the car's grip

AI cars always drive your car's tuning, so their physics match yours, and their speed plan is recomputed from your car at every race start. What a tune also contains (the line's exact shape, per-corner speed and braking, controller gains, level calibration) is specific to the grip it was tuned at. So each track has a grip table:

```bash
tools/tune_grip_table.sh
```

It tunes the AI at tyre grips 0.8, 1.0, 1.35, 1.55 and 1.7 (the slider's range; above about 1.7 the car rolls over in this track's compressions), starting each from the nearest existing tune (`game/ai/track_tune.tres`, at 1.15). Each grip gets a full-width pass and a robust pass with the level and traffic checks, then verification (a grip is only installed if every verification lap is clean) and level calibration, about 4 minutes per grip. The results go to `game/ai/grip/`. At race start, and whenever the grip slider settles outside a race, the game blends the two tunes nearest your grip (`TrackTune.load_for_grip`): the line, the gains, the corner settings where they line up, and the level calibration, so the levels stay calibrated against what the AI can do on your car.

### Tuning for any other car change

When you change anything else about the car (power, weight, brakes, suspension, or a grip between table values), the game tunes the AI for it in the background (`scripts/race/ai_tuner.gd`, the `NativeTuner` class in `sim/godot`). Once the car settings have been steady for 3 seconds it runs a shorter version of the pipeline on 6 threads at low priority: a line pass and a robust pass with the level and traffic checks, starting from the tune in use, then 6 verification seeds and level calibration (about 3 minutes; it pauses while you race). The result is used only if every verification lap is clean, and it is cached in `user://ai_tunes/` by track and car settings, so going back to a setting is instant. Until it finishes, races use the best tune available: a cached one, the grip-table blend, or the base tune. The HUD and the phone show its progress. It must not cost frame rate: `tests/fps_bench.gd` drives a lap fullscreen at the MacBook Pro's native resolution (3456×2168 rendered, vsync off) and measures before and during a background tune, including the moment the new tune is applied. On an M1 Max both average about 195 fps with 1% lows of about 172 fps, and the slowest frame during the tune was 125 fps; applying a tune is spread over two frames and costs about 2–3 ms each.

## Why not an LLM in the loop?

An LLM was useful for building the AI and for diagnosing new kinds of failure, such as a track geometry fold, a planner bug or an unstable control loop. Routine per-track tuning, though, is a black-box optimisation of a few dozen numbers against a measurable objective. Evolution does that better, faster and repeatably. Keep the LLM, or a reviewer agent, for reviewing behaviour and for new failure modes, not for tuning.

## Why CMA-ES?

Evolution is gradient-free, tolerant of noisy and discontinuous objectives (a spin is a cliff) and parallel by nature. The pipeline uses CMA-ES, which learns correlations between parameters (a later braking point needs a slower apex) and converges much faster than the cross-entropy method the GDScript tuner used; `OPT=cem` still selects the old method for comparison. Reinforcement learning is worth trying only as a residual on top of the controller, for example learned corrections to steering and throttle at the limit, once the classic stack plateaus. Training a racer from scratch would cost far more compute and lose the interpretable racecraft rules.

## Results on the current track

The installed tune is for the elevated track (see [TRACKS.md](TRACKS.md)) with the GT3-style aero (about 410 kg of downforce at 200 km/h, 45% front) at tyre grip 1.15: the pipeline at 3× generations with every safeguard (line smoothing, level checks, the 4-car traffic check), followed by a stricter robust stage (3 laps on 6 seeds). The Alien laps 55.2–55.5 s, 2.1 s faster than the same AI on the old low-downforce car, with 60 verification laps on 20 seeds clean (no spins, off-tracks or resets). Calibrated reference laps: Rookie 63.75, Amateur 60.98, Pro 58.76, Expert 57.10, Alien 55.43 s. After the GT3 RS got its real drivetrain (9,000 rpm flat-six, 7-speed PDK ratios, rear-axle steering) and Cup-tyre grip 1.30, the base tune was redone at grip 1.30 (`GEN_SCALE=3 ROBUST_SEEDS=6`): 30 verification laps clean, calibrated Rookie 61.97, Amateur 59.27, Pro 57.12, Expert 55.50, Alien 53.88 s. The grip table now covers 0.8, 1.0, 1.15, 1.55 and 1.7 (Alien 67.74, 60.81, 57.04, 49.04 and 47.67 s), every verification lap clean.

A 25-race Godot batch (5 levels × 5 seeds, 7 cars, 4 laps) against the same batch on the old car: at Alien, contacts fell from 3.2 to 1.4 per race and spins and resets from about 1 to 0, but overtakes fell at every level (Alien 7.8 to 1.6, Pro 9.2 to 4.6, Rookie 11.6 to 7.0), and Rookies went off track more (3.2 to 12.4 per race). Turning dirty air off barely changes the overtakes (Alien 2.4, Pro 4.4, Rookie 7.6), so it is the faster car and shorter braking zones, not the wake model, that make passing harder. At the same budget CMA-ES beat the cross-entropy method by about 2 s.

## Validation

After tuning, run a race batch (25 races across levels and seeds) and check: contacts per race, spins, off-tracks, lasting overtakes after lap 1, the grid/finish and pace/finish correlations, steering reversals, and battle time. `tests/race_batch.gd` prints all of these. On the current track the last batch (8 cars, 4 laps) averaged 1.4 contacts, 0.3 spins, 10 overtakes (3.3 lasting passes after lap 1) and 45% of the time within a second of the car ahead.

## Geometry check

Before tuning, check that no corner is tighter than the road's half-width. The original final hairpin had a 6.7 m centre-line radius on a 13 m road, so its inside folded over itself and gave a hidden shortcut. Corners should keep a centre-line radius above about 10 m on this road width.
