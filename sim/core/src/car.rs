use crate::aero::{AeroInputs, AeroMode, Gt3Aero};
use crate::frontier::{Frontier, WATER};
use crate::ground::{self, Footing};
use crate::line::signf;
use crate::race::DRAFT;
use crate::track::{grip_of, rolling_of, sinkage_of, Surface, Track};
use crate::tuning::{lerp, move_toward, smoothstep, torque_at, CarTuning};
use glam::{DMat3, DQuat, DVec3};
use std::f64::consts::{PI, TAU};
use std::sync::Arc;

pub const WHEEL_INERTIA: f64 = 1.2;
pub const AIR_DENSITY: f64 = 1.225;
pub const NOMINAL_LOAD: f64 = 3500.0;
pub const TOW_ACCEL: f64 = 2.2;
pub const TOW_FULL_SPEED: f64 = 50.0;
pub const GRAVITY: DVec3 = DVec3::new(0.0, -9.8, 0.0);
// cos 50°: tilted further than this, braking at a standstill never selects reverse.
const REVERSE_MAX_TILT_COS: f64 = 0.64;
// Bump stops (CarTuning::bump_travel_*): the rubber's length and stiffness
// (times the spring rate).
const BUMP_RUBBER: f64 = 0.025;
const BUMP_GAIN: f64 = 24.0;
pub const MAX_ANGULAR_VELOCITY: f64 = 0.25 * PI * 60.0;
pub const MAX_LINEAR_VELOCITY: f64 = 500.0;
pub const FRONT_HEIGHT_GAIN: f64 = 2.5;
pub const FRONT_STALL: f64 = 0.04;
pub const FRONT_STALL_DROP: f64 = 4.0;
pub const REAR_HEIGHT_GAIN: f64 = 1.0;
pub const WAKE_FRONT_LOSS: f64 = 0.3;
pub const WAKE_REAR_LOSS: f64 = 0.1;

#[derive(Clone, Debug)]
pub struct Wheel {
    pub mount: DVec3,
    pub radius: f64,
    pub front: bool,
    pub left: bool,
    pub driven: bool,
    pub grounded: bool,
    pub compression: f64,
    pub prev_compression: f64,
    pub contact: DVec3,
    pub normal: DVec3,
    pub load: f64,
    pub spin: f64,
    pub slip_ratio: f64,
    pub slip_angle: f64,
    pub grip_usage: f64,
    pub fx: f64,
    pub fy: f64,
    pub drive_torque: f64,
    pub brake_torque: f64,
    pub tc_cut: f64,
    pub abs_cut: f64,
    pub track_hint: i64,
    pub surface: f64,
    pub surface_kind: Surface,
    pub compression_rate: f64,
    /// The open country it stands on, how deep it has dug and sunk into that (m), and how
    /// deep it is in water.
    pub footing: Footing,
    pub dug: f64,
    pub sunk: f64,
    pub depth: f64,
}

impl Wheel {
    fn new(i: usize, t: &CarTuning) -> Wheel {
        let front = i < 2;
        let left = i % 2 == 0;
        Wheel {
            mount: t.wheel_mount(front, left),
            radius: t.wheel_radius(front),
            front,
            left,
            driven: !front,
            grounded: false,
            compression: 0.0,
            prev_compression: 0.0,
            contact: DVec3::ZERO,
            normal: DVec3::Y,
            load: 0.0,
            spin: 0.0,
            slip_ratio: 0.0,
            slip_angle: 0.0,
            grip_usage: 0.0,
            fx: 0.0,
            fy: 0.0,
            drive_torque: 0.0,
            brake_torque: 0.0,
            tc_cut: 0.0,
            abs_cut: 0.0,
            track_hint: -1,
            surface: 1.0,
            surface_kind: Surface::Road,
            compression_rate: 0.0,
            footing: Footing::NONE,
            dug: 0.0,
            sunk: 0.0,
            depth: 0.0,
        }
    }
}

pub fn looking_at(target: DVec3, up: DVec3) -> DQuat {
    let z = -target.normalize();
    let x = up.cross(z).normalize();
    let y = z.cross(x);
    DQuat::from_mat3(&DMat3::from_cols(x, y, z)).normalize()
}

pub fn box_inverse_inertia(mass: f64, size: DVec3, com: DVec3) -> DMat3 {
    let k = mass / 12.0;
    let diag = DMat3::from_diagonal(DVec3::new(
        k * (size.y * size.y + size.z * size.z),
        k * (size.x * size.x + size.z * size.z),
        k * (size.x * size.x + size.y * size.y),
    ));
    let shift = DMat3::from_diagonal(DVec3::splat(com.length_squared())) - DMat3::from_cols(com * com.x, com * com.y, com * com.z);
    (diag + shift * mass).inverse()
}

pub fn mass_properties(t: &CarTuning) -> (DVec3, DMat3) {
    let com = DVec3::new(0.0, t.com_height, -t.com_forward);
    if t.inertia_length > 0.0 {
        (com, box_inverse_inertia(t.mass, DVec3::new(t.inertia_width, t.inertia_height, t.inertia_length), DVec3::ZERO))
    } else {
        (com, box_inverse_inertia(t.mass, t.body_size(), com - DVec3::new(0.0, t.body_center_y, 0.0)))
    }
}

pub fn inertia_diagonal(t: &CarTuning) -> DVec3 {
    let k = t.mass / 12.0;
    let (w, h, l) = (t.inertia_width, t.inertia_height, t.inertia_length);
    DVec3::new(k * (h * h + l * l), k * (w * w + l * l), k * (w * w + h * h))
}

#[derive(Clone, Debug)]
pub struct Car {
    pub tuning: CarTuning,
    pub position: DVec3,
    pub rotation: DQuat,
    pub linear_velocity: DVec3,
    pub angular_velocity: DVec3,
    pub center_of_mass: DVec3,
    pub inverse_inertia: DMat3,
    pub input_steer: f64,
    pub input_throttle: f64,
    pub input_brake: f64,
    pub hold: bool,
    /// Session weather, independent of the driver's tire setup.
    pub wet: bool,
    pub draft: f64,
    pub wheels: [Wheel; 4],
    pub gear: i32,
    pub engine_rpm: f64,
    pub speed: f64,
    pub steer_angle: f64,
    pub body_slip: f64,
    pub tc_active: bool,
    pub abs_active: bool,
    pub limiter: bool,
    pub shifting: f64,
    pub engine_load: f64,
    pub shift_count: i64,
    pub last_shift_up: bool,
    pub reverse_timer: f64,
    pub since_shift: f64,
    pub ground_hits: Option<[Option<(DVec3, DVec3)>; 4]>,
    pub aero_setting: AeroMode,
    pub aero: Gt3Aero,
    pub aero_front: f64,
    pub aero_rear: f64,
    /// How hard the ground-effect fans run, 0 (switched off) to 1, scaling
    /// tuning.fan_downforce. The game sets it from the car controls.
    pub fan_scale: f64,
    pub flight: Option<Box<crate::flight::Flight>>,
    pub nitrogen_kg: f64,
    /// Seconds of the current refill (flight::REFILL_SECONDS once full, 0 when not on a pad).
    pub refill_time: f64,
    /// The country round the circuit, with its sand and water. None for a car on a bare track.
    pub land: Option<Arc<Frontier>>,
    /// A test bed: this footing everywhere, with water up to this height.
    pub bed: Option<(Footing, f64)>,
    /// How much of the hull is under water, and how full of it the cabin is, 0 to 1.
    pub afloat: f64,
    pub filled: f64,
    /// For the waves.
    clock: f64,
    force: DVec3,
    torque: DVec3,
}

impl Car {
    pub fn new(tuning: CarTuning) -> Car {
        let (center_of_mass, inverse_inertia) = mass_properties(&tuning);
        let wheels = [Wheel::new(0, &tuning), Wheel::new(1, &tuning), Wheel::new(2, &tuning), Wheel::new(3, &tuning)];
        Car {
            tuning,
            position: DVec3::ZERO,
            rotation: DQuat::IDENTITY,
            linear_velocity: DVec3::ZERO,
            angular_velocity: DVec3::ZERO,
            center_of_mass,
            inverse_inertia,
            input_steer: 0.0,
            input_throttle: 0.0,
            input_brake: 0.0,
            hold: false,
            wet: false,
            draft: 0.0,
            wheels,
            gear: 1,
            engine_rpm: 900.0,
            speed: 0.0,
            steer_angle: 0.0,
            body_slip: 0.0,
            tc_active: false,
            abs_active: false,
            limiter: false,
            shifting: 0.0,
            engine_load: 0.0,
            shift_count: 0,
            last_shift_up: true,
            reverse_timer: 0.0,
            since_shift: 0.0,
            ground_hits: None,
            aero_setting: AeroMode::Auto,
            aero: Gt3Aero::default(),
            aero_front: 0.0,
            aero_rear: 0.0,
            fan_scale: 1.0,
            flight: None,
            nitrogen_kg: crate::flight::FULL_KG,
            refill_time: 0.0,
            land: None,
            bed: None,
            afloat: 0.0,
            filled: 0.0,
            clock: 0.0,
            force: DVec3::ZERO,
            torque: DVec3::ZERO,
        }
    }

    pub fn set_tuning(&mut self, tuning: CarTuning) {
        let (com, inv) = mass_properties(&tuning);
        self.center_of_mass = com;
        self.inverse_inertia = inv;
        for (i, w) in self.wheels.iter_mut().enumerate() {
            let fresh = Wheel::new(i, &tuning);
            w.mount = fresh.mount;
            w.radius = fresh.radius;
        }
        if tuning.gt3rs_aero != self.tuning.gt3rs_aero {
            self.aero = Gt3Aero::default();
            self.aero_setting = AeroMode::Auto;
        }
        self.tuning = tuning;
    }

    pub fn forward(&self) -> DVec3 {
        -(self.rotation * DVec3::Z)
    }

    pub fn right(&self) -> DVec3 {
        self.rotation * DVec3::X
    }

    pub fn up(&self) -> DVec3 {
        self.rotation * DVec3::Y
    }

    pub fn to_global(&self, local: DVec3) -> DVec3 {
        self.position + self.rotation * local
    }

    pub fn com_global(&self) -> DVec3 {
        self.to_global(self.center_of_mass)
    }

    pub fn reset_to(&mut self, position: DVec3, rotation: DQuat) {
        self.aero = Gt3Aero::default();
        self.flight = None;
        self.nitrogen_kg = crate::flight::FULL_KG;
        self.refill_time = 0.0;
        self.speed = 0.0;
        self.aero_front = 0.0;
        self.aero_rear = 0.0;
        self.position = position;
        self.rotation = rotation;
        self.linear_velocity = DVec3::ZERO;
        self.angular_velocity = DVec3::ZERO;
        for w in self.wheels.iter_mut() {
            w.spin = 0.0;
            w.compression = 0.0;
            w.prev_compression = 0.0;
            w.tc_cut = 0.0;
            w.abs_cut = 0.0;
            w.dug = 0.0;
            w.sunk = 0.0;
        }
        self.filled = 0.0;
        self.gear = 1;
        self.steer_angle = 0.0;
        self.shifting = 0.0;
        self.hold = false;
    }

    pub fn apply_force(&mut self, force: DVec3, at: DVec3) {
        self.force += force;
        self.torque += (at - self.com_global()).cross(force);
    }

    pub fn take_force_torque(&mut self) -> (DVec3, DVec3) {
        let out = (self.force, self.torque);
        self.force = DVec3::ZERO;
        self.torque = DVec3::ZERO;
        out
    }

    pub fn step(&mut self, delta: f64, track: Option<&Track>) {
        self.physics_process(delta, track);
        self.integrate(delta);
    }

    pub fn advance_aero(&mut self, delta: f64) {
        // Use the actual lateral tyre force as well as yaw, so a slide or a
        // turn-in can close DRS before the body follows the wheels.
        let lateral = self.force.dot(self.right()).abs() / self.tuning.mass;
        let yaw = self.angular_velocity.dot(self.up()) * self.speed;
        let lateral_g = lateral.max(yaw.abs()) / -GRAVITY.y;
        let inputs = AeroInputs {
            speed: self.speed,
            rpm: self.engine_rpm,
            throttle: self.input_throttle,
            brake: self.input_brake,
            steer: self.input_steer,
            lateral_g,
        };
        self.aero.advance(delta, self.aero_setting, inputs);
    }

    pub fn physics_process(&mut self, delta: f64, track: Option<&Track>) {
        let up = self.up();
        let fwd = self.forward();
        let right = self.right();
        let vel = self.linear_velocity;
        self.speed = vel.dot(fwd);
        let driver = (self.input_throttle, self.input_brake, self.input_steer);
        self.flight_inputs(delta);
        self.update_steering(delta, vel, fwd, right);
        self.update_gearbox(delta);
        // Nothing here changes a car on the circuit, the lot or the runway.
        let land = self.land.clone().filter(|l| l.distance(self.position.x, self.position.z) > -10.0);
        self.update_suspension(delta, up, track, land.as_deref());
        self.update_drivetrain();
        self.update_tires(delta, up, fwd, vel, track);
        if self.tuning.gt3rs_aero {
            self.advance_aero(delta);
        }
        let (front_mult, rear_mult) = self.ride_multipliers();
        let wake = (self.draft / DRAFT).clamp(0.0, 1.0);
        let t = &self.tuning;
        let q = 0.5 * AIR_DENSITY * self.speed * self.speed;
        self.aero_front = q * t.front_area() * front_mult * (1.0 - WAKE_FRONT_LOSS * wake);
        self.aero_rear = q * t.rear_area() * rear_mult * (1.0 - WAKE_REAR_LOSS * wake);
        let drag_area = if t.gt3rs_aero {
            let scale = self.aero.load_scale();
            self.aero_front *= scale;
            self.aero_rear *= scale;
            Gt3Aero::limit_load(t, &mut self.aero_front, &mut self.aero_rear);
            self.aero.drag_area(t)
        } else {
            t.total_drag_area()
        };
        let drag = -vel * vel.length() * 0.5 * AIR_DENSITY * drag_area * (1.0 - self.draft);
        let tow = TOW_ACCEL * self.draft * (self.speed * self.speed / (TOW_FULL_SPEED * TOW_FULL_SPEED)).clamp(0.0, 1.0);
        let mass = t.mass;
        // Lift the skirts for takeoff so the fans lose their seal.
        let sealed = if self.flying() {
            0.0
        } else {
            // Water and rough ground let the air back in under them.
            let seal = |w: &Wheel| (1.0 - 0.85 * w.footing.rough) * (1.0 - smoothstep(0.02, 0.15, w.depth));
            self.wheels.iter().filter(|w| w.grounded).map(seal).sum::<f64>() / 4.0
        };
        let fan = up * (t.fan_downforce * self.fan_scale.clamp(0.0, 1.0) * GRAVITY.y * sealed);
        let front_at = self.to_global(DVec3::new(0.0, t.mount_height, t.axle_front()));
        let rear_at = self.to_global(DVec3::new(0.0, t.mount_height, t.axle_rear()));
        self.apply_force(-up * self.aero_front, front_at);
        self.apply_force(-up * self.aero_rear, rear_at);
        self.force += drag + fan + fwd * mass * tow;
        self.update_water(delta, land.is_some() || self.bed.is_some());
        self.update_flight(delta);
        (self.input_throttle, self.input_brake, self.input_steer) = driver;
    }

    /// Lift and drag on the hull, float by float.
    fn update_water(&mut self, delta: f64, near: bool) {
        const DEEP: f64 = 1.6;
        self.afloat = 0.0;
        let (bed, clock) = (self.bed, self.clock);
        if !near || self.position.y > bed.map_or(WATER, |b| b.1) + DEEP {
            self.filled = ground::fill(self.filled, 0.0, delta);
            return;
        }
        let t = &self.tuning;
        let weight = t.mass * -GRAVITY.y;
        let share = t.front_weight();
        let sag = 0.25 * weight * (share / t.spring_front.max(1.0) + (1.0 - share) / t.spring_rear.max(1.0));
        let floor = t.mount_height - t.rest_length - 0.5 * (t.wheel_radius_front + t.wheel_radius_rear) + sag + ground::CLEARANCE;
        let (up, fwd, right, com) = (self.up(), self.forward(), self.right(), self.com_global());
        let rows = ground::ROWS as f64;
        let (length, width) = (t.body_length / rows, t.body_width * 0.5);
        let (mut under, mut lift, mut lift_turn, mut drag, mut drag_turn) = (0.0, 0.0, DVec3::ZERO, DVec3::ZERO, DVec3::ZERO);
        for k in 0..ground::ROWS * 2 {
            let x = if k % 2 == 0 { -0.5 } else { 0.5 } * width;
            let z = ((k / 2) as f64 + 0.5 - rows * 0.5) * length;
            let p = self.to_global(DVec3::new(x, floor, z));
            // On its roof the car floats just as well.
            let low = p.y.min(p.y + up.y * 1.05);
            let wet = bed.map_or_else(|| ground::surface(p.x, p.z, clock), |b| b.1) - low;
            if wet <= 0.0 {
                continue;
            }
            under += wet.min(1.05) / (rows * 2.0);
            let at = p + up * (0.4 * wet.min(1.05));
            let v = self.linear_velocity + self.angular_velocity.cross(at - com);
            // Only the ends meet the water head on, and only one side of it.
            let ahead = if (v.dot(fwd) > 0.0) == (z < 0.0) { 1.5 } else { 0.5 };
            let (rise, d) = ground::float(wet, width * length, width * ahead / rows, length * 0.5, weight, self.filled, (v.dot(fwd), v.dot(right), v.dot(up)));
            let push = fwd * d[0] + right * d[1] + up * d[2];
            lift += rise;
            // The water holds the car up by its middle, so it stays the right way up. A sealed
            // hull is fuller at its heavy end, so it floats nearly level.
            lift_turn += (p + up * (0.6 * wet.min(1.05)) - fwd * (0.85 * self.center_of_mass.z) - com).cross(DVec3::Y * rise);
            drag += push;
            drag_turn += (at - com).cross(push);
        }
        let ease = (ground::MOST_DRAG * t.mass / drag.length().max(1.0)).min(1.0);
        self.force += DVec3::Y * lift + drag * ease;
        // The bow rides up on the wave it makes, which takes most of the pull to dive.
        self.torque += lift_turn + drag_turn * (0.3 * ease);
        self.afloat = under / 1.05;
        self.filled = ground::fill(self.filled, under, delta);
    }

    pub fn ride_multipliers(&self) -> (f64, f64) {
        let s = self.tuning.aero_ride_sensitivity;
        if s <= 0.0 {
            return (1.0, 1.0);
        }
        let (ref_front, ref_rear) = self.tuning.ride_reference();
        let dh_front = (self.wheels[0].compression + self.wheels[1].compression) * 0.5 - ref_front;
        let dh_rear = (self.wheels[2].compression + self.wheels[3].compression) * 0.5 - ref_rear;
        let front = if dh_front <= FRONT_STALL {
            FRONT_HEIGHT_GAIN * dh_front
        } else {
            FRONT_HEIGHT_GAIN * FRONT_STALL - FRONT_STALL_DROP * (dh_front - FRONT_STALL)
        };
        let rear = REAR_HEIGHT_GAIN * dh_rear;
        ((1.0 + s * front).clamp(0.7, 1.15), (1.0 + s * rear).clamp(0.75, 1.15))
    }

    pub fn integrate(&mut self, delta: f64) {
        let com = self.com_global();
        let r = DMat3::from_quat(self.rotation);
        let inv_world = r * self.inverse_inertia * r.transpose();
        self.linear_velocity += delta * (self.force / self.tuning.mass + GRAVITY);
        self.angular_velocity += delta * (inv_world * self.torque);
        let lv = self.linear_velocity.length();
        if lv > MAX_LINEAR_VELOCITY {
            self.linear_velocity *= MAX_LINEAR_VELOCITY / lv;
        }
        let av = self.angular_velocity.length();
        if av > MAX_ANGULAR_VELOCITY {
            self.angular_velocity *= MAX_ANGULAR_VELOCITY / av;
        }
        let new_com = com + self.linear_velocity * delta;
        let rot_step = self.angular_velocity * delta;
        let len = rot_step.length();
        if len > 1e-6 {
            self.rotation = (DQuat::from_axis_angle(rot_step / len, len) * self.rotation).normalize();
        }
        self.position = new_com - self.rotation * self.center_of_mass;
        self.force = DVec3::ZERO;
        self.torque = DVec3::ZERO;
    }

    fn update_steering(&mut self, delta: f64, vel: DVec3, fwd: DVec3, right: DVec3) {
        let t = &self.tuning;
        let spd = vel.length();
        let lock = lerp(t.max_steer_deg, t.high_speed_steer_deg, (spd / t.steer_speed_ref).clamp(0.0, 1.0)).to_radians();
        let vf = vel.dot(fwd);
        let vr = vel.dot(right);
        self.body_slip = if spd > 3.0 { vr.atan2(vf.abs()) } else { 0.0 };
        let mut target = self.input_steer * lock;
        if vf > 0.0 {
            target += t.countersteer_assist * ((spd - 5.0) / 10.0).clamp(0.0, 1.0) * self.body_slip;
        }
        let max_lock = t.max_steer_deg.to_radians();
        target = target.clamp(-max_lock, max_lock);
        // Sand and water push back against the front wheels, so they answer late.
        let heavy = self.wheels[..2].iter().map(|w| 2.0 * w.footing.loose() + 3.0 * smoothstep(0.05, 0.5, w.depth)).sum::<f64>() * 0.5;
        let smoothing = t.steer_smoothing.max(0.001) * (1.0 + heavy);
        self.steer_angle = lerp(self.steer_angle, target, 1.0 - (-delta / smoothing).exp());
    }

    fn ratio(&self) -> f64 {
        if self.gear < 0 {
            return -self.tuning.reverse_ratio;
        }
        let r = &self.tuning.gear_ratios;
        r[((self.gear - 1).max(0) as usize).min(r.len() - 1)]
    }

    pub fn wheel_rpm(&self) -> f64 {
        let driven_spin = (self.wheels[2].spin + self.wheels[3].spin) * 0.5;
        driven_spin * self.ratio() * self.tuning.final_drive * 60.0 / TAU
    }

    fn pedals(&self) -> (f64, f64) {
        if self.gear < 0 {
            (self.input_brake, self.input_throttle)
        } else {
            (self.input_throttle, self.input_brake)
        }
    }

    fn update_gearbox(&mut self, delta: f64) {
        self.shifting = (self.shifting - delta).max(0.0);
        self.since_shift += delta;
        let stopped = self.speed.abs() * 3.6 < self.tuning.reverse_engage_kmh;
        if self.hold {
            self.gear = 1;
            self.reverse_timer = 0.0;
            return;
        }
        // Holding the brake at a standstill selects reverse, but only on
        // ground that is roughly level: stopped on a wall or upside down (the
        // Roadster on its fans) the brake has to keep holding the car.
        let level = self.up().y > REVERSE_MAX_TILT_COS;
        if self.gear >= 1 && stopped && level && self.input_brake > 0.3 && self.input_throttle < 0.05 {
            self.reverse_timer += delta;
            if self.reverse_timer > 0.35 {
                self.gear = -1;
                self.reverse_timer = 0.0;
            }
            return;
        }
        if self.gear == -1 && stopped && self.input_throttle > 0.3 && self.input_brake < 0.05 {
            self.reverse_timer += delta;
            if self.reverse_timer > 0.2 {
                self.gear = 1;
                self.reverse_timer = 0.0;
            }
            return;
        }
        self.reverse_timer = 0.0;
        if self.gear < 1 || self.shifting > 0.0 {
            return;
        }
        let t = &self.tuning;
        let road_rpm = self.speed.abs() / t.wheel_radius_rear * self.ratio() * t.final_drive * 60.0 / TAU;
        let rpm = self.wheel_rpm().min(road_rpm * 1.08);
        let n = t.gear_ratios.len() as i32;
        if rpm > t.shift_up_rpm && self.gear < n {
            self.gear += 1;
            self.shifting = t.shift_time;
            self.since_shift = 0.0;
            self.shift_count += 1;
            self.last_shift_up = true;
        } else if self.gear > 1 && self.since_shift > 1.0 {
            let down_rpm = t.shift_down_rpm * if self.input_throttle > 0.8 { 1.25 } else { 1.0 };
            let g = self.gear as usize;
            let next_rpm = rpm * t.gear_ratios[g - 2] / t.gear_ratios[g - 1];
            if rpm < down_rpm && next_rpm < t.shift_up_rpm * 0.85 {
                self.gear -= 1;
                self.shifting = t.shift_time * 0.7;
                self.since_shift = 0.0;
                self.shift_count += 1;
                self.last_shift_up = false;
            }
        }
    }

    fn update_suspension(&mut self, delta: f64, up: DVec3, track: Option<&Track>, land: Option<&Frontier>) {
        let max_c = self.tuning.max_compression;
        let speed = self.linear_velocity.length();
        self.clock += delta;
        // Water lies over the land's low ground, never over the circuit's.
        let (bed, clock) = (self.bed, self.clock);
        let level = |p: DVec3| match bed {
            Some((_, water)) => water,
            None => land.map_or(f64::NEG_INFINITY, |_| ground::surface(p.x, p.z, clock)),
        };
        for i in 0..4 {
            let reach = self.tuning.rest_length + self.wheels[i].radius;
            let origin = self.to_global(self.wheels[i].mount);
            let external = self.ground_hits.map(|h| h[i]);
            let w = &mut self.wheels[i];
            w.prev_compression = w.compression;
            let hit = match external {
                Some(h) => h,
                None => match track.filter(|t| t.terrain.is_some()) {
                    Some(t) => t.ground_ray(origin, -up, reach),
                    None => {
                        let d = if up.y > 1e-6 && origin.y >= 0.0 { origin.y / up.y } else { f64::INFINITY };
                        if d > reach {
                            None
                        } else {
                            let mut c = origin - up * d;
                            c.y = 0.0;
                            Some((c, DVec3::Y))
                        }
                    }
                },
            };
            let Some((contact, normal)) = hit else {
                w.grounded = false;
                w.compression = 0.0;
                let foot = origin - up * reach;
                w.depth = (level(foot) - foot.y).max(0.0);
                continue;
            };
            w.footing = match bed {
                Some((footing, _)) => footing,
                None => land.map_or(Footing::NONE, |l| l.footing(contact.x, contact.z, contact.y - WATER)),
            };
            w.depth = (level(contact) - contact.y).max(0.0);
            // A wet day packs the sand too.
            if self.wet {
                w.footing.damp = w.footing.damp.max(0.6);
            }
            w.dug = w.footing.dig(w.dug, w.spin * w.radius - self.speed, speed, delta);
            w.sunk = move_toward(w.sunk, w.footing.sink(speed) + w.dug, 0.3 * delta);
            w.grounded = true;
            w.contact = contact;
            w.normal = normal;
            let limit = self.tuning.bump_stop(w.front).map_or(max_c + 0.06, |stop| stop.min(max_c + 0.06));
            w.compression = (reach - (origin - w.contact).dot(up) - w.sunk).clamp(0.0, limit);
        }
        let t = &self.tuning;
        let com = self.position + self.rotation * self.center_of_mass;
        let mut force_sum = DVec3::ZERO;
        let mut torque_sum = DVec3::ZERO;
        for (li, ri) in [(0usize, 1usize), (2, 3)] {
            let front = self.wheels[li].front;
            let bar = if front { t.anti_roll_front } else { t.anti_roll_rear } * (self.wheels[li].compression - self.wheels[ri].compression);
            for wi in [li, ri] {
                if !self.wheels[wi].grounded {
                    self.wheels[wi].load = 0.0;
                    continue;
                }
                let w = &mut self.wheels[wi];
                let k = if w.front { t.spring_front } else { t.spring_rear };
                let rate = (w.compression - w.prev_compression) / delta;
                w.compression_rate = rate;
                let mut force = k * w.compression + if rate > 0.0 { t.damper_bump } else { t.damper_rebound } * rate;
                if w.compression > t.max_compression {
                    force += k * 12.0 * (w.compression - t.max_compression);
                }
                // Bump stop: a stiff rubber over the last BUMP_RUBBER of travel,
                // then the hard stop (compression is clamped there), so a heavy
                // load (the loop, the fans) can't push the wheel into the body.
                if let Some(stop) = t.bump_stop(w.front) {
                    let into = w.compression - (stop - BUMP_RUBBER);
                    if into > 0.0 {
                        force += k * BUMP_GAIN * into;
                    }
                }
                force += if w.left { bar } else { -bar };
                w.load = force.max(0.0);
                let f = up * w.load;
                force_sum += f;
                torque_sum += (w.contact - com).cross(f);
            }
        }
        self.force += force_sum;
        self.torque += torque_sum;
    }

    fn vectoring(&self) -> f64 {
        let t = &self.tuning;
        if t.torque_vectoring <= 0.0 || self.gear < 1 || self.speed < 3.0 {
            return 0.0;
        }
        let load: f64 = self.wheels.iter().map(|w| w.load).sum();
        let mu = t.tire_grip * (load.max(400.0) / 4.0 / NOMINAL_LOAD).powf(t.load_sensitivity - 1.0);
        let max_yaw = mu * 0.8 * load / t.mass / self.speed;
        let target = (-self.speed * self.steer_angle.tan() / t.wheelbase).clamp(-max_yaw, max_yaw);
        let actual = self.angular_velocity.dot(self.up());
        let error = actual - target;
        let gain = if error * actual > 0.0 { t.torque_vectoring } else { t.torque_vectoring * 0.3 };
        (error * gain).clamp(-1.0, 1.0)
    }

    /// A rear wheel hangs in the air out in the country, where the ground is never even.
    fn hanging(&self) -> bool {
        (!self.wheels[2].grounded || !self.wheels[3].grounded) && self.land.as_ref().is_some_and(|l| l.distance(self.position.x, self.position.z) > 0.0)
    }

    fn update_drivetrain(&mut self) {
        // Pushed apart in the air, the rear wheels would throw the car round as it lands.
        let vectoring = if self.hanging() { 0.0 } else { self.vectoring() };
        let (throttle, mut brake) = self.pedals();
        let wheel_rpm = self.wheel_rpm().abs();
        let ratio = self.ratio();
        let t = &self.tuning;
        if self.hold {
            brake = 1.0;
        }
        let clutch_rpm = lerp(t.idle_rpm, t.launch_rpm, throttle);
        self.engine_rpm = wheel_rpm.max(clutch_rpm).min(t.redline_rpm * 1.02);
        self.limiter = wheel_rpm >= t.redline_rpm;
        let mut torque = 0.0;
        if self.hold {
            self.limiter = false;
        } else if self.shifting <= 0.0 && !self.limiter {
            if throttle > 0.01 {
                torque = torque_at(t, self.engine_rpm) * throttle;
            } else if wheel_rpm > t.idle_rpm {
                torque = -t.engine_braking * (wheel_rpm / t.redline_rpm).clamp(0.0, 1.0);
            }
        }
        self.engine_load = torque / t.peak_torque;
        let wade = ground::wade_power(0.5 * (self.wheels[2].depth + self.wheels[3].depth));
        let axle_torque = torque * ratio * t.final_drive * t.drivetrain_efficiency * wade;
        if t.torque_vectoring > 0.0 {
            let cap = t.peak_torque * ratio.abs() * t.final_drive * t.drivetrain_efficiency * 0.5;
            let shift = vectoring * cap * throttle * (1.0 - brake);
            self.wheels[2].drive_torque = (axle_torque * 0.5 + shift).clamp(-cap, cap);
            self.wheels[3].drive_torque = (axle_torque * 0.5 - shift).clamp(-cap, cap);
        } else {
            let lock_limit = t.lsd_preload + axle_torque.abs() * 0.5;
            let lock = ((self.wheels[2].spin - self.wheels[3].spin) * t.lsd_stiffness).clamp(-lock_limit, lock_limit);
            self.wheels[2].drive_torque = axle_torque * 0.5 - lock;
            self.wheels[3].drive_torque = axle_torque * 0.5 + lock;
        }
        self.tc_active = false;
        self.abs_active = false;
        let direction = ratio.signum();
        let tc_on = t.tc_enabled > 0.5 && self.speed.abs() * 3.6 > t.tc_min_speed;
        for w in self.wheels.iter_mut() {
            // Loose sand moves long before it grips, so the electronics allow more slip.
            let give = w.footing.give() * (1.0 + 2.2 * w.footing.loose());
            let (usage, slip_ratio) = (w.grip_usage / (1.0 + 2.2 * w.footing.loose()), w.slip_ratio / give);
            if w.driven {
                let pushing = w.drive_torque * direction > 0.0 && slip_ratio * direction > t.peak_slip_ratio * 0.3;
                let spinning = pushing && (slip_ratio * direction > t.peak_slip_ratio * t.tc_slip_limit || usage > t.tc_slip_limit);
                w.tc_cut = move_toward(w.tc_cut, if spinning && tc_on { 1.0 } else { 0.0 }, if spinning { 0.12 } else { 0.05 });
                w.drive_torque *= 1.0 - 0.85 * w.tc_cut;
                self.tc_active = self.tc_active || w.tc_cut > 0.1;
            }
            let share = if w.front { t.brake_bias_front } else { 1.0 - t.brake_bias_front };
            let locking = slip_ratio.abs() > t.peak_slip_ratio * 1.3 && brake > 0.05;
            w.abs_cut = move_toward(w.abs_cut, if locking && t.abs_enabled > 0.5 { 1.0 } else { 0.0 }, if locking { 0.25 } else { 0.08 });
            w.brake_torque = t.brake_torque * share * 0.5 * brake * (1.0 - 0.75 * w.abs_cut);
            self.abs_active = self.abs_active || w.abs_cut > 0.1;
        }
    }

    fn update_tires(&mut self, delta: f64, up: DVec3, fwd_body: DVec3, vel: DVec3, track: Option<&Track>) {
        let t = &self.tuning;
        let com = self.position + self.rotation * self.center_of_mass;
        let mut force_sum = DVec3::ZERO;
        let mut torque_sum = DVec3::ZERO;
        let peak_angle_tan = t.peak_slip_angle_deg.to_radians().tan();
        let a = delta / WHEEL_INERTIA;
        let ang = self.angular_velocity;
        let steer_angle = self.steer_angle;
        let rear_steer = t.rear_steer(steer_angle, self.speed);
        for w in self.wheels.iter_mut() {
            let radius = w.radius;
            let rolling = t.rolling_resistance + rolling_of(w.surface_kind);
            // Churning water holds a wheel back.
            let resist = w.brake_torque + rolling * w.load * radius + 14.0 * w.depth.min(0.6) * w.spin.abs();
            w.fx = 0.0;
            w.fy = 0.0;
            if !w.grounded || w.load <= 0.0 {
                let un = w.spin + a * w.drive_torque;
                w.spin = resisted_spin(un, w.spin + a * (w.drive_torque - signf(un) * resist));
                w.slip_ratio = 0.0;
                w.slip_angle = 0.0;
                w.grip_usage = 0.0;
                if w.depth > 0.0 {
                    // Afloat, a turning wheel paddles.
                    let steer = if w.front { steer_angle } else { rear_steer };
                    let heading = DQuat::from_axis_angle(up, -steer) * fwd_body;
                    let slide = w.spin * radius - vel.dot(heading);
                    let force = heading * (60.0 * slide).clamp(-450.0, 450.0) * (w.depth / 0.4).min(1.0);
                    force_sum += force;
                    torque_sum += (self.position + self.rotation * w.mount - com).cross(force);
                }
                continue;
            }
            let steer = if w.front { steer_angle } else { rear_steer };
            let heading = DQuat::from_axis_angle(up, -steer) * fwd_body;
            let n = w.normal;
            let f = (heading - n * heading.dot(n)).normalize();
            let right = f.cross(n);
            let v = vel + ang.cross(w.contact - com);
            let vx = v.dot(f);
            let vy = v.dot(right);
            let floor_v = vx.abs().max(t.low_speed_slip_floor);
            let tread_grip = if let Some(tr) = track {
                w.track_hint = tr.nearest(w.contact, w.track_hint);
                let width = if w.front { t.wheel_width_front } else { t.wheel_width_rear };
                let (kind, grip) = tr.tire_surface(w.contact, w.track_hint as usize, right, width, self.wet);
                let kind = if w.footing.sand > 0.5 { Surface::Sand } else { kind };
                w.surface_kind = kind;
                // Surface telemetry identifies excursions. The planner already
                // accounts for weather in its braking and cornering limits.
                w.surface = grip_of(kind);
                grip
            } else {
                w.surface
            };
            let speed = vel.length();
            let tread_grip = w.footing.grip(tread_grip) * ground::wade_grip(w.depth, speed);
            // Sand has no sharp peak to fall off, and needs much more slip to reach it.
            let give = w.footing.give();
            let (peak_slip, peak_tan) = (t.peak_slip_ratio * give, peak_angle_tan * give);
            let falloff = lerp(t.tire_falloff, 1.2, w.footing.loose());
            let mut grip = t.tire_grip * if w.front { 1.0 } else { t.rear_grip_scale } * tread_grip;
            grip *= (w.load.max(100.0) / NOMINAL_LOAD).powf(t.load_sensitivity - 1.0);
            let fmax = grip * w.load;
            let sy = (vy / floor_v) / peak_tan;
            let sx_prev = ((w.spin * radius - vx) / floor_v) / peak_slip;
            let gain_prev = tire_gain(falloff, (sx_prev * sx_prev + sy * sy).sqrt());
            let stiffness = fmax * gain_prev / peak_slip;
            let c = stiffness * radius / floor_v;
            let denom = 1.0 + a * c * radius;
            let unresisted = (w.spin + a * (w.drive_torque + c * vx)) / denom;
            let resisted = (w.spin + a * (w.drive_torque - signf(unresisted) * resist + c * vx)) / denom;
            w.spin = resisted_spin(unresisted, resisted);
            let sx = ((w.spin * radius - vx) / floor_v) / peak_slip;
            let s = (sx * sx + sy * sy).sqrt();
            let gain = fmax * tire_gain(falloff, s);
            w.fx = gain * sx;
            w.fy = -gain * sy;
            w.slip_ratio = sx * peak_slip;
            w.slip_angle = (vy / floor_v).atan();
            w.grip_usage = s;
            let mut force = f * w.fx + right * w.fy;
            let planar = v - n * v.dot(n);
            let sp = planar.length();
            let sinkage = sinkage_of(w.surface_kind, sp);
            if sinkage > 0.0 && sp > 1e-3 {
                force -= planar / sp * (w.load * sinkage);
            }
            if (w.footing.sand + w.footing.shingle + w.depth) > 0.0 && sp > 1e-3 {
                let plough = w.load * w.footing.drag(w.sunk, w.dug, sp) * (sp / 0.8).min(1.0);
                let width = if w.front { t.wheel_width_front } else { t.wheel_width_rear };
                force -= planar / sp * (plough + ground::wheel_drag(width, w.depth, sp));
            }
            force_sum += force;
            torque_sum += (w.contact - com).cross(force);
        }
        self.force += force_sum;
        self.torque += torque_sum;
    }
}

pub fn tire_gain(falloff: f64, s: f64) -> f64 {
    let b = (PI / (2.0 * falloff)).tan();
    if s < 1e-4 {
        return falloff * b;
    }
    (falloff * (b * s).atan()).sin() / s
}

fn resisted_spin(unresisted: f64, resisted: f64) -> f64 {
    if signf(resisted) != signf(unresisted) {
        return 0.0;
    }
    resisted
}
