use racer_core::rng::Rng;

#[derive(Clone, Debug)]
pub struct Bounds {
    pub lo: Vec<f64>,
    pub hi: Vec<f64>,
}

impl Bounds {
    pub fn clamp(&self, x: &mut [f64]) {
        for i in 0..x.len() {
            x[i] = x[i].clamp(self.lo[i], self.hi[i]);
        }
    }

    pub fn span(&self, i: usize) -> f64 {
        self.hi[i] - self.lo[i]
    }
}

pub trait Optimizer {
    fn ask(&mut self, rng: &mut Rng) -> Vec<Vec<f64>>;
    fn tell(&mut self, samples: &[Vec<f64>], fitness: &[f64]);
    fn mean(&self) -> &[f64];
    fn spread(&self) -> Vec<f64>;
}

fn order_of(fitness: &[f64]) -> Vec<usize> {
    let mut order: Vec<usize> = (0..fitness.len()).collect();
    order.sort_by(|a, b| fitness[*a].partial_cmp(&fitness[*b]).unwrap_or(std::cmp::Ordering::Equal));
    order
}

pub struct Cem {
    pub mean: Vec<f64>,
    pub sigma: Vec<f64>,
    pub bounds: Bounds,
    pub pop: usize,
    pub elite: usize,
    pub include_mean: bool,
}

impl Optimizer for Cem {
    fn ask(&mut self, rng: &mut Rng) -> Vec<Vec<f64>> {
        let mut out = Vec::with_capacity(self.pop);
        if self.include_mean {
            out.push(self.mean.clone());
            self.include_mean = false;
        }
        while out.len() < self.pop {
            let mut x: Vec<f64> = (0..self.mean.len()).map(|i| self.mean[i] + rng.randfn(0.0, 1.0) * self.sigma[i]).collect();
            self.bounds.clamp(&mut x);
            out.push(x);
        }
        out
    }

    fn tell(&mut self, samples: &[Vec<f64>], fitness: &[f64]) {
        let order = order_of(fitness);
        let n_elite = self.elite.min(order.len());
        let dims = self.mean.len();
        let mut new_mean = vec![0.0; dims];
        for e in 0..n_elite {
            let x = &samples[order[e]];
            for i in 0..dims {
                new_mean[i] += x[i] / n_elite as f64;
            }
        }
        for i in 0..dims {
            let mut var_sum = 0.0;
            for e in 0..n_elite {
                let d = samples[order[e]][i] - new_mean[i];
                var_sum += d * d;
            }
            let sd = (var_sum / n_elite as f64).sqrt();
            self.mean[i] += (new_mean[i] - self.mean[i]) * 0.7;
            self.sigma[i] = (self.sigma[i] + (sd - self.sigma[i]) * 0.5).max(self.bounds.span(i) * 0.004);
        }
    }

    fn mean(&self) -> &[f64] {
        &self.mean
    }

    fn spread(&self) -> Vec<f64> {
        self.sigma.clone()
    }
}

pub struct CmaEs {
    n: usize,
    lambda: usize,
    mu: usize,
    weights: Vec<f64>,
    mueff: f64,
    cc: f64,
    cs: f64,
    c1: f64,
    cmu: f64,
    damps: f64,
    chi_n: f64,
    mean: Vec<f64>,
    scale: Vec<f64>,
    sigma: f64,
    pc: Vec<f64>,
    ps: Vec<f64>,
    c: Vec<f64>,
    b: Vec<f64>,
    d: Vec<f64>,
    gen: usize,
    eigen_gen: usize,
    bounds: Bounds,
    include_mean: bool,
    zs: Vec<Vec<f64>>,
}

impl CmaEs {
    pub fn new(mean: Vec<f64>, sigma0: Vec<f64>, bounds: Bounds, lambda: usize, include_mean: bool) -> CmaEs {
        let n = mean.len();
        let lambda = lambda.max(4);
        let mu = lambda / 2;
        let mut weights: Vec<f64> = (0..mu).map(|i| ((mu as f64) + 0.5).ln() - ((i + 1) as f64).ln()).collect();
        let sum: f64 = weights.iter().sum();
        for w in weights.iter_mut() {
            *w /= sum;
        }
        let mueff = 1.0 / weights.iter().map(|w| w * w).sum::<f64>();
        let nf = n as f64;
        let cc = (4.0 + mueff / nf) / (nf + 4.0 + 2.0 * mueff / nf);
        let cs = (mueff + 2.0) / (nf + mueff + 5.0);
        let c1 = 2.0 / ((nf + 1.3) * (nf + 1.3) + mueff);
        let cmu = (1.0 - c1).min(2.0 * (mueff - 2.0 + 1.0 / mueff) / ((nf + 2.0) * (nf + 2.0) + mueff));
        let damps = 1.0 + 2.0 * (((mueff - 1.0) / (nf + 1.0)).sqrt() - 1.0).max(0.0) + cs;
        let chi_n = nf.sqrt() * (1.0 - 1.0 / (4.0 * nf) + 1.0 / (21.0 * nf * nf));
        let mut c = vec![0.0; n * n];
        let mut b = vec![0.0; n * n];
        for i in 0..n {
            c[i * n + i] = 1.0;
            b[i * n + i] = 1.0;
        }
        CmaEs {
            n,
            lambda,
            mu,
            weights,
            mueff,
            cc,
            cs,
            c1,
            cmu,
            damps,
            chi_n,
            mean,
            scale: sigma0,
            sigma: 1.0,
            pc: vec![0.0; n],
            ps: vec![0.0; n],
            c,
            b,
            d: vec![1.0; n],
            gen: 0,
            eigen_gen: 0,
            bounds,
            include_mean,
            zs: Vec::new(),
        }
    }

    fn update_eigen(&mut self) {
        let n = self.n;
        let (vals, vecs) = jacobi_eigen(&self.c, n);
        self.b = vecs;
        self.d = vals.iter().map(|v| v.max(1e-20).sqrt()).collect();
        self.eigen_gen = self.gen;
    }

    fn y_of(&self, z: &[f64]) -> Vec<f64> {
        let n = self.n;
        let mut y = vec![0.0; n];
        for i in 0..n {
            let mut s = 0.0;
            for j in 0..n {
                s += self.b[i * n + j] * self.d[j] * z[j];
            }
            y[i] = s;
        }
        y
    }
}

impl Optimizer for CmaEs {
    fn ask(&mut self, rng: &mut Rng) -> Vec<Vec<f64>> {
        let n = self.n;
        self.zs.clear();
        let mut out = Vec::with_capacity(self.lambda);
        for k in 0..self.lambda {
            let z: Vec<f64> = if k == 0 && self.include_mean { vec![0.0; n] } else { (0..n).map(|_| rng.randfn(0.0, 1.0)).collect() };
            let y = self.y_of(&z);
            let mut x: Vec<f64> = (0..n).map(|i| self.mean[i] + self.sigma * self.scale[i] * y[i]).collect();
            self.bounds.clamp(&mut x);
            out.push(x);
            self.zs.push(z);
        }
        self.include_mean = false;
        out
    }

    fn tell(&mut self, samples: &[Vec<f64>], fitness: &[f64]) {
        let n = self.n;
        let order = order_of(fitness);
        let old = self.mean.clone();
        let ys: Vec<Vec<f64>> = samples
            .iter()
            .map(|x| (0..n).map(|i| (x[i] - old[i]) / (self.sigma * self.scale[i])).collect())
            .collect();
        let mut yw = vec![0.0; n];
        for (k, w) in self.weights.iter().enumerate() {
            let y = &ys[order[k]];
            for i in 0..n {
                yw[i] += w * y[i];
            }
        }
        for i in 0..n {
            self.mean[i] = old[i] + self.sigma * self.scale[i] * yw[i];
        }
        let mut bt_yw = vec![0.0; n];
        for j in 0..n {
            let mut s = 0.0;
            for i in 0..n {
                s += self.b[i * n + j] * yw[i];
            }
            bt_yw[j] = s / self.d[j];
        }
        let mut c_inv_sqrt_yw = vec![0.0; n];
        for i in 0..n {
            let mut s = 0.0;
            for j in 0..n {
                s += self.b[i * n + j] * bt_yw[j];
            }
            c_inv_sqrt_yw[i] = s;
        }
        let k_ps = (self.cs * (2.0 - self.cs) * self.mueff).sqrt();
        for i in 0..n {
            self.ps[i] = (1.0 - self.cs) * self.ps[i] + k_ps * c_inv_sqrt_yw[i];
        }
        let ps_norm = self.ps.iter().map(|v| v * v).sum::<f64>().sqrt();
        self.gen += 1;
        let hsig = ps_norm / (1.0 - (1.0 - self.cs).powi(2 * self.gen as i32)).sqrt() / self.chi_n < 1.4 + 2.0 / (n as f64 + 1.0);
        let k_pc = (self.cc * (2.0 - self.cc) * self.mueff).sqrt();
        for i in 0..n {
            self.pc[i] = (1.0 - self.cc) * self.pc[i] + if hsig { k_pc * yw[i] } else { 0.0 };
        }
        let delta_h = if hsig { 0.0 } else { self.cc * (2.0 - self.cc) };
        for i in 0..n {
            for j in 0..=i {
                let mut rank_mu = 0.0;
                for (k, w) in self.weights.iter().enumerate() {
                    let y = &ys[order[k]];
                    rank_mu += w * y[i] * y[j];
                }
                let v = (1.0 - self.c1 - self.cmu) * self.c[i * n + j]
                    + self.c1 * (self.pc[i] * self.pc[j] + delta_h * self.c[i * n + j])
                    + self.cmu * rank_mu;
                self.c[i * n + j] = v;
                self.c[j * n + i] = v;
            }
        }
        self.sigma *= ((self.cs / self.damps) * (ps_norm / self.chi_n - 1.0)).exp();
        self.sigma = self.sigma.clamp(1e-6, 4.0);
        let every = ((self.lambda as f64) / ((self.c1 + self.cmu) * n as f64 * 10.0)).max(1.0) as usize;
        if self.gen - self.eigen_gen >= every {
            self.update_eigen();
        }
        self.bounds.clamp(&mut self.mean);
        let _ = self.mu;
    }

    fn mean(&self) -> &[f64] {
        &self.mean
    }

    fn spread(&self) -> Vec<f64> {
        let n = self.n;
        (0..n).map(|i| self.sigma * self.scale[i] * self.c[i * n + i].sqrt()).collect()
    }
}

pub fn jacobi_eigen(a: &[f64], n: usize) -> (Vec<f64>, Vec<f64>) {
    let mut m = a.to_vec();
    let mut v = vec![0.0; n * n];
    for i in 0..n {
        v[i * n + i] = 1.0;
    }
    for _sweep in 0..100 {
        let mut off = 0.0;
        for i in 0..n {
            for j in (i + 1)..n {
                off += m[i * n + j] * m[i * n + j];
            }
        }
        if off < 1e-22 {
            break;
        }
        for p in 0..n {
            for q in (p + 1)..n {
                let apq = m[p * n + q];
                if apq.abs() < 1e-300 {
                    continue;
                }
                let app = m[p * n + p];
                let aqq = m[q * n + q];
                let theta = (aqq - app) / (2.0 * apq);
                let t = theta.signum() / (theta.abs() + (theta * theta + 1.0).sqrt());
                let t = if theta == 0.0 { 1.0 } else { t };
                let c = 1.0 / (t * t + 1.0).sqrt();
                let s = t * c;
                for k in 0..n {
                    let mkp = m[k * n + p];
                    let mkq = m[k * n + q];
                    m[k * n + p] = c * mkp - s * mkq;
                    m[k * n + q] = s * mkp + c * mkq;
                }
                for k in 0..n {
                    let mpk = m[p * n + k];
                    let mqk = m[q * n + k];
                    m[p * n + k] = c * mpk - s * mqk;
                    m[q * n + k] = s * mpk + c * mqk;
                }
                for k in 0..n {
                    let vkp = v[k * n + p];
                    let vkq = v[k * n + q];
                    v[k * n + p] = c * vkp - s * vkq;
                    v[k * n + q] = s * vkp + c * vkq;
                }
            }
        }
    }
    ((0..n).map(|i| m[i * n + i]).collect(), v)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rosen(x: &[f64]) -> f64 {
        let mut s = 0.0;
        for i in 0..x.len() - 1 {
            s += 100.0 * (x[i + 1] - x[i] * x[i]).powi(2) + (1.0 - x[i]).powi(2);
        }
        s
    }

    fn run(opt: &mut dyn Optimizer, gens: usize) -> f64 {
        let mut rng = Rng::new(3);
        let mut best = f64::INFINITY;
        for _ in 0..gens {
            let xs = opt.ask(&mut rng);
            let f: Vec<f64> = xs.iter().map(|x| rosen(x)).collect();
            for v in &f {
                best = best.min(*v);
            }
            opt.tell(&xs, &f);
        }
        best
    }

    #[test]
    fn cma_beats_cem_on_rosenbrock() {
        let n = 10;
        let bounds = Bounds { lo: vec![-5.0; n], hi: vec![5.0; n] };
        let mut cma = CmaEs::new(vec![-1.0; n], vec![0.5; n], bounds.clone(), 16, false);
        let mut cem = Cem { mean: vec![-1.0; n], sigma: vec![0.5; n], bounds, pop: 16, elite: 5, include_mean: false };
        let a = run(&mut cma, 800);
        let b = run(&mut cem, 800);
        eprintln!("cma {a} cem {b}");
        assert!(a < 1e-2, "cma {a}");
        assert!(a < b, "cma {a} cem {b}");
    }
}
