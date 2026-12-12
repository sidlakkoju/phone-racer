//! 992 GT3 RS track aero. The same actuator runs in the race, the standalone
//! tuner and the showroom. See docs/cars/GT3RS_AERO.md for calibration.
use crate::tuning::{move_toward, CarTuning, AERO_KGF};

const DRS_SPEED: f64 = 100.0 / 3.6;
pub(crate) const RETRACT_SPEED: f64 = 60.0 / 3.6;
const DRS_RPM: f64 = 5500.0;
// The intermediate position is 19 degrees into the rig's 34-degree stroke.
const HIGH: f64 = 19.0 / 34.0;
const TRAVEL: f64 = 0.3;
pub(crate) const LOW_LOAD: f64 = 306.0 / 860.0;
const MAX_LOAD: f64 = 860.0 / 409.0;

// NativeCar exchanges these indices with CarActuators.CONTROLS["aero"].
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[repr(u8)]
pub enum AeroMode {
    #[default]
    Auto = 0,
    High = 1,
    Low = 2,
    Brake = 3,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct AeroInputs {
    pub speed: f64,
    pub rpm: f64,
    pub throttle: f64,
    pub brake: f64,
    pub steer: f64,
    pub lateral_g: f64,
}

#[derive(Clone, Copy, Debug)]
pub struct Gt3Aero {
    pub mode: AeroMode,
    stroke: f64,
    at_speed: bool,
}

impl Default for Gt3Aero {
    fn default() -> Self {
        Self { mode: AeroMode::Low, stroke: 0.0, at_speed: false }
    }
}

impl Gt3Aero {
    pub fn advance(&mut self, dt: f64, setting: AeroMode, inputs: AeroInputs) {
        let AeroInputs { speed, rpm, throttle, brake, steer, lateral_g } = inputs;
        if speed > 80.0 / 3.6 || (brake > 0.5 && speed > RETRACT_SPEED) {
            self.at_speed = true;
        } else if speed < RETRACT_SPEED {
            self.at_speed = false;
        }
        let drs = speed > DRS_SPEED && rpm > DRS_RPM && throttle > 0.95 && brake <= 0.0 && lateral_g < 0.9 && steer.abs() < 0.1;
        self.mode = if setting != AeroMode::Auto {
            setting
        } else if speed > DRS_SPEED && brake > 0.65 {
            AeroMode::Brake
        } else if !self.at_speed || drs {
            AeroMode::Low
        } else {
            AeroMode::High
        };
        let target = match self.mode {
            AeroMode::Low => 0.0,
            AeroMode::High => HIGH,
            AeroMode::Brake => 1.0,
            AeroMode::Auto => unreachable!(),
        };
        self.stroke = move_toward(self.stroke, target, dt / TRAVEL);
    }

    /// Steady-state loads for the line planner, before ride and wake corrections.
    pub fn straight(speed: f64, rpm: f64) -> Self {
        let mut aero = Self::default();
        aero.advance(TRAVEL, AeroMode::Auto, AeroInputs { speed, rpm, throttle: 1.0, ..Default::default() });
        aero
    }

    pub fn high() -> Self {
        Self { mode: AeroMode::High, stroke: HIGH, at_speed: true }
    }

    // The remaining weight belongs to High. Passing through High on a
    // reversal keeps the front flaps, the wing and the forces continuous.
    pub fn weights(self) -> (f64, f64) {
        ((1.0 - self.stroke / HIGH).max(0.0), ((self.stroke - HIGH) / (1.0 - HIGH)).max(0.0))
    }

    pub fn load_scale(self) -> f64 {
        1.0 - self.weights().0 * (1.0 - LOW_LOAD)
    }

    // The floor and fixed elements still generate load with DRS open.
    // Past the high-downforce position the extra angle mainly adds drag.
    pub fn drag_area(self, t: &CarTuning) -> f64 {
        let (low, brake) = self.weights();
        let wing = t.total_drag_area() - t.drag_area;
        t.drag_area + wing * (1.0 + 0.42 * (1.0 - low) + 0.80 * brake)
    }

    // Preserve the live balance, including pitch and wake, as the controller
    // trims the peak load. Scale the ceiling with the player's wing settings.
    pub fn limit_load(t: &CarTuning, front: &mut f64, rear: &mut f64) {
        let ceiling = (t.downforce_front + t.downforce_rear) * AERO_KGF * MAX_LOAD;
        let total = *front + *rear;
        if total > ceiling && total > 0.0 {
            let trim = ceiling / total;
            *front *= trim;
            *rear *= trim;
        }
    }
}
