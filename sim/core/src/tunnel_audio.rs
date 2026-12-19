//! The sound of a car inside a tunnel or under a bridge.
//!
//! What real recordings show (art/audio/reference/tunnel, measured in the PR):
//!
//! - Entering a tunnel lifts 400 Hz–6 kHz by about 5–8 dB within the first second, and the
//!   lift keeps growing for several seconds in a long tunnel (+10 to +17 dB). Below about
//!   200 Hz nothing changes: the low end of a car is its own direct sound and body, and
//!   the extra is the car's broadband noise (exhaust, tyres) coming back off the walls.
//! - The tail rings for 1–2 s (RT60) inside a long tunnel.
//! - Leaving, the lift collapses within about 0.3 s.
//! - Passing under a bridge is nearly inaudible: about +1–2 dB above 1.5 kHz for 0.25 s.
//!
//! A drawn track's tunnels are short (30–65 m), wide (19.8 m between the walls) and low
//! (about 5 m to the roof). The model: early reflections from image sources of a box
//! cross-section (walls, roof, and the road, which reflects outdoors too and so is only
//! counted together with a wall or the roof), and an eight-line feedback delay network for
//! the tail whose level builds with the distance travelled inside. Both are high-passed,
//! so only the mids and highs grow, as in the recordings. Approaching a portal adds the
//! reflection off its face; its delay falls as the face comes closer.
//!
//! `TunnelReverb` adds all this to a stereo stream and passes the input through untouched
//! while nothing is overhead, so tracks without structures sound exactly as before.

use std::f32::consts::PI;

pub const SPEED_OF_SOUND: f32 = 343.0;
const RING: usize = 1 << 15;
const MASK: usize = RING - 1;
const FDN: usize = 8;
/// FDN line lengths in milliseconds for a 20 m by 5 m tunnel: mutually prime-ish sample
/// counts around the wall-to-wall and roof-to-road round trips.
const FDN_MS: [f32; FDN] = [31.0, 37.0, 41.0, 47.0, 53.0, 59.0, 67.0, 73.0];
const MAX_TAPS: usize = 48;
/// Seconds for the levels to follow their targets (the geometry follows within a block).
const SMOOTH: f32 = 0.04;

/// Metres over which the enclosure builds inside a portal, and fades outside it on the
/// way in and on the way out.
pub const ENTRY_RAMP: f32 = 3.0;
pub const APPROACH_RAMP: f32 = 4.0;
pub const LEAVE_RAMP: f32 = 6.0;
/// Metres inside over which the reverberant field builds up (a long tunnel keeps growing
/// louder for seconds).
pub const BUILD: f32 = 90.0;
/// Length at which a tunnel's tail reaches its full RT60; shorter ones lose energy out of
/// their ends.
pub const LONG_TUNNEL: f32 = 200.0;
/// How far ahead a portal's face is heard, and within how many metres of the portal its
/// reflection merges into the roof's.
pub const FACE_REACH: f32 = 60.0;
pub const FACE_MERGE: f32 = 5.0;

/// What the listener hears of the structure around it. Distances in metres.
#[derive(Clone, Copy, Debug)]
pub struct TunnelSpace {
    /// 0 outside, 1 deep inside. Scales everything the structure adds.
    pub amount: f32,
    /// Distance from the listener to the sound source (the car).
    pub source_distance: f32,
    pub listener_height: f32,
    pub source_height: f32,
    /// Lateral distance from the listener to each wall.
    pub wall_left: f32,
    pub wall_right: f32,
    /// Height of the roof above the road.
    pub ceiling: f32,
    /// How much roof and how much wall there is (a bridge's abutments stand back).
    pub roof: f32,
    pub walls: f32,
    /// Distance to the face of the structure ahead (portal or deck edge), < 0 for none,
    /// and how strongly it reflects; the same for the one behind.
    pub front: f32,
    pub front_gain: f32,
    pub back: f32,
    pub back_gain: f32,
    /// Pressure reflection coefficient of the walls and roof.
    pub reflect: f32,
    /// Cutoff of first-order reflections, Hz (higher orders are darker), and the high-pass
    /// on everything the structure adds.
    pub bright: f32,
    pub low_cut: f32,
    /// Level of the early reflections against the image-source model (the walls are not
    /// mirrors: rough surfaces and the car's own radiation pattern send more back).
    pub early: f32,
    /// Tail RT60 in seconds and its level.
    pub rt60: f32,
    pub late: f32,
}

impl Default for TunnelSpace {
    fn default() -> Self {
        TunnelSpace {
            amount: 0.0,
            source_distance: 5.0,
            listener_height: 1.8,
            source_height: 0.5,
            wall_left: 9.9,
            wall_right: 9.9,
            ceiling: 5.0,
            roof: 1.0,
            walls: 1.0,
            front: -1.0,
            front_gain: 0.0,
            back: -1.0,
            back_gain: 0.0,
            reflect: 0.85,
            bright: 7000.0,
            low_cut: 300.0,
            early: 1.0,
            rt60: 1.0,
            late: 0.5,
        }
    }
}

/// One covered stretch of road: a tunnel, or the road under a bridge deck.
#[derive(Clone, Copy, Debug)]
pub struct Cover {
    /// Covered length along the road.
    pub length: f32,
    /// Lateral distance from the road's centre line to each wall.
    pub half_width: f32,
    /// Roof height above the road.
    pub ceiling: f32,
    pub roof: f32,
    pub walls: f32,
    pub reflect: f32,
    pub bright: f32,
    pub low_cut: f32,
    pub early: f32,
    /// Tail RT60 for a long tunnel of this lining, and the tail's level when built up.
    pub rt60: f32,
    pub late: f32,
    /// How strongly the face around the opening (portal headwall, deck fascia) reflects.
    pub face: f32,
    /// Most of the enclosure a listener gets inside (a bridge is open at the sides).
    pub depth: f32,
}

impl Cover {
    /// Field order of `from_slice`, as the game passes it.
    pub const FIELDS: usize = 13;

    pub fn from_slice(p: &[f32]) -> Cover {
        let g = |i: usize| p.get(i).copied().filter(|v| v.is_finite()).unwrap_or(0.0);
        Cover {
            length: g(0).max(1.0),
            half_width: g(1).max(1.0),
            ceiling: g(2).max(2.5),
            roof: g(3).clamp(0.0, 1.0),
            walls: g(4).clamp(0.0, 1.0),
            reflect: g(5).clamp(0.0, 0.98),
            bright: g(6).clamp(500.0, 20000.0),
            low_cut: g(7).clamp(20.0, 2000.0),
            early: g(8).clamp(0.0, 4.0),
            rt60: g(9).clamp(0.05, 6.0),
            late: g(10).clamp(0.0, 4.0),
            face: g(11).clamp(0.0, 1.0),
            depth: g(12).clamp(0.0, 1.0),
        }
    }

    /// How enclosed a point `along` metres past the entry is (negative before it).
    pub fn enclosure(&self, along: f32) -> f32 {
        let e = if along < 0.0 {
            0.5 * (along / APPROACH_RAMP).exp()
        } else if along > self.length {
            0.5 * ((self.length - along) / LEAVE_RAMP).exp()
        } else {
            let inside = along.min(self.length - along);
            0.5 + 0.5 * (1.0 - (-inside / ENTRY_RAMP).exp())
        };
        // Far enough out, nothing at all, so the effect goes idle and passes the sound through.
        if e < 1e-3 {
            0.0
        } else {
            e * self.depth
        }
    }

    /// What a listener `along` the cover and `lateral` metres right of the centre line
    /// hears of a source `source_distance` away.
    pub fn space(&self, along: f32, lateral: f32, source_distance: f32, listener_height: f32, source_height: f32) -> TunnelSpace {
        let travelled = along.clamp(0.0, self.length);
        TunnelSpace {
            amount: self.enclosure(along),
            source_distance: source_distance.max(0.3),
            listener_height,
            source_height,
            wall_left: (self.half_width + lateral).max(1.0),
            wall_right: (self.half_width - lateral).max(1.0),
            ceiling: self.ceiling,
            roof: self.roof,
            walls: self.walls,
            front: if along < 0.0 { -along } else { -1.0 },
            // At the portal the face's reflection becomes the roof's, so it fades out there.
            front_gain: if along < 0.0 { self.face * (1.0 - (-along / FACE_REACH).min(1.0)).powi(2) * (-along / FACE_MERGE).min(1.0) } else { 0.0 },
            back: if along > self.length { along - self.length } else { -1.0 },
            back_gain: if along > self.length { 0.5 * self.face * (1.0 - ((along - self.length) / (0.5 * FACE_REACH)).min(1.0)).powi(2) * ((along - self.length) / FACE_MERGE).min(1.0) } else { 0.0 },
            reflect: self.reflect,
            bright: self.bright,
            low_cut: self.low_cut,
            early: self.early,
            rt60: self.rt60 * (self.length / LONG_TUNNEL).clamp(0.2, 1.0).sqrt(),
            late: self.late * (0.25 + 0.75 * (1.0 - (-travelled / BUILD).exp())),
        }
    }
}

#[derive(Clone, Copy, Default)]
struct Tap {
    delay: f32,
    left: f32,
    right: f32,
    order: u8,
}

#[derive(Clone, Copy, Default)]
struct Biquad {
    b: [f32; 3],
    a: [f32; 2],
    z: [[f32; 2]; 2],
}

impl Biquad {
    fn highpass(&mut self, hz: f32, rate: f32) {
        let w = 2.0 * PI * (hz / rate).min(0.45);
        let alpha = w.sin() / (2.0 * 0.707);
        let cos = w.cos();
        let a0 = 1.0 + alpha;
        self.b = [(1.0 + cos) * 0.5 / a0, -(1.0 + cos) / a0, (1.0 + cos) * 0.5 / a0];
        self.a = [-2.0 * cos / a0, (1.0 - alpha) / a0];
    }

    fn run(&mut self, ch: usize, x: f32) -> f32 {
        let z = &mut self.z[ch];
        let y = self.b[0] * x + z[0];
        z[0] = self.b[1] * x - self.a[0] * y + z[1];
        z[1] = self.b[2] * x - self.a[1] * y;
        y
    }
}

fn one_pole(cutoff: f32, rate: f32) -> f32 {
    1.0 - (-2.0 * PI * cutoff.min(rate * 0.45) / rate).exp()
}

pub struct TunnelReverb {
    pub rate: f32,
    target: TunnelSpace,
    space: TunnelSpace,
    ring: Vec<f32>,
    write: usize,
    /// One-pole state per reflection order group (1, 2, 3+) and channel.
    er_lp: [[f32; 2]; 3],
    high_pass: Biquad,
    fdn: Vec<Vec<f32>>,
    fdn_at: [usize; FDN],
    fdn_len: [usize; FDN],
    fdn_lp: [f32; FDN],
    fdn_gain: [f32; FDN],
    late_gain: f32,
    energy: f32,
    started: bool,
}

impl TunnelReverb {
    pub fn new(rate: f32) -> TunnelReverb {
        let rate = rate.max(8000.0);
        let mut fdn = Vec::with_capacity(FDN);
        let mut fdn_len = [0usize; FDN];
        for (i, ms) in FDN_MS.iter().enumerate() {
            // Room for the largest size scale (2).
            fdn.push(vec![0.0; (ms * 2.0 * rate / 1000.0) as usize + 2]);
            fdn_len[i] = (ms * rate / 1000.0) as usize;
        }
        TunnelReverb {
            rate,
            target: TunnelSpace::default(),
            space: TunnelSpace::default(),
            ring: vec![0.0; RING],
            write: 0,
            er_lp: [[0.0; 2]; 3],
            high_pass: Biquad::default(),
            fdn,
            fdn_at: [0; FDN],
            fdn_len,
            fdn_lp: [0.0; FDN],
            fdn_gain: [0.0; FDN],
            late_gain: 0.0,
            energy: 0.0,
            started: false,
        }
    }

    pub fn set_space(&mut self, space: TunnelSpace) {
        self.target = space;
    }

    /// True while the effect adds nothing and holds no tail, so the input passes through.
    pub fn idle(&self) -> bool {
        self.target.amount <= 0.0 && self.space.amount < 1e-4 && self.energy < 1e-10
    }

    fn clear(&mut self) {
        self.ring.fill(0.0);
        for line in self.fdn.iter_mut() {
            line.fill(0.0);
        }
        self.er_lp = [[0.0; 2]; 3];
        self.fdn_lp = [0.0; FDN];
        self.high_pass.z = [[0.0; 2]; 2];
        self.energy = 0.0;
        self.late_gain = 0.0;
        self.space.amount = 0.0;
        self.started = false;
    }

    /// Image sources of the box cross-section, plus the faces ahead and behind.
    fn build_taps(s: &TunnelSpace, out: &mut [Tap; MAX_TAPS]) -> usize {
        let d = s.source_distance;
        let w = s.wall_left + s.wall_right;
        let h = s.ceiling;
        // The listener is at x = 0, between the walls at -wall_left and +wall_right.
        let zs = s.source_height;
        let zl = s.listener_height;
        let direct = (d * d + (zs - zl) * (zs - zl)).sqrt().max(0.3);
        let mut n = 0;
        // Taps are skipped by properties of the cover alone, so the layout stays the same
        // from block to block and every tap can glide.
        let mut push = |dist: f32, x: f32, gain: f32, order: u8| {
            if n >= MAX_TAPS {
                return;
            }
            let p = (x / dist.max(0.1)).clamp(-1.0, 1.0);
            let g = gain * direct / dist.max(direct);
            out[n] = Tap { delay: (dist - direct).max(0.0) / SPEED_OF_SOUND, left: g * ((1.0 - p) * 0.5).sqrt(), right: g * ((1.0 + p) * 0.5).sqrt(), order };
            n += 1;
        };
        let r = s.reflect;
        for li in -2i32..=2 {
            for odd in [false, true] {
                // Lateral images: 2 li W (order |2 li|) or 2 li W + 2 b (order |2 li - 1|),
                // with the right wall at b.
                let (x, lat) = if odd { (2.0 * li as f32 * w + 2.0 * s.wall_right, (2 * li - 1).unsigned_abs()) } else { (2.0 * li as f32 * w, (2 * li).unsigned_abs()) };
                if lat > 3 {
                    continue;
                }
                for vi in -2i32..=2 {
                    for flip in [false, true] {
                        let (z, ceil, floor) = if !flip {
                            (2.0 * vi as f32 * h + zs, vi.unsigned_abs(), vi.unsigned_abs())
                        } else if vi >= 1 {
                            (2.0 * vi as f32 * h - zs, vi as u32, (vi - 1) as u32)
                        } else {
                            (2.0 * vi as f32 * h - zs, (-vi) as u32, (1 - vi) as u32)
                        };
                        let order = lat + ceil + floor;
                        // The direct sound and the road's own reflection exist outdoors.
                        if (lat == 0 && ceil == 0) || order > 4 {
                            continue;
                        }
                        let mut g = r.powi((lat + ceil) as i32) * 0.9f32.powi(floor as i32) * s.early;
                        if ceil > 0 {
                            g *= s.roof;
                        }
                        if lat > 0 {
                            g *= s.walls;
                        }
                        if g < 1e-4 {
                            continue;
                        }
                        let dz = z - zl;
                        push((d * d + x * x + dz * dz).sqrt(), x, g, order.min(3) as u8);
                    }
                }
            }
        }
        // Faces: sound goes out to the face and back, over the edge of the opening. Always
        // two taps (silent when there is no face) so the layout never changes.
        for (dist, gain) in [(s.front, s.front_gain), (s.back, s.back_gain)] {
            let up = (h - zl).max(0.5);
            let dist = dist.max(0.0);
            push(2.0 * (dist * dist + up * up).sqrt() + d, 0.0, gain.max(0.0) * r * s.early, 1);
        }
        n
    }

    fn update_fdn(&mut self, s: &TunnelSpace) {
        let size = ((s.wall_left + s.wall_right + 2.0 * s.ceiling) / 30.0).clamp(0.5, 2.0);
        for i in 0..FDN {
            let len = ((FDN_MS[i] * size * self.rate / 1000.0) as usize).clamp(16, self.fdn[i].len() - 1);
            self.fdn_len[i] = len;
            self.fdn_gain[i] = 10f32.powf(-3.0 * len as f32 / (s.rt60 * self.rate));
        }
    }

    pub fn process(&mut self, io: &mut [[f32; 2]]) {
        let frames = io.len();
        if self.idle() {
            if self.started {
                self.clear();
            }
            return;
        }
        if frames == 0 {
            return;
        }
        let from = if self.started { self.space } else { TunnelSpace { amount: 0.0, ..self.target } };
        self.started = true;
        let k = 1.0 - (-(frames as f32 / self.rate) / SMOOTH).exp();
        let t = self.target;
        let to = TunnelSpace { amount: from.amount + (t.amount - from.amount) * k, late: from.late + (t.late - from.late) * k, ..t };
        self.space = to;
        let mut start = [Tap::default(); MAX_TAPS];
        let mut end = [Tap::default(); MAX_TAPS];
        let n0 = Self::build_taps(&from, &mut start);
        let n1 = Self::build_taps(&to, &mut end);
        let same = n0 == n1;
        self.update_fdn(&to);
        self.high_pass.highpass(to.low_cut, self.rate);
        let cut = [one_pole(to.bright, self.rate), one_pole(to.bright * 0.6, self.rate), one_pole(to.bright * 0.4, self.rate)];
        let fdn_cut = one_pole(to.bright * 0.6, self.rate);
        let (amount0, amount1) = (from.amount, to.amount);
        let late0 = self.late_gain;
        let late1 = to.late * amount1;
        self.late_gain = late1;
        let inv = 1.0 / frames as f32;
        let mut energy = 0.0;
        for (i, frame) in io.iter_mut().enumerate() {
            let a = (i as f32 + 1.0) * inv;
            self.ring[self.write] = (frame[0] + frame[1]) * 0.5;
            let mut er = [[0.0f32; 2]; 3];
            for j in 0..n1 {
                let e = end[j];
                let (delay, l, r) = if same {
                    let s = start[j];
                    (s.delay + (e.delay - s.delay) * a, s.left + (e.left - s.left) * a, s.right + (e.right - s.right) * a)
                } else {
                    (e.delay, e.left, e.right)
                };
                let pos = delay * self.rate + 1.0;
                let ip = pos as usize;
                // A receding portal can move beyond the recorded history.
                // Both interpolation samples must still be in the ring.
                if ip >= RING - 1 {
                    continue;
                }
                let f = pos - ip as f32;
                let i0 = (self.write + RING - ip) & MASK;
                let i1 = (i0 + RING - 1) & MASK;
                let v = self.ring[i0] + (self.ring[i1] - self.ring[i0]) * f;
                let g = e.order.clamp(1, 3) as usize - 1;
                er[g][0] += v * l;
                er[g][1] += v * r;
            }
            let amt = amount0 + (amount1 - amount0) * a;
            let mut early = [0.0f32; 2];
            for g in 0..3 {
                for c in 0..2 {
                    self.er_lp[g][c] += (er[g][c] - self.er_lp[g][c]) * cut[g];
                    early[c] += self.er_lp[g][c];
                }
            }
            let early = [self.high_pass.run(0, early[0] * amt), self.high_pass.run(1, early[1] * amt)];
            // The tail, fed by the early field.
            let feed = (early[0] + early[1]) * 0.5;
            let mut outs = [0.0f32; FDN];
            let mut sum = 0.0;
            for l in 0..FDN {
                let len = self.fdn[l].len();
                let y = self.fdn[l][(self.fdn_at[l] + len - self.fdn_len[l]) % len];
                self.fdn_lp[l] += (y - self.fdn_lp[l]) * fdn_cut;
                outs[l] = self.fdn_lp[l] * self.fdn_gain[l];
                sum += outs[l];
            }
            let house = sum * (2.0 / FDN as f32);
            let mut tail = [0.0f32; 2];
            for l in 0..FDN {
                let len = self.fdn[l].len();
                let at = self.fdn_at[l];
                self.fdn[l][at] = outs[l] - house + feed * if l % 2 == 0 { 0.5 } else { -0.5 };
                self.fdn_at[l] = (at + 1) % len;
                tail[l % 2] += outs[l];
            }
            let late = (late0 + (late1 - late0) * a) * 0.5;
            let wet = [early[0] + tail[0] * late, early[1] + tail[1] * late];
            energy += wet[0] * wet[0] + wet[1] * wet[1] + sum * sum;
            self.write = (self.write + 1) & MASK;
            frame[0] += wet[0];
            frame[1] += wet[1];
        }
        self.energy = energy * inv;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Low-passed noise: a car's spectrum falls off above a few hundred hertz.
    fn noise(n: usize, seed: u32) -> Vec<[f32; 2]> {
        let mut s = seed;
        let mut y = 0.0;
        (0..n)
            .map(|_| {
                s = s.wrapping_mul(1664525).wrapping_add(1013904223);
                let v = (s >> 8) as f32 / (1u32 << 24) as f32 - 0.5;
                y += (v - y) * 0.2;
                [y, y]
            })
            .collect()
    }

    fn rms(x: &[[f32; 2]]) -> f32 {
        (x.iter().map(|f| f[0] * f[0] + f[1] * f[1]).sum::<f32>() / (2 * x.len()) as f32).sqrt()
    }

    fn run(fx: &mut TunnelReverb, io: &mut [[f32; 2]]) {
        for block in io.chunks_mut(512) {
            fx.process(block);
        }
    }

    #[test]
    fn passes_through_untouched_outside() {
        let mut fx = TunnelReverb::new(48000.0);
        let input = noise(4800, 1);
        let mut io = input.clone();
        run(&mut fx, &mut io);
        assert!(io.iter().zip(&input).all(|(a, b)| a == b));
    }

    #[test]
    fn distant_portal_cannot_replay_recent_engine_audio() {
        let mut fx = TunnelReverb::new(48000.0);
        // Isolate a portal whose round trip is longer than the delay line.
        fx.set_space(TunnelSpace {
            amount: 1.0, front: 130.0, front_gain: 1.0,
            roof: 0.0, walls: 0.0, late: 0.0, ..Default::default()
        });
        let input = noise(RING, 3);
        let mut io = input.clone();
        run(&mut fx, &mut io);
        assert!(io == input);
    }

    #[test]
    fn inside_is_louder_and_returns_to_dry_after() {
        let mut fx = TunnelReverb::new(48000.0);
        let cover = Cover { length: 64.0, half_width: 9.9, ceiling: 5.0, roof: 1.0, walls: 1.0, reflect: 0.9, bright: 7000.0, low_cut: 300.0, early: 1.5, rt60: 2.0, late: 1.0, face: 0.5, depth: 1.0 };
        fx.set_space(cover.space(32.0, 0.0, 6.0, 2.3, 0.45));
        let input = noise(48000, 2);
        let mut io = input.clone();
        run(&mut fx, &mut io);
        let gain = 20.0 * (rms(&io[24000..]) / rms(&input[24000..])).log10();
        assert!(gain > 1.0 && gain < 12.0, "gain {gain}");
        fx.set_space(cover.space(400.0, 0.0, 6.0, 2.3, 0.45));
        let input = noise(96000, 3);
        let mut io = input.clone();
        run(&mut fx, &mut io);
        assert!(fx.idle());
        assert!(io[90000..].iter().zip(&input[90000..]).all(|(a, b)| a == b));
    }

    #[test]
    fn enclosure_rises_through_the_portal() {
        let c = Cover { length: 40.0, half_width: 9.9, ceiling: 5.0, roof: 1.0, walls: 1.0, reflect: 0.9, bright: 7000.0, low_cut: 300.0, early: 1.0, rt60: 2.0, late: 1.0, face: 0.5, depth: 1.0 };
        assert!(c.enclosure(-30.0) < 0.01);
        assert!((c.enclosure(0.0) - 0.5).abs() < 1e-6);
        assert!(c.enclosure(20.0) > 0.95);
        assert!(c.enclosure(-2.0) < c.enclosure(2.0));
        assert!(c.enclosure(70.0) < 0.01);
    }
}
