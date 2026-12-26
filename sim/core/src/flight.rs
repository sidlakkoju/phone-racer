//! Cold gas flight control for the Roadster. All positions, directions and moments in the
//! allocator are in chassis coordinates. Only the final forces go to world space.
use crate::car::{looking_at, Car, GRAVITY};
use glam::{DQuat, DVec3};
use std::f64::consts::{PI, TAU};

pub const NOZZLES: usize = 10;
pub const FULL_KG: f64 = 250.0;
pub const EXHAUST_SPEED: f64 = 55.0 * 9.80665;

/// Body axes X/Y/Z are pitch/yaw/roll. All rate targets are radians per second.
#[derive(Clone, Copy, Debug, Default)]
pub struct PilotInput {
    pub fly: bool,
    pub boost: bool,
    pub rates: DVec3,
    pub lift: f64,
    pub response: f64,
    pub coast: f64,
    // Plane reached by the centre of mass at tyre contact. Zero normal = no hit.
    pub ground_normal: DVec3,
    pub contact_d: f64,
    pub catch_margin: f64,
    pub braking: f64,
    pub touchdown: f64,
    pub leveling: f64,
}
const MPH_60: f64 = 26.8224;
const G: f64 = -GRAVITY.y;
const STUNT_MIN_KG: f64 = FULL_KG * 0.95;
// Estimated limits at full pressure, in model order: lift, drive, yaw.
// Individual valve ratings and the pressure curve aren't published.
pub const LIMITS: [f64; NOZZLES] = [
    20000., 20000., 20000., 20000., 20000., 20000., 20000., 20000., 4000., 4000.,
];

// Normalised pressure estimate for a fixed-volume, constant-temperature tank.
// The regulator supplies full rated thrust down to half the initial pressure.
pub const REGULATOR_KNEE: f64 = 0.5;

pub fn thrust_limit(kg: f64) -> f64 {
    (kg / FULL_KG / REGULATOR_KNEE).clamp(0., 1.)
}

/// Time parked on a refill pad to fill the tanks, from whatever was left (s).
pub const REFILL_SECONDS: f64 = 5.0;
/// Slower than this counts as parked (m/s).
pub const REFILL_SPEED: f64 = 0.5;

impl Car {
    /// Fills the COPVs evenly over REFILL_SECONDS while the car is parked on a pad with its
    /// jets off. Moving stops it: the gas taken on so far stays, and the next stop starts
    /// the count again. The clock is part of the car, so rewind restores it with the gas.
    pub fn refill(&mut self, dt: f64, on_pad: bool) {
        let parked = on_pad
            && self.linear_velocity.length() < REFILL_SPEED
            && self.wheels.iter().any(|w| w.grounded)
            && self.flight.as_ref().is_none_or(|h| h.thrust.iter().all(|&f| f <= 0.));
        if !parked {
            self.refill_time = 0.;
            return;
        }
        if self.nitrogen_kg >= FULL_KG {
            return;
        }
        // After a finished fill, spending gas without moving starts a new one.
        if self.refill_time >= REFILL_SECONDS {
            self.refill_time = 0.;
        }
        let left = REFILL_SECONDS - self.refill_time;
        if left - dt < 1e-9 {
            self.nitrogen_kg = FULL_KG;
            self.refill_time = REFILL_SECONDS;
        } else {
            self.nitrogen_kg += (FULL_KG - self.nitrogen_kg) * dt / left;
            self.refill_time += dt;
        }
    }
}

/// Fractions of full pressure, tank capacity and rated thrust, respectively.
pub fn copv_levels(kg: f64) -> DVec3 {
    let supply = kg / FULL_KG;
    DVec3::new(supply, supply, thrust_limit(kg))
}

#[derive(Clone, Debug)]
pub struct Flight {
    mounts: [DVec3; NOZZLES],
    directions: [DVec3; NOZZLES],
    origin: DVec3,
    heading: DQuat,
    phase: Phase,
    elapsed: f64,
    pub thrust: [f64; NOZZLES],
    // Keep the command alongside its allocation, including in rewind snapshots.
    pub demand: Option<(f64, DVec3)>,
    command_phase: Phase,
    input: PilotInput,
    pub requested_rates: DVec3,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Maneuver {
    Pilot,
    Boost,
    Launch,
    Jump,
    Kickflip,
    Ramp,
}

#[derive(Clone, Copy, Debug)]
enum Phase {
    Pilot,
    Catch,
    Boost,
    Launch,
    RunUp { flip: bool },
    Approach,
    WallStop(f64),
    Climb,
    Lift { flip: bool },
    Coast,
    Roll(f64),
    Recover,
}

impl Car {
    pub fn start_flight(
        &mut self,
        request: Maneuver,
        mounts: [DVec3; NOZZLES],
        directions: [DVec3; NOZZLES],
    ) {
        if request == Maneuver::Pilot
            && self
                .flight
                .as_ref()
                .is_some_and(|h| matches!(h.phase, Phase::Boost))
        {
            self.flight = None;
        }
        if self.flight.is_some() {
            return;
        }
        let required = match request {
            Maneuver::Boost | Maneuver::Pilot => 0.01,
            Maneuver::Launch => self.tuning.mass * MPH_60 / EXHAUST_SPEED,
            _ => STUNT_MIN_KG,
        };
        let grounded = self.wheels.iter().any(|w| w.grounded);
        let automated = !matches!(request, Maneuver::Pilot | Maneuver::Boost);
        if self.hold
            || (self.gear < 1 && (request != Maneuver::Pilot || grounded))
            || (request == Maneuver::Pilot && grounded && self.up().y < 0.95)
            || (automated
                && (self.linear_velocity.length() > 0.5
                    || self.up().y < 0.99
                    || !self.wheels.iter().all(|w| w.grounded)))
            || self.nitrogen_kg < required
        {
            return;
        }
        let phase = match request {
            Maneuver::Boost => Phase::Boost,
            Maneuver::Pilot => Phase::Pilot,
            Maneuver::Launch => Phase::Launch,
            Maneuver::Jump | Maneuver::Kickflip => Phase::RunUp {
                flip: request == Maneuver::Kickflip,
            },
            Maneuver::Ramp => Phase::Approach,
        };
        self.flight = Some(Box::new(Flight {
            mounts,
            directions,
            phase,
            origin: self.com_global(),
            heading: if automated {
                looking_at(self.forward().with_y(0.0), DVec3::Y)
            } else {
                DQuat::IDENTITY
            },
            elapsed: 0.0,
            thrust: [0.; NOZZLES],
            demand: None,
            command_phase: phase,
            input: PilotInput::default(),
            requested_rates: DVec3::ZERO,
        }));
    }

    pub fn flying(&self) -> bool {
        self.flight.as_ref().is_some_and(|h| {
            matches!(
                h.phase,
                Phase::Pilot
                    | Phase::Catch
                    | Phase::Lift { .. }
                    | Phase::Coast
                    | Phase::Roll(_)
                    | Phase::Recover
            )
        })
    }

    // Keep the normal suspension, tyres, motor, brakes and fan seal throughout
    // the run-up. At the lip wait until the rear tyres have actually let go.
    pub(crate) fn flight_inputs(&mut self, dt: f64) {
        if self.flight.is_none() {
            return;
        }
        let up = self.up();
        let forward = self.forward();
        // Driver braking cancels ground automation before committing to a stunt.
        if self.input_brake > 0.1
            && self.flight.as_ref().is_some_and(|h| {
                matches!(
                    h.phase,
                    Phase::Launch | Phase::RunUp { .. } | Phase::Approach
                )
            })
        {
            self.flight = None;
        }
        let Some(h) = &mut self.flight else { return };
        h.elapsed += dt;
        let pedals = match h.phase {
            Phase::Launch | Phase::RunUp { .. } => (1., 0.),
            Phase::Approach => {
                if forward.y > 0.97 {
                    h.phase = Phase::WallStop(0.);
                    (0., 1.)
                } else {
                    let dv = 17.0 - self.speed;
                    (
                        (dv * 0.7 + forward.y).clamp(0., 1.),
                        (-dv * 0.4).clamp(0., 1.),
                    )
                }
            }
            Phase::WallStop(t) => {
                let held = if self.speed.abs() < 0.5 { t + dt } else { t };
                h.phase = if held > 0.9 {
                    Phase::Climb
                } else {
                    Phase::WallStop(held)
                };
                (0., 1.)
            }
            Phase::Climb => {
                if up.y < -0.75 && self.wheels.iter().all(|w| !w.grounded) {
                    h.heading = looking_at(forward.with_y(0.), DVec3::Y);
                    h.phase = Phase::Roll(PI);
                }
                (1., 0.)
            }
            Phase::Pilot | Phase::Catch | Phase::Boost => return,
            _ => (0., 0.),
        };
        self.input_throttle = pedals.0;
        self.input_brake = pedals.1;
        self.input_steer = 0.;
    }

    pub(crate) fn update_flight(&mut self, dt: f64) {
        let Some(mut h) = self.flight.take() else {
            return;
        };
        if self.hold || self.nitrogen_kg <= 0. || h.elapsed > 20.0 {
            return;
        }
        // Floating isn't flying: its own balancing would only stand the car on end.
        if self.afloat > 0.03 && !h.input.fly && matches!(h.phase, Phase::Pilot | Phase::Catch) {
            return;
        }
        let Some(mut thrust) = h.command(self, dt) else {
            return;
        };
        let used = thrust.iter().sum::<f64>() * dt / EXHAUST_SPEED;
        if used > self.nitrogen_kg {
            for f in &mut thrust {
                *f *= self.nitrogen_kg / used;
            }
        }
        self.nitrogen_kg = (self.nitrogen_kg - used).max(0.0);
        for (i, f) in thrust.iter().enumerate() {
            self.apply_force(
                self.rotation * h.directions[i] * *f,
                self.to_global(h.mounts[i]),
            );
        }
        h.thrust = thrust;
        self.flight = Some(h);
    }
}

// Keep enough pressure to trim the more heavily loaded front pair (~61%
// of lift), plus two seconds of hover gas for descent and braking.
pub fn reserve(mass: f64) -> f64 {
    mass * -GRAVITY.y * (0.65 * FULL_KG / (LIMITS[0] + LIMITS[1]) + 2.0 / EXHAUST_SPEED)
}

impl Flight {
    pub fn pilot_input(&mut self, input: PilotInput) {
        self.input = input;
    }

    pub fn pilot_mode(&self) -> i32 {
        match self.phase {
            Phase::Pilot => 1,
            Phase::Catch => 2,
            _ => 0,
        }
    }

    pub fn phase_name(&self) -> &'static str {
        match self.command_phase {
            Phase::Pilot if self.input.fly => "Flying",
            Phase::Pilot => "Coasting",
            Phase::Catch => "Flare",
            Phase::Boost => "Boost",
            Phase::Launch => "Launch",
            Phase::RunUp { .. } => "Run-up",
            Phase::Approach => "Approach",
            Phase::WallStop(_) => "Wall stop",
            Phase::Climb => "Climb",
            Phase::Lift { .. } => "Liftoff",
            Phase::Coast => "Coast",
            Phase::Roll(_) => "Roll",
            Phase::Recover => "Recovery",
        }
    }

    pub fn height(&self, car: &Car) -> f64 {
        if self.pilot_mode() != 0 && self.input.ground_normal.y > 0. {
            return self.input.ground_normal.dot(car.com_global()) - self.input.contact_d;
        }
        car.com_global().y - self.origin.y
    }

    // Jet force and each nozzle's moment about the chassis centre of mass.
    pub fn output(&self, com: DVec3) -> (DVec3, [DVec3; NOZZLES]) {
        let mut force = DVec3::ZERO;
        let moments = std::array::from_fn(|i| {
            let f = self.directions[i] * self.thrust[i];
            force += f;
            (self.mounts[i] - com).cross(f)
        });
        (force, moments)
    }

    fn command(&mut self, car: &Car, dt: f64) -> Option<[f64; NOZZLES]> {
        let mass = car.tuning.mass;
        let height = self.height(car);
        let vy = car.linear_velocity.y;
        let on_ground = car.wheels.iter().any(|w| w.grounded);
        let pressure = thrust_limit(car.nitrogen_kg);
        self.command_phase = self.phase;
        self.demand = None;
        let boost = self.input.boost && car.input_brake <= 0.0 && car.gear > 0;
        let (lift, torque) = match self.phase {
            Phase::Pilot | Phase::Catch => {
                return self.pilot_command(car, boost, pressure, on_ground)
            }
            Phase::Boost => {
                if !boost {
                    return None;
                }
                let mut jets = [0.; NOZZLES];
                jets[4..8].fill(LIMITS[4] * pressure);
                return Some(jets);
            }
            Phase::Launch | Phase::RunUp { .. } => {
                let target = if matches!(self.phase, Phase::Launch) {
                    MPH_60
                } else {
                    12.5
                };
                if !on_ground || self.elapsed > 2.0 {
                    return None;
                }
                if car.speed >= target {
                    if let Phase::RunUp { flip } = self.phase {
                        self.phase = Phase::Lift { flip };
                        return Some([0.; NOZZLES]);
                    }
                    return None;
                }
                let mut jets = [0.; NOZZLES];
                let limit = if matches!(self.phase, Phase::Launch) {
                    LIMITS[4]
                } else {
                    10000.
                };
                jets[4..8].fill((mass * (target - car.speed) / dt / 4.).min(limit * pressure));
                return Some(jets);
            }
            Phase::Approach | Phase::WallStop(_) => return Some([0.; NOZZLES]),
            Phase::Climb => {
                // Assist the motors out of the wall stop on heavier tunes.
                let mut jets = [0.; NOZZLES];
                if car.forward().y > 0.7 {
                    jets[4..8].fill((mass * (7. - car.speed)).clamp(0., 2000. * pressure));
                }
                return Some(jets);
            }
            Phase::Lift { flip } => {
                // Stop climbing on reaching the ballistic energy for the jump.
                if height + vy.max(0.).powi(2) / (2. * G) >= 6.5 {
                    self.phase = if flip { Phase::Coast } else { Phase::Recover };
                }
                (
                    mass * (G + 22.).min(60000. / mass),
                    self.attitude_torque(car, self.heading),
                )
            }
            Phase::Coast => {
                // Centre the full roll on the apex, allowing for the upward
                // impulse of the corner jets as spin starts.
                if vy < 5.0 {
                    self.phase = Phase::Roll(TAU);
                }
                (0., self.attitude_torque(car, self.heading))
            }
            Phase::Roll(remaining) => {
                // Integrating measured roll rate distinguishes a full revolution
                // from holding the same orientation. Accelerate, coast, then use
                // the opposite corner jets to arrest the spin.
                let spin = car.angular_velocity.dot(car.rotation * DVec3::Z);
                let left = remaining - spin * dt;
                self.phase = if left < 0.08 {
                    Phase::Recover
                } else {
                    Phase::Roll(left)
                };
                let desired = (2. * 23. * left.max(0.)).sqrt().min(5.3);
                let accel = ((desired - spin) * 32.).clamp(-32., 32.);
                let mut torque =
                    self.attitude_torque(car, self.heading * DQuat::from_rotation_z(-left));
                torque.z = accel / car.inverse_inertia.z_axis.z;
                // Approximate the one-sided lift needed for the requested
                // moment. The allocator uses each exact arm and axis below.
                let arm = self.mounts[..4]
                    .iter()
                    .map(|p| (p.x - car.center_of_mass.x).abs())
                    .sum::<f64>()
                    / 4.;
                let lift = torque.z.abs() / arm.max(0.01);
                (lift, torque)
            }
            Phase::Recover => {
                if on_ground {
                    return None;
                }
                // Coast until the braking distance catches up to the height.
                let safe = (2. * 9. * (height - 0.12).max(0.)).sqrt();
                let descent = safe.min((3.5 * height).max(0.3));
                let accel = (G + 14. * (-descent - vy)).clamp(0., 60000. / mass);
                // Bank against lateral velocity, levelling for tyre contact.
                let slip = car.linear_velocity.dot(self.heading * DVec3::X);
                let bank = (0.12 * slip).clamp(-0.12, 0.12) * (height / 2.).clamp(0., 1.);
                (
                    mass * accel,
                    self.attitude_torque(car, self.heading * DQuat::from_rotation_z(bank)),
                )
            }
        };
        self.demand = Some((lift, torque));
        Some(self.allocate(car.center_of_mass, lift, torque, pressure))
    }

    fn pilot_command(
        &mut self,
        car: &Car,
        boost: bool,
        pressure: f64,
        grounded: bool,
    ) -> Option<[f64; NOZZLES]> {
        let input = self.input;
        if grounded && !input.fly {
            return None;
        }

        // Monitor every approach, including jumps and hands-off descents.
        // Judge both speed and tilt relative to the surface under the car.
        let normal = input.ground_normal;
        let height = self.height(car).max(0.);
        let down = -car.linear_velocity.dot(normal);
        let up = car.up().dot(normal).clamp(-1., 1.);
        let braking = input.braking.max(1.);
        let gravity = G * normal.y;
        // The game has already applied the phone and stick dead zones. Yield
        // immediately, even mid-flare, then reassess the approach on release.
        let manual = input.fly || boost || input.rates != DVec3::ZERO;
        if manual || input.catch_margin <= 0. || normal.y < 0.5 {
            self.phase = Phase::Pilot;
        } else if !grounded && down > 0.5 {
            // A tilted car needs time to right itself before it can brake.
            // Account for the speed it will gain during that rotation.
            let turn_time = (up.acos() - 0.35).max(0.) / 6.;
            let speed = down + gravity * turn_time;
            let fall = (down + speed) * turn_time * 0.5;
            let stop = (speed * speed - input.touchdown.powi(2)).max(0.) / (2. * braking);
            if height <= fall + stop + input.catch_margin {
                self.phase = Phase::Catch;
            }
        }

        let body = car.rotation.conjugate();
        let landing = matches!(self.phase, Phase::Catch);
        let coasting = !input.fly && !landing;
        let mut rates = input.rates;
        let mut lift = if input.fly { input.lift } else { 0. };
        let forward = if boost { 4. * LIMITS[4] * pressure } else { 0. };
        if landing {
            let level = DQuat::from_rotation_arc(DVec3::Y, body * normal);
            rates = (level.to_scaled_axis() * input.leveling).clamp_length_max(6.);
            // Begin slowing just above wheel contact to allow for response lag.
            let speed = (input.touchdown.powi(2) + 2. * braking * (height - 0.08).max(0.)).sqrt();
            let accel = (gravity + (down - speed) * 22.).max(0.);
            lift = if up > 0.0 {
                car.tuning.mass * accel / up.max(0.35) + car.aero_front + car.aero_rear
            } else {
                0.
            };
        }
        self.command_phase = self.phase;
        self.requested_rates = rates;
        let error = rates - body * car.angular_velocity;
        // Avoid pulsing the valves for tiny residual spin while coasting.
        if coasting && (input.coast == 0. || (!boost && error.length() < 0.01)) {
            let mut jets = [0.; NOZZLES];
            if boost {
                jets[4..8].fill(LIMITS[4] * pressure);
            }
            self.demand = Some((0., DVec3::ZERO));
            return Some(jets);
        }
        let gain = if coasting {
            input.response * input.coast
        } else {
            input.response
        };
        let torque = car.inverse_inertia.inverse() * (error * gain);
        self.demand = Some((lift, torque));
        Some(self.allocate_drive(car.center_of_mass, lift, torque, pressure, forward))
    }

    fn attitude_torque(&self, car: &Car, target: DQuat) -> DVec3 {
        let body = car.rotation.conjugate();
        let mut attitude = body * target;
        if attitude.w < 0.0 {
            attitude = -attitude;
        }
        // Critically damped attitude response at 12 rad/s.
        let rate = 12.0;
        let alpha =
            attitude.to_scaled_axis() * rate * rate - (body * car.angular_velocity) * (2.0 * rate);
        car.inverse_inertia.inverse() * alpha
    }

    // Bounded least squares by coordinate descent. Each column is the force
    // and torque from one newton. Minimize force error (including unwanted
    // translation) and moment error scaled by a one-metre reference arm.
    fn allocate(&self, com: DVec3, lift: f64, torque: DVec3, pressure: f64) -> [f64; NOZZLES] {
        self.allocate_drive(com, lift, torque, pressure, 0.)
    }

    fn allocate_drive(
        &self,
        com: DVec3,
        lift: f64,
        torque: DVec3,
        pressure: f64,
        forward: f64,
    ) -> [f64; NOZZLES] {
        // With no collective lift, turning needs a one-sided burst from the
        // same fixed jets. Prioritize the moment over incidental translation.
        let weight = if matches!(self.phase, Phase::Catch)
            || (matches!(self.phase, Phase::Pilot) && !self.input.fly)
        {
            9.
        } else {
            1.
        };
        let mut moments = [DVec3::ZERO; NOZZLES];
        let mut scale = [0.0; NOZZLES];
        for i in 0..NOZZLES {
            moments[i] = (self.mounts[i] - com).cross(self.directions[i]);
            scale[i] = 1.0 / (1.0 + weight * moments[i].length_squared());
        }
        let mut forces = [0.0; NOZZLES];
        let mut remaining = DVec3::Y * lift - DVec3::Z * forward;
        let mut moment = torque;
        // Trim with the four lift jets first. Otherwise the redundant solution
        // can waste gas opposing the angled yaw jets with the rear bank.
        for pass in 0..24 {
            let count = if pass < 8 { 4 } else { NOZZLES };
            for i in 0..count {
                let d = self.directions[i];
                let step = (remaining.dot(d) + weight * moment.dot(moments[i])) * scale[i];
                let next = (forces[i] + step).clamp(0.0, LIMITS[i] * pressure);
                let change = next - forces[i];
                remaining -= d * change;
                moment -= moments[i] * change;
                forces[i] = next;
            }
        }
        forces
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    // An asymmetric chassis with front lift jets twice as close to the
    // centre as the rears, and two angled jets in the nose.
    fn rig() -> Flight {
        let mut mounts = [DVec3::ZERO; NOZZLES];
        let mut directions = [DVec3::NEG_Z; NOZZLES];
        for (i, side) in [-1., 1.].into_iter().enumerate() {
            mounts[i] = DVec3::new(side, 0., -1.);
            mounts[i + 2] = DVec3::new(side, 0., 2.);
            mounts[i + 4] = DVec3::new(side * 0.36, 0., 2.);
            mounts[i + 6] = DVec3::new(side * 0.12, 0., 2.);
            mounts[i + 8] = DVec3::new(side, -0.2, -2.);
            directions[i + 8] = DVec3::new(-side, 0.3, 0.3).normalize();
        }
        directions[..4].fill(DVec3::Y);
        Flight {
            mounts,
            directions,
            origin: DVec3::ZERO,
            heading: DQuat::IDENTITY,
            phase: Phase::Recover,
            command_phase: Phase::Recover,
            input: PilotInput::default(),
            requested_rates: DVec3::ZERO,
            demand: None,
            elapsed: 0.,
            thrust: [0.; NOZZLES],
        }
    }

    #[test]
    fn only_manual_takeoff_accepts_a_moving_car_or_a_banked_road() {
        let mut car = Car::new(Default::default());
        let h = rig();
        car.gear = 1;
        for w in &mut car.wheels {
            w.grounded = true;
        }
        for (angle, speed) in [(0.2, 0.), (0., 12.)] {
            car.rotation = DQuat::from_rotation_z(angle);
            car.linear_velocity = -DVec3::Z * speed;
            car.start_flight(Maneuver::Jump, h.mounts, h.directions);
            assert!(car.flight.is_none());
            car.start_flight(Maneuver::Pilot, h.mounts, h.directions);
            assert!(car.flying());
            car.flight = None;
        }
        car.rotation = DQuat::IDENTITY;
        car.linear_velocity = DVec3::ZERO;
        car.wheels[0].grounded = false;
        car.start_flight(Maneuver::Jump, h.mounts, h.directions);
        assert!(car.flight.is_none());
        car.wheels[0].grounded = true;
        car.start_flight(Maneuver::Jump, h.mounts, h.directions);
        assert!(car.flight.is_some());
    }

    #[test]
    fn launch_tracks_pressure_and_driver_braking_cancels_the_burn() {
        let mut car = Car::new(Default::default());
        let h = rig();
        for wheel in &mut car.wheels {
            wheel.grounded = true;
        }
        car.start_flight(Maneuver::Launch, h.mounts, h.directions);
        let dt = 1. / 120.;
        for (kg, expected) in [(250., 20000.), (125., 20000.), (100., 16000.)] {
            car.nitrogen_kg = kg;
            car.update_flight(dt);
            let jets = car.flight.as_ref().unwrap().thrust;
            assert_eq!(jets[4..8], [expected; 4]);
            assert!((kg - car.nitrogen_kg - 4. * expected * dt / EXHAUST_SPEED).abs() < 1e-10);
        }
        car.input_brake = 1.;
        car.flight_inputs(dt);
        assert!(car.flight.is_none());
        assert_eq!(car.input_brake, 1.);
        car.start_flight(Maneuver::Kickflip, h.mounts, h.directions);
        assert!(car.flight.is_none());
    }

    #[test]
    fn copv_readings_track_the_regulator() {
        assert_eq!(copv_levels(FULL_KG), DVec3::ONE);
        assert_eq!(copv_levels(0.75 * FULL_KG), DVec3::new(0.75, 0.75, 1.));
        assert_eq!(copv_levels(0.25 * FULL_KG), DVec3::new(0.25, 0.25, 0.5));
        assert_eq!(copv_levels(0.), DVec3::ZERO);
    }

    #[test]
    fn telemetry_uses_the_applied_forces_and_the_current_centre_of_mass() {
        let mut h = rig();
        h.thrust[1] = 2000.;
        h.thrust[4] = 1000.;
        let (force, moments) = h.output(DVec3::Z * 0.5);
        assert_eq!(force, DVec3::new(0., 2000., -1000.));
        assert_eq!(moments[1], DVec3::new(3000., 0., 2000.));
        assert_eq!(moments[4], DVec3::new(0., -360., 0.));
    }

    #[test]
    fn trim_tracks_moment_arms_and_avoids_opposing_jets() {
        let h = rig();
        for (z, front) in [(0., 12000.), (0.5, 9000.)] {
            let f = h.allocate(DVec3::Z * z, 18000., DVec3::ZERO, 1.);
            assert!((f[0] + f[1] - front).abs() < 1.);
            assert!((f[2] + f[3] - (18000. - front)).abs() < 1.);
            assert!(f[4..].iter().sum::<f64>() < 1.);
        }
    }

    #[test]
    fn yaw_reverses_and_limits_apply_even_when_saturated() {
        let h = rig();
        for sign in [-1., 1.] {
            let f = h.allocate(DVec3::ZERO, 18000., DVec3::Y * sign * 100000., 0.4);
            let mut torque = DVec3::ZERO;
            for i in 0..NOZZLES {
                assert!((0.0..=LIMITS[i] * 0.4).contains(&f[i]));
                torque += h.mounts[i].cross(h.directions[i] * f[i]);
            }
            assert!(sign * torque.y > 0.);
            assert!(sign * (f[9] - f[8]) > 0.);
        }
    }

    fn parked_car(kg: f64) -> Car {
        let mut car = Car::new(Default::default());
        car.nitrogen_kg = kg;
        car.wheels[0].grounded = true;
        car
    }

    #[test]
    fn five_seconds_parked_on_a_pad_refills_the_tanks() {
        for kg in [0., 0.3 * FULL_KG, 0.99 * FULL_KG] {
            let mut car = parked_car(kg);
            let mut last = kg;
            for _ in 0..599 {
                car.refill(1. / 120., true);
                assert!(car.nitrogen_kg > last && car.nitrogen_kg < FULL_KG);
                last = car.nitrogen_kg;
            }
            car.refill(1. / 120., true);
            assert_eq!(car.nitrogen_kg, FULL_KG);
            assert_eq!(car.refill_time, REFILL_SECONDS);
            car.refill(1. / 120., true);
            assert_eq!(car.refill_time, REFILL_SECONDS);
        }
    }

    #[test]
    fn leaving_a_pad_early_stops_the_refill_and_restarts_its_clock() {
        let mut car = parked_car(0.);
        for _ in 0..300 {
            car.refill(1. / 120., true);
        }
        assert!((car.nitrogen_kg / FULL_KG - 0.5).abs() < 1e-9);
        let kept = car.nitrogen_kg;
        car.linear_velocity = DVec3::new(0., 0., -REFILL_SPEED);
        car.refill(1. / 120., true);
        assert_eq!((car.nitrogen_kg, car.refill_time), (kept, 0.));
        car.linear_velocity = DVec3::ZERO;
        car.refill(1. / 120., false);
        assert_eq!((car.nitrogen_kg, car.refill_time), (kept, 0.));
        for _ in 0..599 {
            car.refill(1. / 120., true);
        }
        assert!(car.nitrogen_kg < FULL_KG);
        car.refill(1. / 120., true);
        assert_eq!(car.nitrogen_kg, FULL_KG);
    }

    #[test]
    fn a_pad_does_not_feed_running_jets_or_a_full_tank() {
        let mut car = parked_car(100.);
        let mut h = rig();
        h.thrust[4] = 1.;
        car.flight = Some(Box::new(h));
        car.refill(1., true);
        assert_eq!((car.nitrogen_kg, car.refill_time), (100., 0.));
        let mut full = parked_car(FULL_KG);
        full.refill(1., true);
        assert_eq!(full.refill_time, 0.);
    }
}
