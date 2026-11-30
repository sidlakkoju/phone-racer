# Tuning AI racers for a track

Adding a track should not need anyone, human or LLM, to hand-tune the AI. Almost everything about the AI is track-agnostic: the planner, the controller, the racing rules and the skill model. What a track needs is a racing line, how hard to push in each corner, and a calibration of the skill levels. `tools/tune_track.sh` produces all three automatically.

## Pipeline

```bash
tools/tune_track.sh
```

1. **Racing line seed** (`tests/ai_line_build.gd`, about 20 s). A minimum-curvature line: the track's lateral offsets are smoothed at several scales (48 down to 2 samples) with a fourth-order energy, clamped to the usable width, then refined against a quasi-static lap-time model. Cached in `game/ai/racing_line.tres`.
2. **Evolution, conservative margins** (`tests/ai_tune.gd`, 4 islands × 40 generations, about 20 min). The cross-entropy method over a genome of:
   - racing-line offsets at 28–40 knots (a periodic spline added to the seed line);
   - a speed multiplier and a braking multiplier per corner;
   - global grip and braking use, steering bandwidth, yaw-rate gain, rear-slip tolerance, front slip-angle window, and how much grip to trust at the track edge.

   Each generation spawns the whole population as ghost cars, identical AI cars that cannot touch each other, driving a flying lap on the same track at the same time. Fitness is lap time plus penalties for grass, spins and resets. The best 4 of 12 set the next generation's mean and spread. Evaluation is the real game: the same physics, controller and planner the player races against.
3. **Evolution, full legal width.** The same process from the best result, with the line allowed onto the whole road and the kerbs (wheels inside the kerb's outer edge).
4. **Level calibration** (`MODE=levels`). The tuned car drives laps at a sweep of grip factors (0.72 to 1.0). The level factors are interpolated so that Rookie, Amateur, Pro, Expert and Alien sit 15%, 10%, 6%, 3% and 0% off the AI-optimal lap. They are stored with each level's reference lap, which the game uses to suggest a level from your own laps.
5. **Install.** The result is `game/ai/track_tune.tres`, which the race director loads automatically when its signature matches the track.

The best lap the evolution finds is the track's **AI-optimal lap**: the benchmark the levels are calibrated against, rather than any one person's laps.

## Why not an LLM in the loop?

An LLM was useful for building the AI and for diagnosing new kinds of failure, such as a track geometry fold, a planner bug or an unstable control loop. Routine per-track tuning, though, is a black-box optimisation of a few dozen numbers against a measurable objective. Evolution does that better, faster and repeatably. Keep the LLM, or a reviewer agent, for reviewing behaviour and for new failure modes, not for tuning.

## Why the cross-entropy method?

It is gradient-free, tolerant of noisy and discontinuous objectives (a spin is a cliff), simple to implement in the engine, and parallel by nature: one generation is one shared lap of ghost cars. CMA-ES would converge faster in high dimensions and is the natural upgrade. Reinforcement learning is worth trying only as a residual on top of the controller, for example learned corrections to steering and throttle at the limit, once the classic stack plateaus. Training a racer from scratch would cost far more compute and lose the interpretable racecraft rules.

## Results on the current track

The pipeline's robust stage found an Alien setup lapping 59.4–59.6 s (30 verified laps, no spins or off-tracks); in races the fastest car is held to 99% of that limit (about 59.6–59.8 s) so it survives traffic. Calibrated reference laps: Rookie 68.9, Amateur 65.9, Pro 63.5, Expert 61.7, Alien 59.9 s.

## Validation

After tuning, run a race batch (25 races across levels and seeds) and check: contacts per race, spins, off-tracks, lasting overtakes after lap 1, the grid/finish and pace/finish correlations, steering reversals, and battle time. `tests/ai_test.gd` prints all of these. On the current track the last batch (8 cars, 4 laps) averaged 1.4 contacts, 0.3 spins, 10 overtakes (3.3 lasting passes after lap 1) and 45% of the time within a second of the car ahead.

## Geometry check

Before tuning, check that no corner is tighter than the road's half-width. The original final hairpin had a 6.7 m centre-line radius on a 13 m road, so its inside folded over itself and gave a hidden shortcut. Corners should keep a centre-line radius above about 10 m on this road width.
