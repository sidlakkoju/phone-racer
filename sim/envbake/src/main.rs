use std::f64::consts::PI;
use std::fs::File;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::Path;

struct Hdr {
    w: usize,
    h: usize,
    rgbe: Vec<[u8; 4]>,
}

impl Hdr {
    fn texel(&self, x: usize, y: usize) -> [f32; 3] {
        let p = self.rgbe[y * self.w + x];
        if p[3] == 0 {
            return [0.0; 3];
        }
        let f = 2f32.powi(p[3] as i32 - 136);
        [p[0] as f32 * f, p[1] as f32 * f, p[2] as f32 * f]
    }
}

fn read_hdr(path: &Path) -> Hdr {
    let mut r = BufReader::with_capacity(1 << 24, File::open(path).expect("open hdr"));
    let mut line = String::new();
    loop {
        line.clear();
        r.read_line(&mut line).expect("header");
        if line.trim().is_empty() {
            break;
        }
    }
    line.clear();
    r.read_line(&mut line).expect("size line");
    let parts: Vec<&str> = line.split_whitespace().collect();
    assert!(parts.len() == 4 && parts[0] == "-Y" && parts[2] == "+X", "unsupported orientation {line}");
    let h: usize = parts[1].parse().unwrap();
    let w: usize = parts[3].parse().unwrap();
    let mut rgbe = vec![[0u8; 4]; w * h];
    let mut scan = vec![0u8; w * 4];
    for y in 0..h {
        let mut head = [0u8; 4];
        r.read_exact(&mut head).unwrap();
        if head[0] != 2 || head[1] != 2 || (head[2] as usize) << 8 | head[3] as usize != w {
            panic!("only new-style RLE scanlines are supported");
        }
        for c in 0..4 {
            let mut x = 0;
            while x < w {
                let mut b = [0u8; 1];
                r.read_exact(&mut b).unwrap();
                let n = b[0] as usize;
                if n > 128 {
                    let run = n - 128;
                    r.read_exact(&mut b).unwrap();
                    for k in 0..run {
                        scan[(x + k) * 4 + c] = b[0];
                    }
                    x += run;
                } else {
                    let mut buf = vec![0u8; n];
                    r.read_exact(&mut buf).unwrap();
                    for k in 0..n {
                        scan[(x + k) * 4 + c] = buf[k];
                    }
                    x += n;
                }
            }
        }
        for x in 0..w {
            rgbe[y * w + x] = [scan[x * 4], scan[x * 4 + 1], scan[x * 4 + 2], scan[x * 4 + 3]];
        }
    }
    Hdr { w, h, rgbe }
}

fn lum(c: [f32; 3]) -> f64 {
    0.2126 * c[0] as f64 + 0.7152 * c[1] as f64 + 0.0722 * c[2] as f64
}

fn dir_of(hdr: &Hdr, x: f64, y: f64) -> [f64; 3] {
    let az = x / hdr.w as f64 * 2.0 * PI;
    let el = PI * 0.5 - y / hdr.h as f64 * PI;
    [el.cos() * az.sin(), el.sin(), -el.cos() * az.cos()]
}

fn dot(a: [f64; 3], b: [f64; 3]) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

struct Sun {
    dir: [f64; 3],
    irradiance: [f64; 3],
    bg: [f64; 3],
    radius: f64,
    threshold: f64,
}

fn find_sun(hdr: &Hdr) -> Sun {
    let (mut best, mut bx, mut by) = (0.0, 0, 0);
    for y in 0..hdr.h / 2 {
        for x in 0..hdr.w {
            let l = lum(hdr.texel(x, y));
            if l > best {
                best = l;
                bx = x;
                by = y;
            }
        }
    }
    let peak = dir_of(hdr, bx as f64 + 0.5, by as f64 + 0.5);
    let rad = |deg: f64| deg * PI / 180.0;
    let px_per_rad = hdr.w as f64 / (2.0 * PI);
    let reach = (rad(8.0) * px_per_rad).ceil() as i64;
    let mut ring = Vec::new();
    let each = |f: &mut dyn FnMut(usize, usize, [f64; 3], f64)| {
        for dy in -reach..=reach {
            let y = by as i64 + dy;
            if y < 0 || y >= hdr.h as i64 {
                continue;
            }
            let el = PI * 0.5 - (y as f64 + 0.5) / hdr.h as f64 * PI;
            let span = ((reach as f64) / el.cos().max(0.05)).ceil() as i64;
            for dx in -span..=span {
                let x = (bx as i64 + dx).rem_euclid(hdr.w as i64) as usize;
                let d = dir_of(hdr, x as f64 + 0.5, y as f64 + 0.5);
                let ang = dot(d, peak).clamp(-1.0, 1.0).acos();
                f(x, y as usize, d, ang);
            }
        }
    };
    each(&mut |x, y, _d, ang| {
        if ang > rad(4.0) && ang < rad(7.0) {
            ring.push(lum(hdr.texel(x, y)));
        }
    });
    ring.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let bg_l = ring[ring.len() / 2];
    let mut bg = [0.0; 3];
    let mut nb = 0.0f64;
    each(&mut |x, y, _d, ang| {
        if ang > rad(4.0) && ang < rad(7.0) {
            let c = hdr.texel(x, y);
            if lum(c) <= bg_l * 1.5 {
                for k in 0..3 {
                    bg[k] += c[k] as f64;
                }
                nb += 1.0;
            }
        }
    });
    for k in 0..3 {
        bg[k] /= nb.max(1.0);
    }
    let threshold = (bg_l * 4.0).max(best * 0.002);
    let dw = (2.0 * PI / hdr.w as f64) * (PI / hdr.h as f64);
    let mut e = [0.0; 3];
    let mut cen = [0.0; 3];
    let mut far: f64 = 0.0;
    each(&mut |x, y, d, ang| {
        if ang > rad(4.0) {
            return;
        }
        let c = hdr.texel(x, y);
        let l = lum(c);
        if l < threshold {
            return;
        }
        let el = PI * 0.5 - (y as f64 + 0.5) / hdr.h as f64 * PI;
        let w = dw * el.cos();
        let excess = l - bg_l;
        for k in 0..3 {
            e[k] += (c[k] as f64 - bg[k]).max(0.0) * w;
            cen[k] += d[k] * excess * w;
        }
        far = far.max(ang);
    });
    let n = dot(cen, cen).sqrt().max(1e-12);
    Sun { dir: [cen[0] / n, cen[1] / n, cen[2] / n], irradiance: e, bg, radius: far + rad(0.3), threshold }
}

fn sample_clean(hdr: &Hdr, sun: &Sun, x: usize, y: usize) -> [f32; 3] {
    let c = hdr.texel(x, y);
    if lum(c) >= sun.threshold {
        let d = dir_of(hdr, x as f64 + 0.5, y as f64 + 0.5);
        if dot(d, sun.dir) > sun.radius.cos() {
            return [sun.bg[0] as f32, sun.bg[1] as f32, sun.bg[2] as f32];
        }
    }
    c
}

fn rgbe(c: [f32; 3]) -> [u8; 4] {
    let m = c[0].max(c[1]).max(c[2]);
    if m < 1e-32 {
        return [0; 4];
    }
    let e = m.log2().floor() as i32 + 1;
    let f = 256.0 / 2f32.powi(e);
    let q = |v: f32| (v * f).clamp(0.0, 255.0) as u8;
    [q(c[0]), q(c[1]), q(c[2]), (e + 128) as u8]
}

// Replaces the sun and its aureole (everything within 4 degrees, the inner edge of the ring
// `find_sun` takes the background from) with a smooth fill from the sky on that circle, for
// presets whose shader draws its own sun. Left in, the disc is thousands of times brighter
// than the sky, so the mip the shader reads as a blur for cloud detail has a hot block of
// texels around it, which shows as a rectangle; a flat patch or the leftover aureole would
// show as a second, misplaced glow. The fill is the Poisson integral of the circle, the
// harmonic function with those edge values, so it meets the sky without a seam.
fn cut_sun(hdr: &mut Hdr, sun: &Sun) -> usize {
    const EDGE: usize = 512;
    let r_out = 4.0 * PI / 180.0;
    let up = if sun.dir[1].abs() < 0.9 { [0.0, 1.0, 0.0] } else { [1.0, 0.0, 0.0] };
    let cross = |a: [f64; 3], b: [f64; 3]| [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
    let norm = |a: [f64; 3]| {
        let n = dot(a, a).sqrt();
        [a[0] / n, a[1] / n, a[2] / n]
    };
    let e1 = norm(cross(up, sun.dir));
    let e2 = cross(sun.dir, e1);
    let texel_of = |hdr: &Hdr, d: [f64; 3]| -> (usize, usize) {
        let az = d[0].atan2(-d[2]).rem_euclid(2.0 * PI);
        let el = d[1].clamp(-1.0, 1.0).asin();
        let x = ((az / (2.0 * PI) * hdr.w as f64) as usize).min(hdr.w - 1);
        let y = (((PI * 0.5 - el) / PI * hdr.h as f64) as usize).min(hdr.h - 1);
        (x, y)
    };
    let at = |ang: f64, th: f64| -> [f64; 3] {
        let (s, c) = ang.sin_cos();
        let t = [e1[0] * th.cos() + e2[0] * th.sin(), e1[1] * th.cos() + e2[1] * th.sin(), e1[2] * th.cos() + e2[2] * th.sin()];
        [sun.dir[0] * c + t[0] * s, sun.dir[1] * c + t[1] * s, sun.dir[2] * c + t[2] * s]
    };
    // Edge values, each a 5x5 texel average so single noisy texels don't streak inwards.
    let edge: Vec<[f64; 3]> = (0..EDGE)
        .map(|i| {
            let (x, y) = texel_of(hdr, at(r_out, i as f64 / EDGE as f64 * 2.0 * PI));
            let mut acc = [0.0; 3];
            for dy in -2i64..=2 {
                for dx in -2i64..=2 {
                    let yy = (y as i64 + dy).clamp(0, hdr.h as i64 - 1) as usize;
                    let xx = (x as i64 + dx).rem_euclid(hdr.w as i64) as usize;
                    let c = hdr.texel(xx, yy);
                    for k in 0..3 {
                        acc[k] += c[k] as f64 / 25.0;
                    }
                }
            }
            acc
        })
        .collect();
    let px_per_rad = hdr.w as f64 / (2.0 * PI);
    let reach = (r_out * px_per_rad).ceil() as i64 + 2;
    let (cx, cy) = texel_of(hdr, sun.dir);
    let mut n = 0;
    for y in (cy as i64 - reach).max(0)..(cy as i64 + reach + 1).min(hdr.h as i64) {
        let row_el = PI * 0.5 - (y as f64 + 0.5) / hdr.h as f64 * PI;
        let span = ((reach as f64) / row_el.cos().max(0.05)).ceil() as i64;
        for dx in -span..=span {
            let x = (cx as i64 + dx).rem_euclid(hdr.w as i64) as usize;
            let d = dir_of(hdr, x as f64 + 0.5, y as f64 + 0.5);
            let ang = dot(d, sun.dir).clamp(-1.0, 1.0).acos();
            if ang >= r_out {
                continue;
            }
            let rho = ang / r_out;
            let phi = dot(d, e2).atan2(dot(d, e1));
            let mut acc = [0.0; 3];
            let mut wsum = 0.0;
            for (i, b) in edge.iter().enumerate() {
                let th = i as f64 / EDGE as f64 * 2.0 * PI;
                let w = (1.0 - rho * rho) / (1.0 - 2.0 * rho * (th - phi).cos() + rho * rho);
                for k in 0..3 {
                    acc[k] += b[k] * w;
                }
                wsum += w;
            }
            hdr.rgbe[y as usize * hdr.w + x] = rgbe([(acc[0] / wsum) as f32, (acc[1] / wsum) as f32, (acc[2] / wsum) as f32]);
            n += 1;
        }
    }
    n
}

fn resample(hdr: &Hdr, out_w: usize, out_h: usize, row0: f64, row1: f64) -> Vec<[f32; 3]> {
    let fetch = |x: usize, y: usize| hdr.texel(x, y);
    let sx = hdr.w as f64 / out_w as f64;
    let sy = (row1 - row0) / out_h as f64;
    let spans = |a: f64, b: f64| -> Vec<(i64, f64)> {
        let mut v = Vec::new();
        let mut p = a;
        while p < b - 1e-9 {
            let cell = p.floor();
            let next = (cell + 1.0).min(b);
            v.push((cell as i64, next - p));
            p = next;
        }
        v
    };
    let xs: Vec<Vec<(i64, f64)>> = (0..out_w).map(|i| spans(i as f64 * sx, (i + 1) as f64 * sx)).collect();
    let mut out = vec![[0f32; 3]; out_w * out_h];
    let threads = std::thread::available_parallelism().map(|n| n.get()).unwrap_or(8);
    let chunk = out_h.div_ceil(threads);
    std::thread::scope(|scope| {
        for (t, part) in out.chunks_mut(chunk * out_w).enumerate() {
            let xs = &xs;
            let fetch = &fetch;
            scope.spawn(move || {
                for (r, row) in part.chunks_mut(out_w).enumerate() {
                    let j = t * chunk + r;
                    let ys = spans(row0 + j as f64 * sy, row0 + (j + 1) as f64 * sy);
                    for (i, px) in row.iter_mut().enumerate() {
                        let mut acc = [0f64; 3];
                        let mut wsum = 0.0f64;
                        for &(yy, wy) in &ys {
                            let y = yy.clamp(0, hdr.h as i64 - 1) as usize;
                            for &(xx, wx) in &xs[i] {
                                let x = xx.rem_euclid(hdr.w as i64) as usize;
                                let c = fetch(x, y);
                                let w = wx * wy;
                                for k in 0..3 {
                                    acc[k] += c[k] as f64 * w;
                                }
                                wsum += w;
                            }
                        }
                        *px = [(acc[0] / wsum) as f32, (acc[1] / wsum) as f32, (acc[2] / wsum) as f32];
                    }
                }
            });
        }
    });
    out
}

fn f16(v: f32) -> u16 {
    let v = v.clamp(0.0, 65000.0);
    let bits = v.to_bits();
    let exp = ((bits >> 23) & 0xff) as i32 - 127 + 15;
    let mant = bits & 0x7f_ffff;
    if v == 0.0 || exp < -10 {
        return 0;
    }
    if exp <= 0 {
        let m = (mant | 0x80_0000) >> (1 - exp);
        return ((m + 0x1000) >> 13) as u16;
    }
    let h = ((exp as u32) << 10) | (mant >> 13);
    let round = (mant >> 12) & 1;
    (h + round) as u16
}

fn write_rgbh(path: &Path, w: usize, h: usize, px: &[[f32; 3]]) {
    let mut f = std::io::BufWriter::new(File::create(path).expect("create"));
    f.write_all(b"RGBH").unwrap();
    f.write_all(&(w as u32).to_le_bytes()).unwrap();
    f.write_all(&(h as u32).to_le_bytes()).unwrap();
    let mut buf = Vec::with_capacity(w * 6);
    for row in px.chunks(w) {
        buf.clear();
        for c in row {
            for k in 0..3 {
                buf.extend_from_slice(&f16(c[k]).to_le_bytes());
            }
        }
        f.write_all(&buf).unwrap();
    }
    println!("wrote {} ({}x{})", path.display(), w, h);
}

fn round4(v: f64) -> usize {
    ((v / 4.0).round() as usize).max(1) * 4
}

fn band(hdr: &Hdr, width: usize, bottom_deg: f64, tile_max: usize, pad: usize, out: &Path, name: &str) -> (usize, usize, usize) {
    let height = round4(width as f64 * 0.5 * (90.0 + bottom_deg) / 180.0);
    let row1 = (90.0 + bottom_deg) / 180.0 * hdr.h as f64;
    let tiles = width.div_ceil(tile_max - 2 * pad);
    let core = width / tiles;
    assert!(core * tiles == width && core % 4 == 0, "band width must split into tiles of multiples of 4");
    let full = resample(hdr, width, height, 0.0, row1);
    for t in 0..tiles {
        let tw = core + 2 * pad;
        let mut px = vec![[0f32; 3]; tw * height];
        for y in 0..height {
            for x in 0..tw {
                let sx = (t * core + x) as i64 - pad as i64;
                px[y * tw + x] = full[y * width + sx.rem_euclid(width as i64) as usize];
            }
        }
        write_rgbh(&out.join(format!("{name}_band_{t}.rgbh")), tw, height, &px);
    }
    (tiles, core, height)
}

fn main() {
    let mut args: Vec<String> = std::env::args().collect();
    let cut = args.iter().any(|a| a == "--cut-sun");
    args.retain(|a| a != "--cut-sun");
    if args.len() < 5 {
        eprintln!("usage: env_bake [--cut-sun] <in.hdr> <out_dir> <name> <band_width> [bottom_deg=10] [tile_max=16384]");
        std::process::exit(2);
    }
    let input = Path::new(&args[1]);
    let out = Path::new(&args[2]);
    let name = &args[3];
    let band_w: usize = args[4].parse().unwrap();
    let bottom: f64 = args.get(5).map(|s| s.parse().unwrap()).unwrap_or(10.0);
    let tile_max: usize = args.get(6).map(|s| s.parse().unwrap()).unwrap_or(16384);
    std::fs::create_dir_all(out).unwrap();
    let t0 = std::time::Instant::now();
    let mut hdr = read_hdr(input);
    println!("read {}x{} in {:.1}s", hdr.w, hdr.h, t0.elapsed().as_secs_f64());
    let sun = find_sun(&hdr);
    let el = sun.dir[1].asin().to_degrees();
    let az = sun.dir[0].atan2(-sun.dir[2]).to_degrees().rem_euclid(360.0);
    let dw = (2.0 * PI / hdr.w as f64) * (PI / hdr.h as f64);
    let mut sky = [0.0f64; 3];
    let mut horizon = [0.0f64; 3];
    let mut hn = 0.0f64;
    let mut zenith = [0.0f64; 3];
    let mut zn = 0.0f64;
    for y in (0..hdr.h / 2).step_by(2) {
        let e = PI * 0.5 - (y as f64 + 0.5) / hdr.h as f64 * PI;
        for x in (0..hdr.w).step_by(2) {
            let c = sample_clean(&hdr, &sun, x, y);
            let w = dw * 4.0 * e.cos() * e.sin();
            for k in 0..3 {
                sky[k] += c[k] as f64 * w;
            }
            if e.to_degrees() < 4.0 {
                for k in 0..3 {
                    horizon[k] += c[k] as f64 * e.cos();
                }
                hn += e.cos();
            }
            if e.to_degrees() > 75.0 {
                for k in 0..3 {
                    zenith[k] += c[k] as f64 * e.cos();
                }
                zn += e.cos();
            }
        }
    }
    for k in 0..3 {
        horizon[k] /= hn.max(1e-9);
        zenith[k] /= zn.max(1e-9);
    }
    if cut {
        println!("cut the sun from the band ({} texels)", cut_sun(&mut hdr, &sun));
    }
    let (tiles, core, height) = band(&hdr, band_w, bottom, tile_max, 16, out, name);
    let fb_w = 2048;
    let (_, _, fb_h) = band(&hdr, fb_w, bottom, 16384, 0, out, &format!("{name}_fallback"));
    let json = format!(
        "{{\n  \"source\": \"{}\",\n  \"source_size\": [{}, {}],\n  \"sun_dir\": [{:.6}, {:.6}, {:.6}],\n  \"sun_elevation_deg\": {:.3},\n  \"sun_azimuth_deg\": {:.3},\n  \"sun_irradiance\": [{:.4}, {:.4}, {:.4}],\n  \"sun_radius_deg\": {:.3},\n  \"sky_irradiance\": [{:.4}, {:.4}, {:.4}],\n  \"horizon\": [{:.4}, {:.4}, {:.4}],\n  \"zenith\": [{:.4}, {:.4}, {:.4}],\n  \"band\": {{\"width\": {}, \"height\": {}, \"tiles\": {}, \"core\": {}, \"pad\": 16, \"bottom_deg\": {}}},\n  \"fallback\": {{\"width\": {}, \"height\": {}}}\n}}\n",
        input.file_name().unwrap().to_string_lossy(),
        hdr.w, hdr.h,
        sun.dir[0], sun.dir[1], sun.dir[2], el, az,
        sun.irradiance[0], sun.irradiance[1], sun.irradiance[2],
        sun.radius.to_degrees(),
        sky[0], sky[1], sky[2],
        horizon[0], horizon[1], horizon[2],
        zenith[0], zenith[1], zenith[2],
        band_w, height, tiles, core, bottom, fb_w, fb_h,
    );
    std::fs::write(out.join(format!("{name}.json")), &json).unwrap();
    print!("{json}");
    println!("done in {:.1}s", t0.elapsed().as_secs_f64());
}
