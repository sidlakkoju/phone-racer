# Tuning AI racers for a track

Adding a track should not need anyone, human or LLM, to hand-tune the AI. Almost everything about the AI is track-agnostic: the planner, the controller, the racing rules and the skill model. What a track needs is a racing line, how hard to push in each corner, and a calibration of the skill levels. `tools/tune_track.sh` produces all three automatically.

## Pipeline

```bash
tools/tune_track.sh
```

The pipeline is native Rust (`sim/tune`, binary `racer_tune`) built on the same simulation core the game runs (`sim/core`): the car model, racing line, planner, controller and race rules. Each candidate is driven as a solo ghost lap in its own simulation, so a whole generation is evaluated in parallel on every core. On an M1 Max the full pipeline takes about 70 seconds; the GDScript tuner it replaced took 1.5–2 hours.

1. **Racing line seed.** A minimum-curvature line: the track's lateral offsets are smoothed at several scales (48 down to 2 samples) with a fourth-order energy, clamped to the usable width, then refined against a quasi-static lap-time model. Cached in `game/ai/racing_line.tres`.
2. **Evolution, conservative margins** (stage s1, 4 islands × 16 × 40 generations). CMA-ES over a genome of:
   - racing-line offsets at 28–40 knots (a periodic spline added to the seed line);
   - a speed multiplier and a braking multiplier per corner;
   - global grip and braking use, steering bandwidth, yaw-rate gain, rear-slip tolerance, front slip-angle window, and how much grip to trust at the track edge.

   Fitness is lap time plus penalties for grass, spins and resets.
3. **Evolution, full legal width** (s2, s3). The same process from the previous best, with the line allowed onto the whole road and then the kerbs, and 40 line knots.
4. **Robust stage** (s4). Each candidate drives two laps on each of four seeds with a little pace noise; fitness is the worst lap plus a heavy grass penalty.
5. **Verification.** The winner drives 3 laps on 10 seeds; every lap must be clean.
6. **Level calibration.** The tuned car drives laps at a sweep of grip factors (0.72 to 1.0), and the level factors are interpolated so that Rookie, Amateur, Pro, Expert and Alien sit 15%, 10%, 6%, 3% and 0% off the AI-optimal lap.
7. **Install.** `game/ai/track_tune.tres` (the previous one is kept in `logs/tune/`).

`racer_tune` also has `stage`, `verify` and `levels` modes for running one step; settings come from environment variables (`OPT=cem|cma`, `POP`, `ISLANDS`, `GEN_SCALE`, `ROBUST_SEEDS`, `THREADS`, `SEED`). Runs are deterministic for a given seed.

The best lap the evolution finds is the track's **AI-optimal lap**: the benchmark the levels are calibrated against, rather than any one person's laps.

## One simulation core

The Rust core is a port of the GDScript game code, checked against Godot traces (`cargo test --release` in `sim/`): the car matches the GDScript/Jolt car to about 1e-5 m/s per tick and within millimetres over whole manoeuvres, and the racing line is bit-exact. The game loads the same core as a GDExtension (`sim/godot`, installed to `game/bin` by `tools/build_native.sh`), so the tuner and the game drive the same car with the same AI. In the game Jolt still integrates the bodies and handles car-to-car contact; the tuner integrates the body itself and runs without contact, since ghost laps are solo.

## Why not an LLM in the loop?

An LLM was useful for building the AI and for diagnosing new kinds of failure, such as a track geometry fold, a planner bug or an unstable control loop. Routine per-track tuning, though, is a black-box optimisation of a few dozen numbers against a measurable objective. Evolution does that better, faster and repeatably. Keep the LLM, or a reviewer agent, for reviewing behaviour and for new failure modes, not for tuning.

## Why CMA-ES?

Evolution is gradient-free, tolerant of noisy and discontinuous objectives (a spin is a cliff) and parallel by nature. The pipeline uses CMA-ES, which learns correlations between parameters (a later braking point needs a slower apex) and converges much faster than the cross-entropy method the GDScript tuner used; `OPT=cem` still selects the old method for comparison. Reinforcement learning is worth trying only as a residual on top of the controller, for example learned corrections to steering and throttle at the limit, once the classic stack plateaus. Training a racer from scratch would cost far more compute and lose the interpretable racecraft rules.

## Results on the current track

The installed tune comes from the native pipeline at 3× generations (`GEN_SCALE=3`, about 4 minutes): the Alien laps 57.1–57.5 s in Godot with no spins or off-tracks, against 58.0–58.3 s at 1× generations and 59.4–59.6 s from the old GDScript tuner. At the same budget CMA-ES beat the cross-entropy method by about 2 s (58.08 s against 60.14 s mean). A 25-race Godot batch with this tune averaged 0.5 contacts, 0.04 spins, 8.2 overtakes (3.5 lasting passes after lap 1) and 53% of the time within a second of the car ahead. In races the fastest car is held to 99% of the limit so it survives traffic. Calibrated reference laps: Rookie 66.11, Amateur 63.23, Pro 60.93, Expert 59.21, Alien 57.48 s.

## Validation

After tuning, run a race batch (25 races across levels and seeds) and check: contacts per race, spins, off-tracks, lasting overtakes after lap 1, the grid/finish and pace/finish correlations, steering reversals, and battle time. `tests/ai_test.gd` prints all of these. On the current track the last batch (8 cars, 4 laps) averaged 1.4 contacts, 0.3 spins, 10 overtakes (3.3 lasting passes after lap 1) and 45% of the time within a second of the car ahead.

## Geometry check

Before tuning, check that no corner is tighter than the road's half-width. The original final hairpin had a 6.7 m centre-line radius on a 13 m road, so its inside folded over itself and gave a hidden shortcut. Corners should keep a centre-line radius above about 10 m on this road width.
