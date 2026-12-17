//! One continuous stereo source for a bank of valves. Mixing ten identical
//! samples would either comb-filter or jump in level when valves coincide.
use super::{Biquad, EngineControl, Rng};
use crate::flight::LIMITS;

#[derive(Clone, Copy, Default)]
pub struct Jets {
    level: f32,
    rear: f32,
}

impl Jets {
    pub fn from_forces(forces: &[f64]) -> Self {
        // Actual newtons, after regulation. Normalising each valve by its
        // current limit would make a nearly empty tank sound full.
        let mut total = 0.0_f32;
        let mut rear = 0.0;
        for (i, (&force, limit)) in forces.iter().zip(LIMITS).enumerate() {
            if force.is_finite() && force > 0.0 {
                let f = force.min(limit) as f32;
                total += f;
                if (4..8).contains(&i) {
                    rear += f;
                }
            }
        }
        Self {
            level: (total / 80000.0).min(1.2).powf(0.72),
            rear: rear / total.max(1.0),
        }
    }
}

pub(super) struct GasVoice {
    rng: Rng,
    body: Biquad,
    low: Biquad,
    rush: [Biquad; 2],
    hiss: [Biquad; 2],
    air: [Biquad; 2],
    gust: Biquad,
    attack: f32,
    release: f32,
    settle: f32,
    envelope: f32,
    average: f32,
    rear: f32,
    rate_gain: f32,
    gain: f32,
}

impl GasVoice {
    pub(super) fn new(rate: f32) -> Self {
        let follow = |seconds: f32| 1.0 - (-1.0 / (seconds * rate)).exp();
        Self {
            rng: Rng(0x347c_18da),
            body: Biquad::bandpass(218.0, 0.78, rate),
            low: Biquad::lowpass(595.0, 0.68, rate),
            rush: [Biquad::bandpass(790.0, 0.64, rate); 2],
            hiss: [Biquad::bandpass(4200.0, 0.72, rate); 2],
            air: [Biquad::lowpass(6500.0, 0.72, rate); 2],
            gust: Biquad::lowpass(32.0, 0.65, rate),
            attack: follow(0.004),
            release: follow(0.045),
            settle: follow(0.105),
            envelope: 0.0,
            average: 0.0,
            rear: 0.0,
            rate_gain: (rate / 48000.0).sqrt(),
            gain: 0.0,
        }
    }

    pub(super) fn mix(&mut self, jets: Jets, ctl: &EngineControl, out: &mut [[f32; 2]]) {
        if jets.level == 0.0 && self.envelope < 1e-5 {
            self.average = 0.0;
            self.envelope = 0.0;
            return;
        }
        let cabin = ctl.cabin.clamp(0.0, 1.0);
        let gain = self.rate_gain * ctl.gain * (1.0 - 0.32 * cabin);
        for frame in out {
            // Only a significant rise above recent flow produces the bright
            // pressure front. Don't retrigger a sample on each control tick.
            let k = if jets.level > self.envelope { self.attack } else { self.release };
            self.envelope += k * (jets.level - self.envelope);
            self.average += self.settle * (self.envelope - self.average);
            if jets.level > 0.0 {
                self.rear += self.attack * (jets.rear - self.rear);
            }
            self.gain += self.attack * (gain - self.gain);
            let burst = (self.envelope - self.average).max(0.0) * self.envelope.sqrt();
            // Air keeps rushing briefly as the low roar falls away.
            let tail = (self.average - self.envelope).max(0.0) * self.average;
            let gust = self.gust.run(self.rng.bipolar());
            let level = self.gain * (self.envelope + 0.90 * burst) * (1.0 + 6.0 * gust).clamp(0.55, 1.45);
            let edge = self.gain * (0.105 * self.envelope + 0.50 * burst * burst + 0.19 * tail) * (1.0 - 0.8 * cabin);
            // A centred low roar, wider turbulent mids and a short, soft
            // valve hiss. Separate random streams in time, no delayed copies.
            let body = self.low.run(self.body.run(self.rng.bipolar())) * (1.60 + 1.32 * self.rear);
            let shared = self.rng.bipolar();
            for (i, sample) in frame.iter_mut().enumerate() {
                let rush = self.rush[i].run(0.8 * shared + 0.6 * self.rng.bipolar());
                let hiss = self.hiss[i].run(self.rng.bipolar());
                let air = self.air[i].run(hiss);
                let x = level * (body + 0.47 * rush) + edge * air;
                *sample += x / (1.0 + 1.8 * x * x).sqrt();
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rms(frames: &[[f32; 2]]) -> f32 {
        (frames.iter().flatten().map(|x| x * x).sum::<f32>() / (frames.len() * 2) as f32).sqrt()
    }

    #[test]
    fn valves_follow_applied_force_including_blowdown() {
        let mut forces = [0.0; LIMITS.len()];
        for i in 0..forces.len() {
            forces[i] = LIMITS[i];
            let full = Jets::from_forces(&forces);
            assert_eq!(full.rear, if (4..8).contains(&i) { 1.0 } else { 0.0 });
            forces[i] *= 0.2;
            let low = Jets::from_forces(&forces);
            assert!(low.level > 0.0 && low.level < full.level * 0.4);
            forces[i] = 0.0;
        }
        assert_eq!(Jets::from_forces(&[f64::NAN, -1.0, f64::INFINITY]).level, 0.0);
        assert_eq!(Jets::from_forces(&[]).level, 0.0);
    }

    #[test]
    fn attack_settles_and_cuts_to_silence_at_device_rates() {
        let ctl = EngineControl::default();
        let mut forces = [0.0; LIMITS.len()];
        forces[4..8].fill(20000.0);
        for rate in [44100, 48000, 96000] {
            let mut gas = GasVoice::new(rate as f32);
            let mut frames = vec![[0.0; 2]; rate * 2];
            let (burn, off) = frames.split_at_mut(rate);
            gas.mix(Jets::from_forces(&forces), &ctl, burn);
            assert!(rms(&burn[..rate / 12]) > 1.2 * rms(&burn[rate / 2..]));
            assert!(rms(&burn[..8]) < 0.01);
            for block in off.chunks_mut(256) {
                gas.mix(Jets::default(), &ctl, block);
            }
            assert!(rms(&off[..rate / 50]) > 0.02);
            assert!(off[rate * 3 / 4..].iter().flatten().all(|x| *x == 0.0));
            assert!(frames.iter().flatten().all(|x| x.abs() < 0.75));
        }
    }
}
