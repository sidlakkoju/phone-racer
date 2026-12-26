//! Loose and flooded ground beyond the circuit: what a wheel stands on (`Footing`), how a
//! tyre works in sand, and what water does to a car.
//!
//! Dry sand gives way before it grips, so the tyre needs several times the slip to reach a
//! lower peak, sinks, and pushes a bank of sand along. Moving fast it rides nearer the top.
//! A spinning tyre digs itself in, and rolling on to fresh sand lifts it out again. Sand the
//! waves have wetted is packed and carries a tyre almost like a grass verge.

use crate::frontier::WATER;
use crate::tuning::{lerp, smoothstep as ss};

/// Of a dry tyre's grip on tarmac, like the numbers in track.rs. Grass is 0.62.
pub const DRY_SAND_GRIP: f64 = 0.44;
pub const DAMP_SAND_GRIP: f64 = 0.66;
pub const SHINGLE_GRIP: f64 = 0.50;
/// How much more slip a tyre needs in dry sand and on shingle to grip its best.
const DRY_SAND_GIVE: f64 = 2.6;
const DAMP_SAND_GIVE: f64 = 1.25;
const SHINGLE_GIVE: f64 = 1.6;
/// How far a loaded tyre sinks (m), standing and planing along, and how deep it can dig.
const SINK: f64 = 0.036;
const SINK_FAST: f64 = 0.018;
const SINK_DAMP: f64 = 0.006;
const DIG_MOST: f64 = 0.075;
/// Metres dug per metre of wheelspin, and the distance it takes to climb out of the hole.
const DIG: f64 = 0.004;
const DIG_CLIMB: f64 = 1.5;
/// Drag as a share of the wheel's load: rolling on any sand, per metre sunk, and at 30 m/s.
const ROLL_SAND: f64 = 0.02;
const ROLL_SINK: f64 = 1.3;
const ROLL_FAST: f64 = 0.17;
const ROLL_SHINGLE: f64 = 0.06;

/// What one point of the ground is made of. Shares run from 0 to 1.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Footing {
    pub sand: f64,
    pub shingle: f64,
    /// 0 for dry sand, 1 where the waves keep it packed.
    pub damp: f64,
    /// Rough open country, where a car's skirts can't seal against the ground.
    pub rough: f64,
}

impl Footing {
    pub const NONE: Footing = Footing { sand: 0.0, shingle: 0.0, damp: 0.0, rough: 0.0 };

    /// The share that is loose, dry sand.
    pub fn loose(&self) -> f64 {
        self.sand * (1.0 - self.damp)
    }

    /// Grip here, where the plain ground would give `grip`.
    pub fn grip(&self, grip: f64) -> f64 {
        let sand = lerp(DRY_SAND_GRIP, DAMP_SAND_GRIP, self.damp);
        lerp(lerp(grip, SHINGLE_GRIP.min(grip), self.shingle), sand, self.sand)
    }

    /// How many times the slip a tyre needs for its best grip.
    pub fn give(&self) -> f64 {
        let sand = lerp(DRY_SAND_GIVE, DAMP_SAND_GIVE, self.damp);
        1.0 + (SHINGLE_GIVE - 1.0) * self.shingle + (sand - 1.0) * self.sand
    }

    /// How far a wheel at `speed` sinks, on top of what it has dug.
    pub fn sink(&self, speed: f64) -> f64 {
        self.sand * lerp(lerp(SINK, SINK_FAST, ss(3.0, 18.0, speed)), SINK_DAMP, self.damp)
    }

    /// Drag on a wheel `sunk` this deep, `dug` of it by its own spinning, as a share of its
    /// load. The sand a spinning wheel throws back pays for half of the hole.
    pub fn drag(&self, sunk: f64, dug: f64, speed: f64) -> f64 {
        let sunk = (sunk - 0.5 * dug).max(0.0);
        self.sand * (ROLL_SAND + ROLL_SINK * sunk + ROLL_FAST * (speed / 30.0).min(2.0) * (1.0 - 0.8 * self.damp)) + ROLL_SHINGLE * self.shingle
    }

    /// The hole under a wheel after `delta`: `spin` is how fast its tread slides backward
    /// or forward over the sand, `speed` how fast it leaves the hole behind.
    pub fn dig(&self, dug: f64, spin: f64, speed: f64, delta: f64) -> f64 {
        let spin = (spin.abs() - 0.7).max(0.0).min(25.0);
        let deeper = dug + DIG * self.loose() * spin * delta;
        (deeper - deeper * (speed * delta / DIG_CLIMB).min(1.0)).clamp(0.0, DIG_MOST * self.loose())
    }
}

/// Water in kilograms per cubic metre.
const DENSITY: f64 = 1000.0;
/// Forces grow with the square of the speed up to here (m/s), then in step with it: fast
/// water leaves the body in a sheet.
const SHEET: f64 = 12.0;
/// The body as `ROWS` by 2 floats, whose undersides are this far off the ground (m).
pub const ROWS: usize = 4;
pub const CLEARANCE: f64 = 0.13;
/// Metres of water over the floor that carry the car, empty, and the height of the cabin.
const DRAUGHT: f64 = 0.52;
const CABIN: f64 = 1.05;
/// Drag of the body's front, side and flat floor.
const DRAG_FRONT: f64 = 0.4;
const DRAG_SIDE: f64 = 0.95;
const DRAG_FLOOR: f64 = 1.2;
const DRAG_WHEEL: f64 = 0.24;
/// Newtons per metre a second and square metre at a crawl, so a floating car settles.
const STILL: f64 = 260.0;
/// Hitting water is hard, but never harder than this (m/s²).
pub const MOST_DRAG: f64 = 38.0;
/// Seconds for the cabin to fill, and how much of its lift that takes.
const FILLS_IN: f64 = 9.0;
const FILLED: f64 = 0.62;
/// A tyre works on a slippery bed under water, and lifts off it at speed.
const BED_GRIP: f64 = 0.5;

/// The water's height with its small waves, higher on the sea.
pub fn surface(x: f64, z: f64, time: f64) -> f64 {
    let sea = 1.0 - ss(-650.0, -500.0, z);
    let swell = (0.21 * x + 0.13 * z + 1.1 * time).sin() + 0.6 * (0.17 * z - 0.29 * x + 1.7 * time).sin();
    WATER + lerp(0.018, 0.055, sea) * swell
}

/// Grip left in water `depth` metres deep at `speed`.
pub fn wade_grip(depth: f64, speed: f64) -> f64 {
    let bed = 1.0 - (1.0 - BED_GRIP) * ss(0.02, 0.45, depth);
    // Too fast for the tread to clear the water, so it skims.
    bed * (1.0 - 0.3 * ss(9.0, 26.0, speed) * ss(0.02, 0.12, depth))
}

/// Share of the engine's pull that reaches the ground: a flooded car chokes or cuts out.
pub fn wade_power(depth: f64) -> f64 {
    1.0 - 0.75 * ss(0.55, 0.95, depth)
}

/// Speed as drag feels it: squared, then in step.
fn pressed(v: f64) -> f64 {
    v * v.abs().min(SHEET)
}

/// Drag (N) on a wheel `width` wide, `depth` deep in the water and moving at `speed`.
pub fn wheel_drag(width: f64, depth: f64, speed: f64) -> f64 {
    0.5 * DENSITY * DRAG_WHEEL * width * depth.clamp(0.0, 0.6) * pressed(speed)
}

/// One float of the hull: `under` is how much of its height is wet, `area` its floor and
/// `front` and `side` its widths. Returns lift (N, straight up) for a car of `weight`
/// newtons and the drag against `v` = (along, across, up).
pub fn float(under: f64, area: f64, front: f64, side: f64, weight: f64, filled: f64, v: (f64, f64, f64)) -> (f64, [f64; 3]) {
    let wet = under.clamp(0.0, CABIN);
    let share = 1.0 / (ROWS * 2) as f64;
    let lift = weight * share * wet / DRAUGHT * (1.0 - FILLED * filled);
    let still = STILL * area * (wet / DRAUGHT).min(1.0);
    let along = 0.5 * DENSITY * DRAG_FRONT * front * wet * pressed(v.0) + 0.1 * still * v.0;
    let across = 0.5 * DENSITY * DRAG_SIDE * side * wet * pressed(v.1) + 0.2 * still * v.1;
    // The floor slaps the water on the way down. On the way up it only drags.
    let slap = if v.2 < 0.0 { 1.0 } else { 0.4 };
    let up = (0.5 * DENSITY * DRAG_FLOOR * slap * pressed(v.2) + 0.8 * STILL * v.2) * area * (wet / 0.15).min(1.0);
    (lift, [-along, -across, -up])
}

/// How full the cabin is after `delta`, with the water `under` metres up its sides.
pub fn fill(filled: f64, under: f64, delta: f64) -> f64 {
    if under > 0.3 {
        (filled + delta / FILLS_IN * ss(0.3, 0.6, under)).min(1.0)
    } else {
        (filled - delta / 3.0).max(0.0)
    }
}
