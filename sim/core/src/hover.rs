//! Low hover for the Roadster. All positions, directions and moments in the
//! allocator are in chassis coordinates. Only the final forces go to world space.
use crate::car::{looking_at, Car, GRAVITY};
use glam::{DQuat, DVec3};

pub const NOZZLES: usize = 10;
pub const FULL_KG: f64 = 250.0;
const EXHAUST_SPEED: f64 = 55.0 * 9.80665;
const HEIGHT: f64 = 1.0;
// Estimated limits at full pressure, in model order: lift, drive, yaw.
// Individual valve ratings and the pressure curve aren't published.
const LIMITS: [f64; NOZZLES] = [
    20000., 20000., 20000., 20000., 20000., 20000., 20000., 20000., 4000., 4000.,
];

#[derive(Clone, Debug)]
pub struct Hover {
    mounts: [DVec3; NOZZLES],
    directions: [DVec3; NOZZLES],
    origin: DVec3,
    heading: DQuat,
    landing: bool,
}

impl Car {
    pub fn toggle_hover(&mut self, mounts: [DVec3; NOZZLES], directions: [DVec3; NOZZLES]) {
        if let Some(h) = &mut self.hover {
            h.landing = true;
            return;
        }
        if self.hold
            || self.linear_velocity.length() > 0.5
            || self.up().y < 0.99
            || !self.wheels.iter().all(|w| w.grounded)
            || self.nitrogen_kg < reserve(self.tuning.mass) + self.tuning.mass * -GRAVITY.y * 1.5 / EXHAUST_SPEED
        {
            return;
        }
        self.hover = Some(Box::new(Hover {
            mounts,
            directions,
            origin: self.com_global(),
            heading: looking_at(self.forward().with_y(0.0), DVec3::Y),
            landing: false,
        }));
    }

    pub(crate) fn update_hover(&mut self, dt: f64) {
        let Some(mut h) = self.hover.take() else { return };
        h.landing |= self.nitrogen_kg <= reserve(self.tuning.mass);
        if self.nitrogen_kg <= 0.0 || (h.landing && self.wheels.iter().any(|w| w.grounded)) {
            return;
        }
        let (lift, torque) = h.control(self);
        let mut thrust = h.allocate(self.center_of_mass, lift, torque, self.nitrogen_kg / FULL_KG);
        let used = thrust.iter().sum::<f64>() * dt / EXHAUST_SPEED;
        if used > self.nitrogen_kg {
            for f in &mut thrust {
                *f *= self.nitrogen_kg / used;
            }
        }
        self.nitrogen_kg = (self.nitrogen_kg - used).max(0.0);
        for (i, f) in thrust.iter().enumerate() {
            self.apply_force(self.rotation * h.directions[i] * *f, self.to_global(h.mounts[i]));
        }
        self.hover = Some(h);
    }
}

// Keep enough pressure to trim the more heavily loaded front pair (~61%
// of lift), plus two seconds of hover gas for descent and braking.
fn reserve(mass: f64) -> f64 {
    mass * -GRAVITY.y * (0.65 * FULL_KG / (LIMITS[0] + LIMITS[1]) + 2.0 / EXHAUST_SPEED)
}

impl Hover {
    fn control(&self, car: &Car) -> (f64, DVec3) {
        let error = self.origin - car.com_global();
        let v = car.linear_velocity;
        let g = -GRAVITY.y;
        // Slow down near wheel contact. The suspension handles touchdown.
        let climb = if self.landing {
            (3.0 * error.y).clamp(-1.25, -0.25)
        } else {
            (3.0 * (error.y + HEIGHT)).clamp(-1.5, 2.0)
        };
        let vertical = g + (8.0 * (climb - v.y)).clamp(-6.0, 8.0);
        let lift = car.tuning.mass * vertical / car.up().y.max(0.6);

        // Tilt the lift vector to arrest drift without needing reversible jets.
        let lateral = (error * 3.0 - v * 3.2).with_y(0.0).clamp_length_max(2.0);
        let tilt = DQuat::from_rotation_arc(DVec3::Y, (DVec3::Y * g + lateral).normalize());
        let body = car.rotation.conjugate();
        let mut attitude = body * tilt * self.heading;
        if attitude.w < 0.0 {
            attitude = -attitude;
        }
        // Critically damped attitude response at 12 rad/s.
        let rate = 12.0;
        let alpha = attitude.to_scaled_axis() * rate * rate - (body * car.angular_velocity) * (2.0 * rate);
        (lift, car.inverse_inertia.inverse() * alpha)
    }

    // Bounded least squares by coordinate descent. Each column is the force
    // and torque from one newton. Minimize force error (including unwanted
    // translation) and moment error scaled by a one-metre reference arm.
    fn allocate(&self, com: DVec3, lift: f64, torque: DVec3, pressure: f64) -> [f64; NOZZLES] {
        let mut moments = [DVec3::ZERO; NOZZLES];
        let mut scale = [0.0; NOZZLES];
        for i in 0..NOZZLES {
            moments[i] = (self.mounts[i] - com).cross(self.directions[i]);
            scale[i] = 1.0 / (1.0 + moments[i].length_squared());
        }
        let mut forces = [0.0; NOZZLES];
        let mut remaining = DVec3::Y * lift;
        let mut moment = torque;
        // Trim with the four lift jets first. Otherwise the redundant solution
        // can waste gas opposing the angled yaw jets with the rear bank.
        for pass in 0..24 {
            let count = if pass < 8 { 4 } else { NOZZLES };
            for i in 0..count {
                let d = self.directions[i];
                let step = (remaining.dot(d) + moment.dot(moments[i])) * scale[i];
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
    fn rig() -> Hover {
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
        Hover {
            mounts,
            directions,
            origin: DVec3::ZERO,
            heading: DQuat::IDENTITY,
            landing: false,
        }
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
}
