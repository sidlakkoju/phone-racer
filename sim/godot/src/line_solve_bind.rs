use crate::{read_tuning, NativeTrack};
use godot::classes::Resource;
use godot::prelude::*;
use racer_core::limits::CarLimits;
use racer_core::line::{LineSolve, RacingLine};
use std::sync::Arc;
use std::time::Instant;

/// Solves a track's racing line a few milliseconds at a time (`racer_core::line::LineSolve`).
/// The web build has no threads and solves a new drawn track's line with this, a frame's
/// worth of `step` at a time, in place of the GDScript solve in racing_line.gd.
#[derive(GodotClass)]
#[class(base=RefCounted, init)]
pub struct NativeLineSolver {
    job: Option<(RacingLine, LineSolve)>,
}

#[godot_api]
impl NativeLineSolver {
    /// Starts solving `track` for a car with `tuning` (a CarTuning), keeping `edge_margin`
    /// from the track edge and reaching `curb_reach` onto the curbs. False without a track.
    #[func]
    fn start(&mut self, track: Gd<NativeTrack>, tuning: Gd<Resource>, edge_margin: f64, curb_reach: f64) -> bool {
        let Some(tr) = track.bind().track.clone() else {
            self.job = None;
            return false;
        };
        let limits = Arc::new(CarLimits::new(&read_tuning(&tuning)));
        let mut line = RacingLine::new(tr, limits);
        line.set_margins(edge_margin, curb_reach);
        let solve = LineSolve::new(&line);
        self.job = Some((line, solve));
        true
    }

    /// Works for about `budget_ms` (at least one step); true once the line is solved.
    #[func]
    fn step(&mut self, budget_ms: f64) -> bool {
        let Some((line, solve)) = self.job.as_mut() else {
            return true;
        };
        let start = Instant::now();
        loop {
            if solve.step(line) {
                return true;
            }
            if start.elapsed().as_secs_f64() * 1e3 >= budget_ms {
                return false;
            }
        }
    }

    /// 0..1 through the solve.
    #[func]
    fn progress(&self) -> f64 {
        self.job.as_ref().map_or(1.0, |(_, s)| s.progress())
    }

    /// The line's offsets from the centre line, one per track point: the solution once
    /// `step` has returned true.
    #[func]
    fn offsets(&self) -> PackedFloat32Array {
        let Some((_, s)) = self.job.as_ref() else {
            return PackedFloat32Array::new();
        };
        PackedFloat32Array::from(s.d.iter().map(|&v| v as f32).collect::<Vec<f32>>().as_slice())
    }
}
