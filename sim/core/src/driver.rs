use crate::car::{Car, WAKE_FRONT_LOSS, WAKE_REAR_LOSS};
use crate::limits::clampf;
use crate::line::{signf, wrapf, RacingLine, DELTAS, STATION, ZERO_LANE};
use crate::race::{Competitor, DRAFT};
use crate::rng::Rng;
use crate::skill::AiSkill;
use crate::track::{wrapi as wrap_idx, HALF_WIDTH};
use crate::tuning::{lerp, move_toward, torque_at};
use glam::{DVec2, DVec3};
use std::f64::consts::PI;
use std::sync::Arc;

pub const CAR_LENGTH: f64 = 4.6;
pub const CAR_WIDTH: f64 = 1.9;
pub const HORIZON_TIME: f64 = 3.0;
pub const MIN_HORIZON: f64 = 70.0;
pub const MAX_HORIZON: f64 = 190.0;
pub const EXTEND: usize = 30;
pub const COLLIDE_COST: f64 = 6.0;
pub const CORE_COST: f64 = 60.0;
pub const LAT_COST: f64 = 0.012;
pub const KEEP_COST: f64 = 0.03;
pub const DEFEND_COST: f64 = 0.05;
/// Mistakes and defending are rolled within this distance of the corner, once a lap.
const ROLL_RANGE: f64 = 200.0;
pub const STUCK_TIME: f64 = 3.0;
pub const YIELD_COST: f64 = 0.06;
pub const BLEND_TIME: f64 = 0.3;
pub const PUSH: f64 = 1.02;
pub const PASS_BONUS: f64 = 0.25;
pub const TRAFFIC_MARGIN: f64 = 0.97;
pub const FIRST_LAP_GRIP: f64 = 0.97;
pub const FIRST_LAP_BRAKE: f64 = 1.0;
pub const THROTTLE_APPLY: f64 = 6.0;
pub const THROTTLE_RELEASE: f64 = 30.0;
pub const BRAKE_APPLY: f64 = 15.0;
pub const BRAKE_APPLY_URGENT: f64 = 30.0;
pub const BRAKE_RELEASE: f64 = 20.0;
pub const URGENT_DECEL: f64 = 8.0;
pub const PEDAL_OFF: f64 = 0.02;
pub const BRAKE_EXIT: f64 = 0.05;
pub const FOLLOW_FULL: f64 = 0.3;
pub const FOLLOW_FADE: f64 = 0.8;
pub const FOLLOW_RELAX: f64 = 15.0;
/// Speed in m/s above which the steering follows the path more gently.
const OMEGA_REF_SPEED: f64 = 14.0;
const MAX_STATIONS: usize = 24;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    Race,
    Cooldown,
}

pub struct RaceView<'a> {
    pub competitors: &'a [Competitor],
    pub drivers: &'a [Option<AiDriver>],
    pub race_clock: f64,
    pub racing: bool,
}

impl<'a> RaceView<'a> {
    fn driver(&self, id: usize) -> Option<&AiDriver> {
        self.drivers.get(id).and_then(|d| d.as_ref())
    }
}

pub struct Lattice<'a> {
    pub st_idx: &'a [usize],
    pub st_s: &'a [f64],
    pub arrival: &'a [f64],
    pub node_d: &'a [f64],
    pub node_ok: &'a [u8],
    pub node_cost: &'a [f64],
    pub cost: &'a [f64],
    pub from: &'a [i64],
    pub chosen: &'a [f64],
}

#[derive(Clone, Debug)]
pub struct AiDriver {
    pub me: usize,
    pub line: Arc<RacingLine>,
    pub skill: AiSkill,
    pub rng: Rng,

    pub plan_i0: i64,
    pub plan_len: usize,
    // Rewind saves at 30 Hz, several times per plan. Share plan and lattice
    // arrays until the next replan, including after restoring an older frame.
    pub plan_d: Arc<Vec<f64>>,
    pub plan_v: Arc<Vec<f64>>,
    pub plan_k: Arc<Vec<f64>>,
    pub plan_p: Arc<Vec<DVec2>>,
    pub plan_lane: usize,
    pub target_speed: f64,
    pub lateral_error: f64,
    pub following: Option<usize>,
    pub defend_side: i32,
    pub defend_apex: i64,
    pub mode: Mode,
    pub evading: f64,

    pub replan_timer: f64,
    pub steer: f64,
    pub corner_mod: Vec<f64>,
    pub mistake_zone: i64,
    pub mistake_kind: u32,
    pub rolled_zone: i64,
    /// Race progress when `rolled_zone` was rolled.
    pub rolled_at: f64,
    pub mistakes_made: u32,
    pub stuck: f64,
    pub attack_target: Option<usize>,
    pub behind_time: f64,
    pub defend_rolled: i64,
    /// Race progress when `defend_rolled` was rolled.
    pub defend_rolled_at: f64,
    pub last_resets: u32,
    pub last_crossings: i32,
    pub braking: bool,
    pub pedal_throttle: f64,
    pub pedal_brake: f64,
    pub evade_lift: bool,
    pub blend: f64,
    pub old_i0: i64,
    pub old_len: usize,
    pub old_d: Arc<Vec<f64>>,
    pub old_v: Arc<Vec<f64>>,
    pub old_k: Arc<Vec<f64>>,
    pub free_pace: f64,
    pub pass_side: i32,
    pub pass_apex: i64,
    pub passes_tried: u32,
    pub passes_done: u32,
    pub passes_aborted: u32,
    pub pass_cooldown: f64,
    pub car_yaw_rate: f64,
    pub rescue_requested: bool,
    pub plans_made: u64,
    pub lattice_slope: f64,
    pub lattice_x0: f64,
    pub lattice_s0: f64,
    pub lattice_v: f64,

    start_slope: f64,
    track_e: f64,
    track_psi: f64,
    cost: Arc<Vec<f64>>,
    from: Arc<Vec<i64>>,
    node_d: Arc<Vec<f64>>,
    node_ok: Arc<Vec<u8>>,
    node_cost: Arc<Vec<f64>>,
    st_idx: Arc<Vec<usize>>,
    st_s: Arc<Vec<f64>>,
    arrival: Arc<Vec<f64>>,
    chosen: Arc<Vec<f64>>,
    scratch: Scratch,
}

// Temporary path construction arrays have no state between replans.
#[derive(Debug, Default)]
struct Scratch {
    knots_k: Vec<i64>,
    knots_x: Vec<f64>,
    xbuf: Vec<f64>,
    xs: Vec<f64>,
    raw_k: Vec<f64>,
}

impl Clone for Scratch {
    fn clone(&self) -> Self {
        Self::default()
    }
}

impl AiDriver {
    pub fn setup(me: usize, competitor: &Competitor, skill: AiSkill, seed: u64, line: Arc<RacingLine>) -> AiDriver {
        let n_apex = line.apexes.len();
        let cap = MAX_STATIONS * DELTAS.len();
        let mut d = AiDriver {
            me,
            line,
            skill,
            rng: Rng::new(seed),
            plan_i0: -1,
            plan_len: 0,
            plan_d: Arc::new(Vec::new()),
            plan_v: Arc::new(Vec::new()),
            plan_k: Arc::new(Vec::new()),
            plan_p: Arc::new(Vec::new()),
            plan_lane: 5,
            target_speed: 0.0,
            lateral_error: 0.0,
            following: None,
            defend_side: 0,
            defend_apex: -1,
            mode: Mode::Race,
            evading: 0.0,
            replan_timer: 0.0,
            steer: 0.0,
            corner_mod: vec![0.0; n_apex],
            mistake_zone: -1,
            mistake_kind: 0,
            rolled_zone: -1,
            rolled_at: 0.0,
            mistakes_made: 0,
            stuck: 0.0,
            attack_target: None,
            behind_time: 0.0,
            defend_rolled: -1,
            defend_rolled_at: 0.0,
            last_resets: 0,
            last_crossings: 0,
            braking: false,
            pedal_throttle: 0.0,
            pedal_brake: 0.0,
            evade_lift: false,
            blend: 1.0,
            old_i0: -1,
            old_len: 0,
            old_d: Arc::new(Vec::new()),
            old_v: Arc::new(Vec::new()),
            old_k: Arc::new(Vec::new()),
            free_pace: 1.0,
            pass_side: 0,
            pass_apex: -1,
            passes_tried: 0,
            passes_done: 0,
            passes_aborted: 0,
            pass_cooldown: 0.0,
            car_yaw_rate: 0.0,
            rescue_requested: false,
            plans_made: 0,
            lattice_slope: 0.0,
            lattice_x0: 0.0,
            lattice_s0: 0.0,
            lattice_v: 0.0,
            start_slope: f64::NAN,
            track_e: 0.0,
            track_psi: 0.0,
            cost: Arc::new(Vec::with_capacity(cap)),
            from: Arc::new(Vec::with_capacity(cap)),
            node_d: Arc::new(Vec::with_capacity(cap)),
            node_ok: Arc::new(Vec::with_capacity(cap)),
            node_cost: Arc::new(Vec::with_capacity(cap)),
            st_idx: Arc::new(Vec::with_capacity(MAX_STATIONS)),
            st_s: Arc::new(Vec::with_capacity(MAX_STATIONS)),
            arrival: Arc::new(Vec::with_capacity(MAX_STATIONS)),
            chosen: Arc::new(Vec::with_capacity(MAX_STATIONS)),
            scratch: Scratch {
                knots_k: Vec::with_capacity(MAX_STATIONS + 1),
                knots_x: Vec::with_capacity(MAX_STATIONS + 1),
                ..Scratch::default()
            },
        };
        d.reroll_corners();
        d.replan_timer = d.rng.randf() * d.skill.replan;
        d.free_pace = d.skill.mu.sqrt();
        d.last_resets = competitor.resets;
        d.last_crossings = competitor.crossings;
        d
    }

    pub fn lattice(&self) -> Lattice<'_> {
        Lattice {
            st_idx: &self.st_idx,
            st_s: &self.st_s,
            arrival: &self.arrival,
            node_d: &self.node_d,
            node_ok: &self.node_ok,
            node_cost: &self.node_cost,
            cost: &self.cost,
            from: &self.from,
            chosen: &self.chosen,
        }
    }

    pub fn reroll_corners(&mut self) {
        for a in 0..self.corner_mod.len() {
            let base = if a < self.skill.corner_speed.len() { self.skill.corner_speed[a] } else { 1.0 };
            self.corner_mod[a] = base * (1.0 + self.rng.randfn(0.0, self.skill.noise));
        }
        self.mistake_zone = -1;
    }

    /// Rolls the corners again, keeping what was rolled just before the line for a corner
    /// still ahead. The first corner is ahead at every crossing, so its roll from the last
    /// lap must not pass for a new one.
    fn new_lap(&mut self, s: f64, progress: f64) {
        let line = self.line.clone();
        let keep = |rolled_at: f64, apex: usize| progress - rolled_at < ROLL_RANGE && line.ds_ahead(s, line.s_at[apex]) < ROLL_RANGE;
        let mistake = self.mistake_zone;
        self.reroll_corners();
        if self.rolled_zone >= 0 && keep(self.rolled_at, line.apexes[self.rolled_zone as usize]) {
            if mistake == self.rolled_zone {
                self.mistake_zone = mistake;
            }
        } else {
            self.rolled_zone = -1;
        }
        if self.defend_rolled >= 0 && !keep(self.defend_rolled_at, self.defend_rolled as usize) {
            self.defend_rolled = -1;
        }
    }

    pub fn physics_process(&mut self, delta: f64, car: &mut Car, view: &RaceView) {
        self.rescue_requested = false;
        let me = &view.competitors[self.me];
        if me.idx < 0 {
            return;
        }
        if me.resets != self.last_resets {
            self.last_resets = me.resets;
            self.plan_i0 = -1;
            self.old_i0 = -1;
            self.pedal_throttle = 0.0;
            self.pedal_brake = 0.0;
        }
        if me.crossings != self.last_crossings {
            self.last_crossings = me.crossings;
            self.new_lap(me.s, me.progress);
        }
        self.blend = (self.blend + delta / BLEND_TIME).min(1.0);
        self.track_free_pace(delta, view);
        self.replan_timer -= delta;
        if self.replan_timer <= 0.0 || self.plan_i0 < 0 {
            // recover() forces a replan every tick, which must not push the next regular one back.
            self.replan_timer = (self.replan_timer + self.skill.replan).min(self.skill.replan * 2.0);
            self.update_attack(self.skill.replan, car, view);
            self.plan(car, view);
        }
        if !self.recover(delta, car, view) {
            self.drive(delta, car, view);
        }
        self.watch_stuck(delta, car, view);
    }

    /// Where `s` falls in a plan of `len` samples starting at line sample `i0`.
    fn plan_lookup(&self, i0: i64, len: usize, s: f64) -> Option<(usize, f64)> {
        if i0 < 0 {
            return None;
        }
        let line = &*self.line;
        let i = line.index_at(s);
        let k = (i as i64 - i0 + line.n as i64) % line.n as i64;
        if k >= len as i64 - 1 {
            return None;
        }
        let u = clampf((wrapf(s, 0.0, line.length) - line.s_at[i]) / line.seg[i].max(0.01), 0.0, 1.0);
        Some((k as usize, u))
    }

    pub fn planned_d(&self, s: f64) -> f64 {
        self.plan_value(&self.plan_d, s, f64::NAN)
    }

    pub fn plan_value(&self, arr: &[f64], s: f64, fallback: f64) -> f64 {
        match self.plan_lookup(self.plan_i0, self.plan_len, s) {
            Some((k, u)) => lerp(arr[k], arr[k + 1], u),
            None => fallback,
        }
    }

    fn pv(&self, arr: &[f64], old: &[f64], s: f64, fallback: f64) -> f64 {
        let now = self.plan_value(arr, s, fallback);
        if self.blend >= 1.0 {
            return now;
        }
        match self.plan_lookup(self.old_i0, self.old_len, s) {
            Some((k, u)) => lerp(lerp(old[k], old[k + 1], u), now, self.blend),
            None => now,
        }
    }

    fn track_plan(&mut self, pos: DVec2, vel: DVec2, s: f64) -> bool {
        if self.plan_i0 < 0 || self.plan_p.len() < 3 {
            return false;
        }
        let line = &*self.line;
        let guess = (line.index_at(s) as i64 - self.plan_i0 + line.n as i64) % line.n as i64;
        if guess >= self.plan_len as i64 - 1 {
            return false;
        }
        let pp = &self.plan_p;
        let lo = (guess - 10).max(0) as usize;
        let hi = (guess + 10).min(pp.len() as i64 - 2) as usize;
        let mut best = f64::INFINITY;
        let mut best_k: i64 = -1;
        let mut best_u = 0.0;
        for k in lo..=hi {
            let a = pp[k];
            let b = pp[k + 1];
            let ab = b - a;
            let len2 = ab.length_squared();
            if len2 < 1e-6 {
                continue;
            }
            let u = clampf((pos - a).dot(ab) / len2, 0.0, 1.0);
            let dist = pos.distance_squared(a + ab * u);
            if dist < best {
                best = dist;
                best_k = k as i64;
                best_u = u;
            }
        }
        if best_k < 0 || best > 64.0 {
            return false;
        }
        let bk = best_k as usize;
        let last = pp.len() - 1;
        let t0 = (pp[bk + 1] - pp[bk.saturating_sub(1)]).normalize_or_zero();
        let t1 = (pp[(bk + 2).min(last)] - pp[bk]).normalize_or_zero();
        let t = t0.lerp(t1, best_u).normalize_or_zero();
        let right = DVec2::new(-t.y, t.x);
        let foot = pp[bk].lerp(pp[bk + 1], best_u);
        self.track_e = (pos - foot).dot(right);
        self.track_psi = if vel.length() > 1.0 { vel.dot(right).atan2(vel.dot(t).max(0.5)) } else { 0.0 };
        true
    }

    fn plan(&mut self, car: &Car, view: &RaceView) {
        let line = self.line.clone();
        let me = &view.competitors[self.me];
        let n = line.n;
        let v = car.linear_velocity.length();
        let i_car = wrap_idx(me.idx - 2, n);
        let s_car = me.s;
        let mut d_car = me.d;
        self.start_slope = f64::NAN;
        let held = self.planned_d(s_car);
        if !held.is_nan() {
            let w = clampf(((held - d_car).abs() - 0.4) / 1.2, 0.0, 1.0);
            let ahead = self.planned_d(s_car + 2.0);
            if !ahead.is_nan() && w < 0.5 {
                self.start_slope = (ahead - held) / 2.0;
            }
            d_car = lerp(held, d_car, w);
        }
        let lead = 3i64.max((v * 0.4 / 2.2).ceil() as i64);
        let first_station = ((i_car as i64 + lead) as f64 / STATION as f64).ceil() as i64;
        let horizon = clampf(v * HORIZON_TIME, MIN_HORIZON, MAX_HORIZON);
        let mut count = 0usize;
        let st_idx = Arc::make_mut(&mut self.st_idx);
        let st_s = Arc::make_mut(&mut self.st_s);
        let node_d = Arc::make_mut(&mut self.node_d);
        let node_ok = Arc::make_mut(&mut self.node_ok);
        st_idx.clear();
        st_s.clear();
        let mut st = first_station;
        loop {
            let idx = wrap_idx(st * STATION as i64, n);
            let dist = line.ds_ahead(s_car, line.s_at[idx]);
            if count > 0 && dist > horizon {
                break;
            }
            st_idx.push(idx);
            st_s.push(line.s_at[idx]);
            count += 1;
            st += 1;
            if count >= MAX_STATIONS {
                break;
            }
        }
        let lanes = DELTAS.len();
        node_d.resize(count * lanes, 0.0);
        node_ok.resize(count * lanes, 0);
        let mut cost_buf = std::mem::take(&mut self.cost);
        let cost = Arc::make_mut(&mut cost_buf);
        cost.resize(count * lanes, 0.0);
        let mut from_buf = std::mem::take(&mut self.from);
        let from = Arc::make_mut(&mut from_buf);
        from.resize(count * lanes, 0);
        for k in 0..count {
            let idx = st_idx[k];
            for j in 0..lanes {
                node_d[k * lanes + j] = line.lane_d[j][idx];
                node_ok[k * lanes + j] = line.lane_ok[j][idx];
            }
        }
        let mut nc_buf = std::mem::take(&mut self.node_cost);
        let nc = Arc::make_mut(&mut nc_buf);
        nc.clear();
        nc.resize(count * lanes, 0.0);
        for k in 0..count {
            let station = (self.st_idx[k] / STATION) % line.stations;
            for j in 0..lanes {
                let xo = (self.node_d[k * lanes + j] - line.line_d[self.st_idx[k]]).abs();
                nc[k * lanes + j] = line.station_loss[j][station].max(0.0) + xo * 0.004 + if k == count - 1 { xo * 0.02 } else { 0.0 };
            }
        }
        let rho_now = v / line.sample(&line.line_v, s_car).max(1.0);
        let mut rho_self = clampf(lerp(rho_now, self.free_pace, 0.5), 0.25, 1.2);
        if self.attack_target.is_some() {
            rho_self = clampf(rho_now.max(self.free_pace), 0.25, 1.2);
        }
        let t_car = line.time_at(s_car);
        let mut arrival_buf = std::mem::take(&mut self.arrival);
        let arrival = Arc::make_mut(&mut arrival_buf);
        arrival.clear();
        for k in 0..count {
            let mut dt = line.time_at(self.st_s[k]) - t_car;
            if dt < 0.0 {
                dt += line.lap_time;
            }
            arrival.push(dt / rho_self);
        }
        let braking_zone = self.in_braking_zone(v, view);
        let b_now = line.limits.braking(v) * self.skill.brake * 0.85;
        for k in 0..count {
            let dist = line.ds_ahead(s_car, self.st_s[k]);
            let reach = v * v - 2.0 * b_now * dist;
            let v_line = line.lane_v[ZERO_LANE][self.st_idx[k]];
            for j in 0..lanes {
                let vn = line.lane_v[j][self.st_idx[k]] * self.free_pace;
                if vn < v_line * self.free_pace && reach > vn * vn {
                    nc[k * lanes + j] += 1.5 * ((reach - vn * vn) / (vn * vn).max(1.0)).min(1.0);
                }
            }
        }
        if self.skill.racecraft {
            self.opponent_costs(nc, count, lanes, arrival, v, view);
            self.attack_costs(nc, count, lanes, car, view);
            self.yield_costs(nc, count, lanes, view);
        }
        self.defend_costs(nc, count, lanes, v, car, view);
        self.arrival = arrival_buf;
        let first_corner = self.first_corner(view);
        let slope = clampf(3.2 / v.max(1.0), 0.06, 0.35) * if first_corner { 0.5 } else { 1.0 };
        let closest0 = self.closest_lane(d_car, lanes);
        let x_car = d_car - line.sample(&line.line_d, s_car);
        self.plans_made += 1;
        self.lattice_slope = slope;
        self.lattice_x0 = x_car;
        self.lattice_s0 = s_car;
        self.lattice_v = v;
        for k in 0..count {
            let dist = if k == 0 { line.ds(s_car, self.st_s[k]) } else { line.ds(self.st_s[k - 1], self.st_s[k]) }.abs();
            let max_step = slope * dist + if k == 0 { 0.6 } else { 0.0 };
            let ld_k = line.line_d[self.st_idx[k]];
            let ld_prev = if k > 0 { line.line_d[self.st_idx[k - 1]] } else { 0.0 };
            for j in 0..lanes {
                let id = k * lanes + j;
                cost[id] = f64::INFINITY;
                from[id] = -1;
                if self.node_ok[id] == 0 {
                    continue;
                }
                let dj = self.node_d[id];
                let old = self.plan_value(&self.plan_d, self.st_s[k], dj);
                let keep = KEEP_COST * if braking_zone || first_corner { 10.0 } else { 1.0 } * (dj - old).abs() * (1.0 - k as f64 / count as f64);
                let base = nc[id] + keep;
                let xj = dj - ld_k;
                if k == 0 {
                    let step = (xj - x_car).abs();
                    if step <= max_step || j as i64 == closest0 {
                        cost[id] = base + LAT_COST * step + (step - max_step).max(0.0) * 2.0;
                    }
                    continue;
                }
                let mut best = f64::INFINITY;
                let mut best_from: i64 = -1;
                for i in 0..lanes {
                    let pid = (k - 1) * lanes + i;
                    let pc = cost[pid];
                    if pc == f64::INFINITY {
                        continue;
                    }
                    let step = (xj - (self.node_d[pid] - ld_prev)).abs();
                    if step > max_step {
                        continue;
                    }
                    let c = pc + LAT_COST * step;
                    if c < best {
                        best = c;
                        best_from = i as i64;
                    }
                }
                if best_from >= 0 {
                    cost[id] = best + base;
                    from[id] = best_from;
                }
            }
        }
        self.cost = cost_buf;
        self.from = from_buf;
        self.node_cost = nc_buf;
        let mut end_j: i64 = -1;
        let mut end_cost = f64::INFINITY;
        for back in 0..count {
            let k = count - 1 - back;
            for j in 0..lanes {
                if self.cost[k * lanes + j] < end_cost {
                    end_cost = self.cost[k * lanes + j];
                    end_j = j as i64;
                }
            }
            if end_j >= 0 {
                count = k + 1;
                break;
            }
        }
        if end_j < 0 {
            self.fallback_plan(i_car, d_car, car, view);
            return;
        }
        let mut chosen_buf = std::mem::take(&mut self.chosen);
        let chosen = Arc::make_mut(&mut chosen_buf);
        chosen.clear();
        chosen.resize(count, 0.0);
        let mut j = end_j;
        for back in 0..count {
            let k = count - 1 - back;
            chosen[k] = self.node_d[k * lanes + j as usize];
            if k > 0 {
                j = self.from[k * lanes + j as usize];
            }
        }
        self.plan_lane = end_j as usize;
        self.build_path(i_car, s_car, d_car, chosen, count, end_j as usize, car, view);
        self.chosen = chosen_buf;
    }

    pub fn first_corner(&self, view: &RaceView) -> bool {
        let me = &view.competitors[self.me];
        if me.crossings > 1 || view.race_clock > 40.0 || self.line.apexes.is_empty() {
            return false;
        }
        if me.crossings < 1 {
            return true;
        }
        me.s < self.line.s_at[self.line.apexes[0]] + 40.0
    }

    pub fn in_braking_zone(&self, v: f64, view: &RaceView) -> bool {
        let me = &view.competitors[self.me];
        let ahead = self.plan_value(&self.plan_v, me.s + (v * 1.5).max(20.0), v);
        ahead < v - 3.0
    }

    fn track_free_pace(&mut self, delta: f64, view: &RaceView) {
        let me = &view.competitors[self.me];
        if view.race_clock < 20.0 || me.pace <= 0.0 {
            return;
        }
        for (oi, o) in view.competitors.iter().enumerate() {
            if oi != self.me && o.idx >= 0 {
                let gap = self.line.ds(me.s, o.s);
                if gap > 0.0 && gap < 45.0 {
                    return;
                }
            }
        }
        self.free_pace = lerp(self.free_pace, me.pace, 1.0 - (-delta / 8.0).exp());
    }

    fn update_attack(&mut self, dt: f64, car: &Car, view: &RaceView) {
        if view.race_clock < 20.0 || self.first_corner(view) {
            self.attack_target = None;
            self.behind_time = 0.0;
            return;
        }
        let me = &view.competitors[self.me];
        let v = car.linear_velocity.length();
        let mut nearest: Option<usize> = None;
        let mut nearest_gap = f64::INFINITY;
        for (oi, o) in view.competitors.iter().enumerate() {
            if oi == self.me || o.idx < 0 || o.finished {
                continue;
            }
            let gap = self.line.ds(me.s, o.s);
            if gap <= 0.0 || gap > (v * 0.9).max(14.0) {
                continue;
            }
            if (o.d - me.d).abs() > 3.2 {
                continue;
            }
            if gap < nearest_gap {
                nearest_gap = gap;
                nearest = Some(oi);
            }
        }
        let Some(ni) = nearest else {
            self.behind_time = (self.behind_time - dt * 2.0).max(0.0);
            if self.behind_time <= 0.0 {
                self.attack_target = None;
            }
            return;
        };
        let no = &view.competitors[ni];
        let faster = self.free_pace > no.pace + 0.004 || self.target_speed > v + 1.5 || nearest_gap < v * 0.6;
        self.behind_time = if faster { self.behind_time + dt } else { (self.behind_time - dt).max(0.0) };
        if self.behind_time > lerp(3.0, 1.0, self.skill.aggression) {
            self.attack_target = Some(ni);
        } else if self.attack_target.is_some() && self.attack_target != Some(ni) {
            self.attack_target = None;
        }
    }

    fn attack_costs(&mut self, nc: &mut [f64], count: usize, lanes: usize, car: &Car, view: &RaceView) {
        let line = self.line.clone();
        let Some(ti) = self.attack_target.filter(|_| !line.apexes.is_empty()) else {
            self.pass_side = 0;
            return;
        };
        let me = &view.competitors[self.me];
        let o = &view.competitors[ti];
        let v = car.linear_velocity.length();
        let gap = line.ds(me.s, o.s);
        let zone = line.zone_of[o.idx as usize];
        let mut apex = line.apexes[zone];
        if line.ds(o.s, line.s_at[apex]) < 10.0 {
            apex = line.apexes[(zone + 1) % line.apexes.len()];
        }
        let to_apex = line.ds_ahead(me.s, line.s_at[apex]);
        let inside = if line.line_kappa[apex] > 0.0 { -1.0 } else { 1.0 };
        self.pass_cooldown = (self.pass_cooldown - self.skill.replan).max(0.0);
        let closing = me.v_s - o.v_s;
        let run = closing > 0.5 && gap < 3.0 + 0.35 * v;
        if self.pass_side == 0 && self.pass_cooldown <= 0.0 && view.race_clock > 25.0 && gap > 0.0 && to_apex > 60.0 && run {
            let room_inside = line.wmax - o.d * inside;
            self.pass_side = if room_inside > CAR_WIDTH + 1.4 { inside as i32 } else { -(inside as i32) };
            self.pass_apex = apex as i64;
            self.passes_tried += 1;
        }
        if self.pass_side == 0 {
            return;
        }
        let braking_point = to_apex < 45.0 + v * 0.9;
        if gap < -CAR_LENGTH - 1.0 {
            self.pass_side = 0;
            self.passes_done += 1;
            return;
        }
        if gap > (v * 1.2).max(25.0) || (braking_point && gap > CAR_LENGTH * 0.9) || self.pass_apex != apex as i64 {
            self.pass_side = 0;
            self.pass_cooldown = 2.5;
            self.passes_aborted += 1;
            return;
        }
        let side = self.pass_side as f64;
        let to_brake = to_apex - (45.0 + v * 0.9);
        let pull_out = to_brake < (v * 1.2).max(40.0) || gap - CAR_LENGTH < closing.max(0.0) * 1.2 + 1.5;
        if gap > CAR_LENGTH {
            let room_inside = line.wmax - o.d * inside;
            let room_other = line.wmax + o.d * inside;
            let mut want_side = if room_inside > CAR_WIDTH + 1.4 { inside as i32 } else { -(inside as i32) };
            if room_inside > CAR_WIDTH + 1.4 && room_other > room_inside + 2.0 {
                want_side = -(inside as i32);
            }
            self.pass_side = want_side;
        }
        let aggr = self.skill.aggression;
        for k in 0..count {
            let dss = line.ds(o.s, self.st_s[k]);
            if dss > 80.0 {
                break;
            }
            for j in 0..lanes {
                let id = k * lanes + j;
                let nd = self.node_d[id];
                let off = (nd - o.d) * side;
                if !pull_out {
                    if (nd - o.d).abs() < 1.2 && dss < 0.0 {
                        nc[id] -= PASS_BONUS * 0.4 * aggr;
                    }
                    continue;
                }
                if off > CAR_WIDTH + 0.9 {
                    nc[id] -= PASS_BONUS * aggr;
                } else if (nd - o.d).abs() < CAR_WIDTH + 0.6 && dss > -CAR_LENGTH {
                    nc[id] += PASS_BONUS * 0.6 * aggr;
                }
            }
        }
    }

    fn yield_costs(&self, nc: &mut [f64], count: usize, lanes: usize, view: &RaceView) {
        let line = &*self.line;
        let me = &view.competitors[self.me];
        for (oi, o) in view.competitors.iter().enumerate() {
            if oi == self.me || o.idx < 0 {
                continue;
            }
            let gap = line.ds(me.s, o.s);
            if gap > -2.0 || gap < -45.0 || o.progress - me.progress < line.length * 0.5 {
                continue;
            }
            for k in 0..count.min(8) {
                for j in 0..lanes {
                    if (self.node_d[k * lanes + j] - line.line_d[self.st_idx[k]]).abs() < 2.5 {
                        nc[k * lanes + j] += YIELD_COST;
                    }
                }
            }
        }
    }

    /// The usable lane closest to `d` at the first station.
    fn closest_lane(&self, d: f64, lanes: usize) -> i64 {
        let mut best: i64 = -1;
        let mut best_d = f64::INFINITY;
        for j in 0..lanes {
            if self.node_ok[j] == 0 {
                continue;
            }
            let dd = (self.node_d[j] - d).abs();
            if dd < best_d {
                best_d = dd;
                best = j as i64;
            }
        }
        best
    }

    fn opponent_costs(&self, nc: &mut [f64], count: usize, lanes: usize, arrival: &[f64], v: f64, view: &RaceView) {
        let line = &*self.line;
        let me = &view.competitors[self.me];
        let horizon_s = line.ds_ahead(me.s, self.st_s[count - 1]);
        let aggr_w = lerp(1.1, 0.92, self.skill.aggression);
        for (oi, o) in view.competitors.iter().enumerate() {
            if oi == self.me || o.idx < 0 {
                continue;
            }
            let gap = line.ds(me.s, o.s);
            if gap < -CAR_LENGTH - 1.5 || gap > horizon_s + 40.0 {
                continue;
            }
            let overlapping = gap.abs() < CAR_LENGTH + 1.0;
            let behind = gap < 0.0 && !overlapping;
            if behind {
                continue;
            }
            let rho = clampf(o.pace, 0.0, 1.3);
            let respect = if o.is_player { 1.25 } else { 1.0 } * if view.race_clock < 20.0 { 1.2 } else { 1.0 };
            let stopped = o.pace < 0.1 && o.v_s < 2.0;
            for k in 0..count {
                let t = arrival[k];
                let s_pred = if rho > 0.02 { line.s_after(o.s, rho * t) } else { o.s };
                let dss = line.ds(self.st_s[k], s_pred);
                let l_env = (CAR_LENGTH + 1.2 + v * 0.03) * respect + if stopped { 6.0 } else { 0.0 };
                if dss.abs() > l_env {
                    continue;
                }
                let d_pred = self.predict_d(oi, o, s_pred, t, overlapping, view);
                let w_env = (CAR_WIDTH + 1.3 + (0.15 + 0.3 * t).min(1.0)) * respect * aggr_w * if stopped { 1.25 } else { 1.0 };
                let fs = 1.0 - (dss / l_env) * (dss / l_env);
                for j in 0..lanes {
                    let id = k * lanes + j;
                    let dd = (self.node_d[id] - d_pred).abs();
                    if dd >= w_env {
                        continue;
                    }
                    let fd = 1.0 - (dd / w_env) * (dd / w_env);
                    nc[id] += COLLIDE_COST * fs * fd;
                    if dd < (CAR_WIDTH + 0.7) * respect && dss.abs() < CAR_LENGTH + 0.8 {
                        nc[id] += CORE_COST;
                    }
                }
            }
        }
    }

    fn predict_d(&self, oi: usize, o: &Competitor, s_pred: f64, t: f64, overlapping: bool, view: &RaceView) -> f64 {
        if let Some(od) = view.driver(oi) {
            let planned = od.planned_d(s_pred);
            if !planned.is_nan() {
                return planned;
            }
        }
        let hold = o.d + o.v_d * t.min(0.4);
        if overlapping {
            return clampf(hold, -HALF_WIDTH, HALF_WIDTH);
        }
        let toward = self.line.sample(&self.line.line_d, s_pred);
        lerp(hold, toward, 1.0 - (-t / 1.2).exp())
    }

    fn defend_costs(&mut self, nc: &mut [f64], count: usize, lanes: usize, v: f64, car: &Car, view: &RaceView) {
        let line = self.line.clone();
        if self.skill.defend <= 0.0 || !self.skill.racecraft || line.apexes.is_empty() || view.race_clock < 30.0 || self.first_corner(view) {
            self.defend_side = 0;
            return;
        }
        let me = &view.competitors[self.me];
        let mut zone = line.zone_of[me.idx as usize];
        let mut apex = line.apexes[zone];
        let mut to_apex = line.ds(me.s, line.s_at[apex]);
        if to_apex < 0.0 {
            zone = (zone + 1) % line.apexes.len();
            apex = line.apexes[zone];
            to_apex = line.ds(me.s, line.s_at[apex]);
            if to_apex < 0.0 {
                to_apex += line.length;
            }
        }
        if self.defend_apex >= 0 && self.defend_apex != apex as i64 {
            self.defend_side = 0;
            self.defend_apex = -1;
        }
        let mut threat = false;
        for (oi, o) in view.competitors.iter().enumerate() {
            if oi == self.me || o.idx < 0 {
                continue;
            }
            let gap = line.ds(me.s, o.s);
            let lapping = o.progress - me.progress > line.length * 0.5;
            let od = view.driver(oi);
            let attacking = od.map_or(false, |d| d.attack_target == Some(self.me) && d.pass_side != 0);
            let human_run = od.map_or(true, |d| !d.skill.racecraft) && o.v_s > me.v_s + 0.8 && gap > -8.0;
            if gap < -CAR_LENGTH && gap > -12.0 && (attacking || human_run) && !lapping {
                threat = true;
            }
        }
        if self.defend_side == 0 && threat && self.defend_rolled != apex as i64 && to_apex < ROLL_RANGE && to_apex > 60.0 && !self.in_braking_zone(v, view) && car.input_brake < 0.1 {
            self.defend_rolled = apex as i64;
            self.defend_rolled_at = me.progress;
            if self.rng.randf() < self.skill.defend {
                self.defend_side = if line.line_kappa[apex] > 0.0 { -1 } else { 1 };
                self.defend_apex = apex as i64;
            }
        }
        if self.defend_side == 0 {
            return;
        }
        if to_apex < 30.0 + v * 0.5 {
            return;
        }
        let inside_edge = (line.wmax - CAR_WIDTH * 0.5 - 0.6) * self.defend_side as f64;
        for k in 0..count {
            let dist = line.ds(self.st_s[k], line.s_at[apex]);
            if dist < 30.0 + v * 0.5 {
                continue;
            }
            for j in 0..lanes {
                let id = k * lanes + j;
                let gap_inside = (inside_edge - self.node_d[id]).abs();
                nc[id] += DEFEND_COST * (gap_inside - 2.6).max(0.0);
            }
        }
    }

    fn fallback_plan(&mut self, i_car: usize, d_car: f64, car: &Car, view: &RaceView) {
        let mut chosen_buf = std::mem::take(&mut self.chosen);
        let chosen = Arc::make_mut(&mut chosen_buf);
        chosen.clear();
        chosen.push(clampf(d_car, -self.line.wmax, self.line.wmax));
        let s = view.competitors[self.me].s;
        self.build_path(i_car, s, d_car, chosen, 1, ZERO_LANE, car, view);
        self.chosen = chosen_buf;
    }

    #[allow(clippy::too_many_arguments)]
    fn build_path(&mut self, i_car: usize, s_car: f64, d_car: f64, chosen: &[f64], count: usize, end_lane: usize, car: &Car, view: &RaceView) {
        let line = self.line.clone();
        let me = &view.competitors[self.me];
        let n = line.n;
        let last_idx = self.st_idx[count - 1];
        let span = (last_idx + n - i_car) % n;
        let total = span + EXTEND;
        if self.plan_i0 >= 0 {
            if self.blend < 1.0 && self.old_i0 >= 0 {
                let b = self.blend;
                let plan_v = Arc::make_mut(&mut self.plan_v);
                for k in 0..self.plan_len {
                    let i = (self.plan_i0 as usize + k) % n;
                    let ko = ((i as i64 - self.old_i0 + n as i64) % n as i64) as usize;
                    if ko < self.old_len {
                        plan_v[k] = lerp(self.old_v[ko], plan_v[k], b);
                    }
                }
            }
            self.old_i0 = self.plan_i0;
            self.old_len = self.plan_len;
            std::mem::swap(&mut self.old_d, &mut self.plan_d);
            std::mem::swap(&mut self.old_v, &mut self.plan_v);
            std::mem::swap(&mut self.old_k, &mut self.plan_k);
            self.blend = 0.0;
        }
        let plan_d = Arc::make_mut(&mut self.plan_d);
        let plan_v = Arc::make_mut(&mut self.plan_v);
        let plan_k = Arc::make_mut(&mut self.plan_k);
        let plan_p = Arc::make_mut(&mut self.plan_p);
        plan_d.resize(total, 0.0);
        plan_v.resize(total, 0.0);
        self.scratch.knots_k.clear();
        self.scratch.knots_x.clear();
        self.scratch.knots_k.push(0);
        self.scratch.knots_x.push(d_car - line.sample(&line.line_d, s_car));
        for k in 0..count {
            let off = ((self.st_idx[k] + n - i_car) % n) as i64;
            if off <= *self.scratch.knots_k.last().unwrap() {
                continue;
            }
            self.scratch.knots_k.push(off);
            self.scratch.knots_x.push(chosen[k] - line.line_d[self.st_idx[k]]);
        }
        let last_k = *self.scratch.knots_k.last().unwrap();
        let shift = *self.scratch.knots_x.last().unwrap();
        let line_slope = (line.line_d[(i_car + 1) % n] - line.line_d[i_car]) / line.seg[i_car].max(0.5);
        let start_slope = if self.start_slope.is_nan() { clampf(me.heading_error, -0.7, 0.7).tan() } else { self.start_slope };
        let m0 = clampf(start_slope - line_slope, -0.6, 0.6);
        let x = &mut self.scratch.xbuf;
        x.clear();
        x.resize(total, 0.0);
        let nk = self.scratch.knots_k.len();
        let mut seg = 0usize;
        for k in 0..total {
            if k as i64 >= last_k {
                x[k] = shift;
                continue;
            }
            while seg + 2 < nk && k as i64 >= self.scratch.knots_k[seg + 1] {
                seg += 1;
            }
            let k0 = self.scratch.knots_k[seg];
            let k1 = self.scratch.knots_k[seg + 1];
            let y0 = self.scratch.knots_x[seg];
            let y1 = self.scratch.knots_x[seg + 1];
            let u = (k as i64 - k0) as f64 / (k1 - k0) as f64;
            let h = u * u * (3.0 - 2.0 * u);
            x[k] = lerp(y0, y1, h);
            if seg == 0 {
                let len0 = (k1 - k0) as f64 * 2.2;
                x[k] += m0 * len0 * (u * (1.0 - u) * (1.0 - u));
            }
        }
        for _ in 0..3 {
            let mut prev = x[0];
            for k in 1..total.saturating_sub(1) {
                let cur = x[k];
                if k > 1 {
                    x[k] = (prev + 2.0 * cur + x[k + 1]) * 0.25;
                }
                prev = cur;
            }
        }
        for k in 0..total {
            let idx = (i_car + k) % n;
            plan_d[k] = clampf(line.line_d[idx] + x[k], -HALF_WIDTH - 30.0, HALF_WIDTH + 30.0);
            if k >= 2 {
                let wk = line.wmax_at[idx];
                plan_d[k] = clampf(plan_d[k], (-wk).min(plan_d[0]), wk.max(plan_d[0]));
            }
        }
        if self.mistake_zone >= 0 && self.mistake_kind == 0 && (self.mistake_zone as usize) < line.apexes.len() {
            let apex = line.apexes[self.mistake_zone as usize];
            let outward = if line.line_kappa[apex] > 0.0 { 1.0 } else { -1.0 };
            for k in 2..total {
                let off = line.ds(line.s_at[apex], line.s_at[(i_car + k) % n]);
                if off > -25.0 && off < 60.0 {
                    let w = (clampf((off + 25.0) / 85.0, 0.0, 1.0) * PI).sin();
                    plan_d[k] = clampf(plan_d[k] + outward * 1.8 * w, -HALF_WIDTH - 0.6, HALF_WIDTH + 0.6);
                }
            }
        }
        plan_p.resize(total, DVec2::ZERO);
        for k in 0..total {
            plan_p[k] = line.point((i_car + k) % n, plan_d[k]);
        }
        plan_k.resize(total, 0.0);
        let xs = &mut self.scratch.xs;
        xs.clear();
        xs.resize(total, 0.0);
        for k in 0..total {
            xs[k] = plan_d[k] - line.line_d[(i_car + k) % n];
        }
        let raw_k = &mut self.scratch.raw_k;
        raw_k.clear();
        raw_k.resize(total, 0.0);
        for k in 0..total {
            let idx = (i_car + k) % n;
            let kl = line.line_kappa[idx];
            let a = xs[k.saturating_sub(2)];
            let c = xs[(k + 2).min(total - 1)];
            let h = 2.0 * line.seg[idx];
            let second = if k >= 2 && k + 2 < total { (a - 2.0 * xs[k] + c) / (h * h) } else { 0.0 };
            raw_k[k] = kl / (1.0 + kl * xs[k]).max(0.3) - second;
        }
        for k in 0..total {
            let mut acc = 0.0;
            let mut cnt = 0;
            for j in k.saturating_sub(3)..(k + 4).min(total) {
                acc += raw_k[j];
                cnt += 1;
            }
            plan_k[k] = acc / cnt as f64;
        }
        let skill = &self.skill;
        let limits = &line.limits;
        let end_idx = (i_car + total - 1) % n;
        let v_end = line.lane_v[end_lane][end_idx] * skill.mu.sqrt();
        let mut off_grip: f64 = 1.0;
        for w in car.wheels.iter() {
            if w.grounded {
                off_grip = off_grip.min(w.surface);
            }
        }
        let race_clock = view.race_clock;
        let caution = if race_clock < 20.0 {
            FIRST_LAP_GRIP.min(0.90 / skill.mu)
        } else if self.attack_target.is_some() {
            PUSH.min((0.995 / skill.mu).max(1.0))
        } else {
            1.0
        };
        let cool = if self.mode == Mode::Cooldown { lerp(1.0, 0.55, clampf((race_clock - me.finish_time - 7.0) / 6.0, 0.0, 1.0)) } else { 1.0 };
        let wake = (car.draft / DRAFT).clamp(0.0, 1.0);
        let wake_df = limits.lateral_df_in_wake(WAKE_FRONT_LOSS * wake, WAKE_REAR_LOSS * wake);
        for k in 0..total {
            let idx = (i_car + k) % n;
            let zone = line.zone_of[idx];
            let mut m = if zone < self.corner_mod.len() { self.corner_mod[zone] } else { 1.0 };
            if zone as i64 == self.mistake_zone && self.mistake_kind == 0 {
                m = m.max(1.06 / skill.mu);
            } else if zone as i64 == self.mistake_zone && self.mistake_kind == 2 {
                m *= 0.86;
            }
            let mut edge = if plan_d[k].abs() > HALF_WIDTH - 0.3 { skill.edge_grip } else { 1.0 };
            edge *= lerp(1.0, TRAFFIC_MARGIN, clampf((xs[k].abs() - 0.2) / 0.8, 0.0, 1.0));
            let grip = skill.mu * m * caution * edge * if k < 15 { off_grip } else { 1.0 } * cool;
            plan_v[k] = limits.corner_speed_with(plan_k[k], grip, wake_df);
        }
        plan_v[total - 1] = plan_v[total - 1].min(v_end);
        let first_brake = if race_clock < 20.0 { FIRST_LAP_BRAKE.min(0.90 / skill.brake) } else { 1.0 };
        for back in 1..total {
            let k = total - 1 - back;
            let idx = (i_car + k) % n;
            let bz = line.zone_of[idx];
            let pv = plan_v[k];
            let mut b = limits.braking(pv) * skill.brake * if bz < skill.corner_brake.len() { skill.corner_brake[bz] } else { 1.0 } * first_brake;
            let lat = limits.lateral(pv) * skill.mu;
            let u = clampf(pv * pv * plan_k[k].abs() / lat, 0.0, 1.0);
            b *= (1.0 - u * u).sqrt() * 0.9 + 0.1;
            let nv = plan_v[k + 1];
            plan_v[k] = pv.min((nv * nv + 2.0 * b * line.seg[idx]).sqrt());
        }
        self.plan_i0 = i_car as i64;
        self.plan_len = total;
        self.roll_mistake(view);
    }

    fn roll_mistake(&mut self, view: &RaceView) {
        let line = &*self.line;
        if self.skill.mistakes <= 0.0 || line.apexes.is_empty() {
            return;
        }
        let me = &view.competitors[self.me];
        let zone = line.zone_of[me.idx as usize];
        let next = (zone + 1) % line.apexes.len();
        if self.mistake_zone == next as i64 || self.mistake_zone == zone as i64 {
            return;
        }
        let to_next = line.ds_ahead(me.s, line.s_at[line.apexes[next]]);
        if to_next < 170.0 && self.rolled_zone != next as i64 {
            self.rolled_zone = next as i64;
            self.rolled_at = me.progress;
            if self.rng.randf() < self.skill.mistakes / line.apexes.len() as f64 {
                self.mistake_zone = next as i64;
                self.mistake_kind = self.rng.randi() % 3;
                self.mistakes_made += 1;
            }
        }
    }

    fn drive(&mut self, delta: f64, car: &mut Car, view: &RaceView) {
        let line = self.line.clone();
        let limits = &line.limits;
        let me = &view.competitors[self.me];
        let t = &car.tuning;
        let fwd = car.forward();
        let right = car.right();
        let vel = car.linear_velocity;
        let ang = car.angular_velocity;
        let v = vel.length();
        let vf = vel.dot(fwd);
        let s = me.s;
        self.evading = if self.skill.racecraft { self.evade(view) } else { 0.0 };
        let mut e;
        let mut psi;
        let track_ok = self.track_plan(DVec2::new(car.position.x, car.position.z), DVec2::new(vel.x, vel.z), s);
        if track_ok {
            e = self.track_e;
            psi = self.track_psi;
        } else {
            let path_d = self.pv(&self.plan_d, &self.old_d, s, me.d);
            let path_d_ahead = self.pv(&self.plan_d, &self.old_d, s + 2.0, path_d);
            e = me.d - path_d;
            psi = me.heading_error - ((path_d_ahead - path_d) / 2.0).atan();
        }
        let corner_load = clampf((ang.y * v).abs() / limits.lateral(v.max(1.0)), 0.0, 1.0);
        if self.evading != 0.0 {
            let shift = lerp(0.5, 0.2, clampf((corner_load - 0.4) / 0.4, 0.0, 1.0));
            let target_d = clampf(me.d + self.evading * shift, -line.wmax - 0.5, line.wmax + 0.5);
            e = lerp(e, me.d - target_d, 1.0 - 0.6 * clampf((corner_load - 0.4) / 0.4, 0.0, 1.0));
            psi = lerp(psi, me.heading_error, 0.5);
        }
        self.lateral_error = e;
        let preview = s + clampf(v * 0.12, 0.5, 8.0);
        let kappa = self.pv(&self.plan_k, &self.old_k, preview, line.sample(&line.line_kappa, preview));
        let v_eff = v.max(6.0);
        let w = self.skill.omega * clampf(OMEGA_REF_SPEED / v_eff, 0.6, 1.0);
        let k_e = w * w / (v_eff * v_eff);
        let k_psi = 2.0 * 1.0 * w / v_eff;
        let kappa_des = kappa + clampf(k_e * e, -0.15, 0.15) + clampf(k_psi * psi, -0.25, 0.25);
        let yaw = ang.y;
        let delta_left = (t.effective_wheelbase(v) * kappa_des).atan() + 0.0012 * v * v * kappa_des + self.skill.kr * (v * kappa_des - yaw);
        let mut steer = -delta_left;
        if v > 6.0 && vf > 0.0 {
            let com = car.com_global();
            let front_pos = car.to_global(DVec3::new(0.0, 0.0, t.axle_front()));
            let v_front = vel + ang.cross(front_pos - com);
            let theta_f = v_front.dot(right).atan2(v_front.dot(fwd).max(0.5));
            let alpha = t.peak_slip_angle_deg.to_radians() * self.skill.front_alpha;
            steer = clampf(steer, theta_f - alpha, theta_f + alpha);
        }
        let lock = lerp(t.max_steer_deg, t.high_speed_steer_deg, clampf(v / t.steer_speed_ref, 0.0, 1.0)).to_radians();
        let mut assist = 0.0;
        if vf > 0.0 {
            assist = t.countersteer_assist * clampf((v - 5.0) / 10.0, 0.0, 1.0) * car.body_slip;
        }
        let want = clampf((steer - assist) / lock.max(0.01), -1.0, 1.0);
        let sliding = car.body_slip.abs() > 4f64.to_radians() && signf(want - self.steer) == signf(car.body_slip);
        self.steer = move_toward(self.steer, want, self.skill.steer_rate * delta * if sliding { 2.0 } else { 1.0 });
        let v_t = self.pv(&self.plan_v, &self.old_v, s, 10.0);
        let look = (v * 0.3).max(3.0);
        let v_ahead = self.pv(&self.plan_v, &self.old_v, s + look, v_t);
        let mut a_req = (v_ahead * v_ahead - v * v) / (2.0 * look) + 1.2 * (v_t - v);
        self.following = None;
        self.car_yaw_rate = yaw;
        if self.skill.follows {
            a_req = a_req.min(self.follow_accel(v, s, view));
        }
        if self.evade_lift && v > 8.0 {
            a_req = a_req.min(-2.5 * (1.0 - clampf((corner_load - 0.5) / 0.4, 0.0, 0.8)));
        }
        self.target_speed = v_t;
        let urgent = a_req < -URGENT_DECEL;
        let res = limits.drag_k * v * v + limits.rolling;
        let mut throttle = 0.0;
        let mut brake = 0.0;
        let lat_demand = (yaw * v).abs().min(v * v * kappa.abs() + 2.0);
        let lat_load = clampf((yaw * v).abs() / limits.lateral(v), 0.0, 1.0);
        let brake_gate = 0.9 + 3.0 * clampf((lat_load - 0.45) / 0.4, 0.0, 1.0);
        self.braking = a_req < -res - if self.braking { BRAKE_EXIT } else { brake_gate };
        if !self.braking {
            let gr = &t.gear_ratios;
            let gear_ratio = gr[(car.gear - 1).clamp(0, gr.len() as i32 - 1) as usize];
            let force = torque_at(t, car.engine_rpm) * gear_ratio * t.final_drive * t.drivetrain_efficiency / t.wheel_radius_rear;
            let lat_now = clampf((yaw * v).abs() / (limits.lateral(v) * self.skill.mu), 0.0, 1.0);
            let budget = limits.accel(v) * (1.0 - lat_now * lat_now).max(0.0).sqrt() + res + 0.4;
            throttle = clampf((a_req + res).min(budget) / (force / t.mass).max(0.5), 0.0, 1.0) * self.skill.accel;
        } else {
            brake = clampf((-a_req - res) / limits.brake_full, 0.0, 1.0);
            let lat_use = clampf(lat_demand / limits.lateral(v), 0.0, 1.0);
            let cap = limits.braking(v) * (1.0 - lat_use * lat_use).max(0.0) * (1.0 - 0.3 * lat_use) / limits.brake_full * 1.05;
            brake = brake.min(cap);
            if lat_load > 0.55 {
                brake = brake.min(0.12 + (1.0 - lat_load) * 0.6);
            }
        }
        let peak_tan = t.peak_slip_angle_deg.to_radians().tan();
        let mut rear: f64 = 0.0;
        for i in [2usize, 3] {
            let wh = &car.wheels[i];
            if wh.grounded {
                rear = rear.max(wh.slip_angle.tan().abs() / peak_tan);
            }
        }
        if rear > self.skill.slip_ok {
            throttle *= clampf(1.0 - (rear - self.skill.slip_ok) * 3.0, 0.15, 1.0);
        }
        if self.mistake_kind == 1 && line.zone_of[me.idx as usize] as i64 == self.mistake_zone && line.ds(line.s_at[line.apexes[self.mistake_zone as usize]], me.s) > 0.0 {
            throttle *= 0.45;
        }
        if rear > 0.75 {
            brake *= clampf(1.0 - (rear - 0.75) * 2.5, 0.0, 1.0);
        }
        let spin = car.wheels[2].slip_ratio.max(car.wheels[3].slip_ratio) / t.peak_slip_ratio;
        if spin > 1.6 {
            throttle *= clampf(1.0 - (spin - 1.6) * 0.5, 0.3, 1.0);
        }
        if car.speed.abs() < 1.5 && brake > 0.0 {
            brake = 0.0;
        }
        if car.gear < 0 {
            throttle = 0.6;
            brake = 0.0;
        }
        if car.hold {
            throttle = 0.35;
            brake = 0.0;
        }
        let (throttle, brake) = self.shape_pedals(throttle, brake, urgent, delta);
        car.input_steer = self.steer;
        car.input_throttle = throttle;
        car.input_brake = brake;
    }

    fn shape_pedals(&mut self, throttle: f64, brake: f64, urgent: bool, delta: f64) -> (f64, f64) {
        let want_brake = if self.pedal_throttle > PEDAL_OFF { 0.0 } else { brake };
        let want_throttle = if self.pedal_brake > PEDAL_OFF || brake > 0.0 { 0.0 } else { throttle };
        let up = if urgent { BRAKE_APPLY_URGENT } else { BRAKE_APPLY } * delta;
        self.pedal_brake = clampf(want_brake, self.pedal_brake - BRAKE_RELEASE * delta, self.pedal_brake + up);
        self.pedal_throttle = clampf(want_throttle, self.pedal_throttle - THROTTLE_RELEASE * delta, self.pedal_throttle + THROTTLE_APPLY * delta);
        (self.pedal_throttle, self.pedal_brake)
    }

    fn follow_accel(&mut self, v: f64, s: f64, view: &RaceView) -> f64 {
        let line = &*self.line;
        let limits = &line.limits;
        let me = &view.competitors[self.me];
        let mut best = f64::INFINITY;
        let mut nearest_gap = f64::INFINITY;
        let mut following = None;
        let early = view.race_clock < 20.0;
        for (oi, o) in view.competitors.iter().enumerate() {
            if oi == self.me || o.idx < 0 {
                continue;
            }
            let gap = line.ds(s, o.s);
            if gap <= 0.0 || gap > 70.0 {
                continue;
            }
            let my_d = self.plan_value(&self.plan_d, o.s, me.d);
            let lat = (o.d - my_d).abs();
            let lat_now = (o.d - me.d).abs();
            let overlap = lat.min(lat_now) - CAR_WIDTH;
            let relevance = clampf((FOLLOW_FULL + FOLLOW_FADE - overlap) / FOLLOW_FADE, 0.0, 1.0);
            if relevance <= 0.0 {
                continue;
            }
            let clear = gap - CAR_LENGTH;
            if lat > CAR_WIDTH + 0.9 && o.v_s < 5.0 {
                let creep = 3.0 + clear.max(0.0) * 0.7;
                best = best.min(1.5 * (creep - v));
                continue;
            }
            let mut v_o = o.v_s.max(0.0);
            let v_o_future = if let Some(od) = view.driver(oi) {
                v_o.min(od.target_speed.min(od.plan_value(&od.plan_v, o.s + v * 0.5, od.target_speed)))
            } else {
                v_o.min(line.sample(&line.line_v, o.s + v_o * 0.8) * o.pace.max(0.5))
            };
            let is_target = self.attack_target == Some(oi);
            let mut headway = if o.is_player { 0.34 } else { 0.26 } + if early { 0.22 } else { 0.0 };
            if is_target && !early && !self.in_braking_zone(v, view) {
                headway = if o.is_player { 0.14 } else { 0.08 };
            }
            let cornering = clampf(self.car_yaw_rate.abs() * v / limits.lateral(v), 0.0, 1.0);
            headway += if is_target { 0.05 } else { 0.18 } * cornering;
            let mut want_gap = 1.8 + v * headway;
            if o.v_s < 2.0 {
                want_gap = want_gap.max(6.0);
                let v_cap = clampf((clear - 6.0) * 0.7, 0.0, 8.0 + (clear - 20.0).max(0.0) * 0.5);
                best = best.min(2.0 * (v_cap - v));
            }
            let mut a = 1.2 * (clear - want_gap) + 1.6 * (v_o - v);
            let b = limits.braking(v) * self.skill.brake.min(1.0) * 0.8;
            v_o = v_o_future;
            let v_safe = (v_o * v_o + 2.0 * b * (clear - 1.0).max(0.0)).max(0.0).sqrt();
            let margin = clampf(v - v_safe + 1.0, 0.0, 1.0);
            a = a.min(-(v * v - v_safe * v_safe) / (2.0 * clear.max(1.0)) - margin);
            if gap < nearest_gap {
                nearest_gap = gap;
                following = Some(oi);
            }
            best = best.min(a + (1.0 - relevance) * FOLLOW_RELAX);
        }
        self.following = following;
        best
    }

    fn evade(&mut self, view: &RaceView) -> f64 {
        let line = &*self.line;
        let me = &view.competitors[self.me];
        for (oi, o) in view.competitors.iter().enumerate() {
            if oi == self.me || o.idx < 0 {
                continue;
            }
            let gap = line.ds(me.s, o.s);
            if gap < -CAR_LENGTH || gap > CAR_LENGTH + 0.6 {
                continue;
            }
            let lat = o.d - me.d;
            let closing = -(o.v_d - me.v_d) * signf(lat);
            let room = lat.abs() - CAR_WIDTH;
            if room > 3.0 {
                continue;
            }
            let mine = -me.v_d * signf(lat);
            if (closing > 0.3 && room / closing < 1.0 && mine > 0.0) || room < 0.5 {
                self.evade_lift = gap > 0.5;
                return -signf(lat);
            }
        }
        self.evade_lift = false;
        0.0
    }

    fn body_heading_error(&self, car: &Car, view: &RaceView) -> f64 {
        let me = &view.competitors[self.me];
        let f3 = car.forward();
        let f = DVec2::new(f3.x, f3.z);
        let i = me.idx as usize;
        f.dot(self.line.side2[i]).atan2(f.dot(self.line.tan2[i]))
    }

    fn recover(&mut self, delta: f64, car: &mut Car, view: &RaceView) -> bool {
        if car.hold {
            return false;
        }
        let h = self.body_heading_error(car, view);
        let v = car.linear_velocity.length();
        if h.abs() < 65f64.to_radians() || v > 14.0 {
            return false;
        }
        car.input_steer = move_toward(car.input_steer, -signf(h), self.skill.steer_rate * 2.0 * delta);
        if h.abs() > 110f64.to_radians() {
            car.input_throttle = 0.0;
            car.input_brake = if car.speed.abs() > 1.5 { 1.0 } else { 0.0 };
        } else {
            car.input_throttle = if car.gear >= 0 { 0.35 } else { 0.6 };
            car.input_brake = 0.0;
        }
        self.plan_i0 = -1;
        true
    }

    fn watch_stuck(&mut self, delta: f64, car: &Car, view: &RaceView) {
        if car.hold || !view.racing {
            self.stuck = 0.0;
            return;
        }
        let me = &view.competitors[self.me];
        let facing_back = self.body_heading_error(car, view).abs() > 110f64.to_radians();
        let bad = car.linear_velocity.length() < 2.0 || facing_back || me.d.abs() > HALF_WIDTH + 18.0;
        self.stuck = if bad { self.stuck + delta * if facing_back { 2.0 } else { 1.0 } } else { (self.stuck - delta * 2.0).max(0.0) };
        if self.stuck > STUCK_TIME {
            self.stuck = 0.0;
            self.rescue_requested = true;
            self.plan_i0 = -1;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::limits::CarLimits;
    use crate::race::Competitor;
    use crate::track::Track;
    use crate::tuning::CarTuning;

    #[test]
    fn a_new_lap_forgets_the_rolls_for_corners_behind_and_keeps_the_one_ahead() {
        let mut line = RacingLine::new(Arc::new(Track::default_elevated()), Arc::new(CarLimits::new(&CarTuning::default())));
        line.build(None);
        let line = Arc::new(line);
        let mut d = AiDriver::setup(0, &Competitor::new("AI"), AiSkill::make(3.0, 0.0, None), 1, line.clone());
        let apex = line.apexes[0];
        let last = line.apexes.len() as i64 - 1;
        // The rolls left after crossing the line `before_apex` metres from the first apex,
        // `since` metres after rolling for it.
        let mut rolls = |rolled_zone: i64, before_apex: f64, since: f64| {
            d.mistake_zone = 0;
            d.rolled_zone = rolled_zone;
            d.defend_rolled = apex as i64;
            (d.rolled_at, d.defend_rolled_at) = (1000.0, 1000.0);
            d.new_lap(wrapf(line.s_at[apex] - before_apex, 0.0, line.length), 1000.0 + since);
            (d.mistake_zone, d.rolled_zone, d.defend_rolled)
        };
        assert_eq!(rolls(0, 100.0, 50.0), (0, 0, apex as i64), "a corner just ahead keeps its rolls");
        assert_eq!(rolls(0, 100.0, line.length - 50.0), (-1, -1, -1), "but not those from the last lap");
        assert_eq!(rolls(last, 100.0, line.length - 50.0), (-1, -1, -1), "nor once other corners were rolled");
        assert_eq!(rolls(0, 500.0, 50.0), (-1, -1, -1), "a corner later in the lap is rolled again");
        assert_eq!(rolls(0, -50.0, 150.0), (-1, -1, -1), "and so is one behind");
    }
}
