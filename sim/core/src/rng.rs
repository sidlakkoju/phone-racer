#[derive(Clone, Debug)]
pub struct Rng {
    state: u64,
    inc: u64,
    spare: Option<f64>,
}

impl Rng {
    pub fn new(seed: u64) -> Rng {
        let mut r = Rng { state: 0, inc: (0xda3e39cb94b95bdb_u64 << 1) | 1, spare: None };
        r.next_u32();
        r.state = r.state.wrapping_add(seed);
        r.next_u32();
        r
    }

    pub fn next_u32(&mut self) -> u32 {
        let old = self.state;
        self.state = old.wrapping_mul(6364136223846793005).wrapping_add(self.inc);
        let xorshifted = (((old >> 18) ^ old) >> 27) as u32;
        let rot = (old >> 59) as u32;
        xorshifted.rotate_right(rot)
    }

    pub fn randi(&mut self) -> u32 {
        self.next_u32()
    }

    pub fn randf(&mut self) -> f64 {
        self.next_u32() as f64 / 4294967296.0
    }

    pub fn randf_range(&mut self, from: f64, to: f64) -> f64 {
        from + (to - from) * self.randf()
    }

    pub fn randfn(&mut self, mean: f64, deviation: f64) -> f64 {
        if let Some(s) = self.spare.take() {
            return mean + deviation * s;
        }
        loop {
            let u = 2.0 * self.randf() - 1.0;
            let v = 2.0 * self.randf() - 1.0;
            let s = u * u + v * v;
            if s > 0.0 && s < 1.0 {
                let m = (-2.0 * s.ln() / s).sqrt();
                self.spare = Some(v * m);
                return mean + deviation * u * m;
            }
        }
    }
}
