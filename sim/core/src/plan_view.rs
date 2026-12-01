use crate::line::{wrapf, DELTAS};
use crate::race::Race;

pub const HEADER: usize = 16;
pub const STATION_STRIDE: usize = 4;
pub const NODE_STRIDE: usize = 6;
pub const SAMPLE_STRIDE: usize = 7;

pub const H_STAMP: usize = 0;
pub const H_LANES: usize = 1;
pub const H_STATIONS: usize = 2;
pub const H_CHOSEN: usize = 3;
pub const H_SAMPLES: usize = 4;
pub const H_SPEED: usize = 5;
pub const H_SLOPE: usize = 6;
pub const H_START: usize = 7;
pub const H_LANE: usize = 10;
pub const H_REPLAN: usize = 11;
pub const H_STATION_AT: usize = 12;
pub const H_NODE_AT: usize = 13;
pub const H_SAMPLE_AT: usize = 14;
pub const H_FIRST_SAMPLE: usize = 15;

pub const NODE_UNUSABLE: f32 = 0.0;
pub const NODE_UNREACHED: f32 = 1.0;
pub const NODE_REACHED: f32 = 2.0;

pub fn stamp(race: &Race, i: usize) -> i64 {
    match race.drivers.get(i).and_then(|d| d.as_ref()) {
        Some(d) if d.plan_i0 >= 0 => d.plans_made as i64,
        Some(_) => -1,
        None => -2,
    }
}

pub fn export(race: &Race, i: usize, out: &mut Vec<f32>) -> bool {
    out.clear();
    let Some(d) = race.drivers.get(i).and_then(|d| d.as_ref()) else {
        return false;
    };
    if d.plan_i0 < 0 || d.plan_len < 2 {
        return false;
    }
    let line = &*d.line;
    let track = &race.track;
    let n = line.n;
    let lat = d.lattice();
    let lanes = DELTAS.len();
    let stations = lat.st_idx.len().min(lat.arrival.len()).min(lat.node_d.len() / lanes);
    let samples = d.plan_len.min(d.plan_p.len()).min(d.plan_v.len());
    let height = |x: f64, z: f64| track.surface_height(x, z) as f32;
    let x_of = |k: usize, j: usize| lat.node_d[k * lanes + j] - line.line_d[lat.st_idx[k]];
    let finite = |k: usize, j: usize| lat.cost[k * lanes + j].is_finite();

    let mut chosen_lane = vec![-1i64; stations];
    let chosen = lat.chosen.len().min(stations);
    if chosen > 0 && d.plan_lane < lanes && finite(chosen - 1, d.plan_lane) {
        let mut j = d.plan_lane as i64;
        for back in 0..chosen {
            let k = chosen - 1 - back;
            if j < 0 {
                break;
            }
            chosen_lane[k] = j;
            if k > 0 {
                j = lat.from[k * lanes + j as usize];
            }
        }
    }
    let path_ok = chosen > 0 && chosen_lane[0] >= 0;

    let mut max_step = vec![0.0f64; stations];
    for k in 0..stations {
        let dist = if k == 0 { line.ds(d.lattice_s0, lat.st_s[0]) } else { line.ds(lat.st_s[k - 1], lat.st_s[k]) }.abs();
        max_step[k] = d.lattice_slope * dist + if k == 0 { 0.6 } else { 0.0 };
    }

    let station_at = HEADER;
    let node_at = station_at + stations * STATION_STRIDE;
    let sample_at = node_at + stations * lanes * NODE_STRIDE;
    out.resize(sample_at + samples * SAMPLE_STRIDE, 0.0);

    let s0 = wrapf(d.lattice_s0, 0.0, line.length);
    let i0 = line.index_at(s0);
    let p0 = line.point(i0, line.sample(&line.line_d, s0) + d.lattice_x0);
    out[H_STAMP] = d.plans_made as f32;
    out[H_LANES] = lanes as f32;
    out[H_STATIONS] = stations as f32;
    out[H_CHOSEN] = if path_ok { chosen as f32 } else { 0.0 };
    out[H_SAMPLES] = samples as f32;
    out[H_SPEED] = d.lattice_v as f32;
    out[H_SLOPE] = d.lattice_slope as f32;
    out[H_START] = p0.x as f32;
    out[H_START + 1] = height(p0.x, p0.y);
    out[H_START + 2] = p0.y as f32;
    out[H_LANE] = d.plan_lane as f32;
    out[H_REPLAN] = d.skill.replan as f32;
    out[H_STATION_AT] = station_at as f32;
    out[H_NODE_AT] = node_at as f32;
    out[H_SAMPLE_AT] = sample_at as f32;
    out[H_FIRST_SAMPLE] = d.plan_i0 as f32;

    for k in 0..stations {
        let b = station_at + k * STATION_STRIDE;
        out[b] = lat.arrival[k] as f32;
        out[b + 1] = max_step[k] as f32;
        out[b + 2] = if path_ok && k < chosen { chosen_lane[k] as f32 } else { -1.0 };
        out[b + 3] = lat.st_s[k] as f32;
    }

    for k in 0..stations {
        for j in 0..lanes {
            let id = k * lanes + j;
            let b = node_at + id * NODE_STRIDE;
            let p = line.point(lat.st_idx[k], lat.node_d[id]);
            out[b] = p.x as f32;
            out[b + 1] = height(p.x, p.y);
            out[b + 2] = p.y as f32;
            out[b + 3] = lat.node_cost.get(id).copied().unwrap_or(0.0) as f32;
            let usable = lat.node_ok[id] != 0;
            out[b + 4] = if !usable {
                NODE_UNUSABLE
            } else if finite(k, j) {
                NODE_REACHED
            } else {
                NODE_UNREACHED
            };
            let mut mask = 0u32;
            if usable && k > 0 {
                let xj = x_of(k, j);
                for pi in 0..lanes {
                    if lat.node_ok[(k - 1) * lanes + pi] == 0 || !finite(k - 1, pi) {
                        continue;
                    }
                    if (xj - x_of(k - 1, pi)).abs() <= max_step[k] {
                        mask |= 1 << pi;
                    }
                }
            } else if usable && finite(0, j) {
                mask = 1;
            }
            out[b + 5] = mask as f32;
        }
    }

    let limits = &line.limits;
    let mut v = d.lattice_v.min(d.plan_v[0]).max(0.0);
    let mut follow = vec![0.0f64; samples];
    for k in 0..samples {
        if k > 0 {
            let prev = (d.plan_i0 as usize + k - 1) % n;
            let reach = (v * v + 2.0 * limits.accel(v) * d.skill.accel * line.seg[prev]).sqrt();
            v = d.plan_v[k].min(reach);
        }
        follow[k] = v;
    }
    for k in 0..samples {
        let idx = (d.plan_i0 as usize + k) % n;
        let b = sample_at + k * SAMPLE_STRIDE;
        let p = d.plan_p[k];
        let a = if k + 1 < samples {
            (follow[k + 1] * follow[k + 1] - follow[k] * follow[k]) / (2.0 * line.seg[idx].max(0.05))
        } else if k > 0 {
            let pi = (d.plan_i0 as usize + k - 1) % n;
            (follow[k] * follow[k] - follow[k - 1] * follow[k - 1]) / (2.0 * line.seg[pi].max(0.05))
        } else {
            0.0
        };
        out[b] = p.x as f32;
        out[b + 1] = height(p.x, p.y);
        out[b + 2] = p.y as f32;
        out[b + 3] = d.plan_v[k] as f32;
        out[b + 4] = follow[k] as f32;
        out[b + 5] = a as f32;
        out[b + 6] = line.s_at[idx] as f32;
    }
    true
}
