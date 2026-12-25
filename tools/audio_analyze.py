#!/usr/bin/env python3
import argparse
import cmath
import csv
import math
import os
import struct
import sys
import wave
import zlib

N = 4096
HOP = 2048


def read_wav(path):
    with wave.open(path, "rb") as w:
        channels = w.getnchannels()
        rate = w.getframerate()
        raw = w.readframes(w.getnframes())
    samples = struct.unpack("<%dh" % (len(raw) // 2), raw)
    return samples, channels, rate


def make_fft(n):
    bits = n.bit_length() - 1
    rev = [0] * n
    for i in range(n):
        rev[i] = (rev[i >> 1] >> 1) | ((i & 1) << (bits - 1))
    roots = [cmath.exp(-2j * math.pi * k / n) for k in range(n // 2)]

    def fft(x):
        a = [x[r] for r in rev]
        size = 2
        while size <= n:
            half = size // 2
            step = n // size
            for start in range(0, n, size):
                k = 0
                for j in range(start, start + half):
                    t = a[j + half] * roots[k]
                    a[j + half] = a[j] - t
                    a[j] = a[j] + t
                    k += step
            size *= 2
        return a

    return fft


def write_png(path, width, height, rows):
    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    raw = b"".join(b"\x00" + bytes(row) for row in rows)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(raw, 6)))
        f.write(chunk(b"IEND", b""))


def db(x):
    return 20.0 * math.log10(max(x, 1e-9))


def load_cues(base):
    path = base + "_cues.csv"
    if not os.path.exists(path):
        return []
    with open(path) as f:
        return [{k: float(v) for k, v in row.items()} for row in csv.DictReader(f)]


def cue_at(cues, t):
    if not cues:
        return None
    i = min(len(cues) - 1, max(0, int(t * 120.0)))
    return cues[i]


def comb_rpm(mag, bin_hz, cylinders, hi, lo=700.0):
    best = 0.0
    best_rpm = 0.0
    rpm = lo
    while rpm <= hi:
        fire = rpm * cylinders / 120.0
        score = 0.0
        for k in range(1, 7):
            b = k * fire / bin_hz
            i = int(b)
            if i + 1 >= len(mag):
                break
            score += max(mag[i], mag[i + 1]) / k ** 0.5
        if score > best:
            best = score
            best_rpm = rpm
        rpm *= 1.004
    return best_rpm


def analyze(path, cylinders, png):
    samples, channels, rate = read_wav(path)
    base = path[:-4]
    frames = len(samples) // channels
    peak = max(abs(s) for s in samples) / 32768.0
    clipped = sum(1 for s in samples if abs(s) >= 32767)
    total = 0.0
    mono = [0.0] * frames
    dc = 0.0
    for i in range(frames):
        v = 0.0
        for c in range(channels):
            s = samples[i * channels + c] / 32768.0
            total += s * s
            v += s
        mono[i] = v / channels
        dc += mono[i]
    rms = math.sqrt(total / max(len(samples), 1))
    side = 0.0
    if channels == 2:
        for i in range(frames):
            d = (samples[i * 2] - samples[i * 2 + 1]) / 65536.0
            side += d * d
        side = math.sqrt(side / frames)
    print("%s" % os.path.basename(path))
    print("  length %.1fs  peak %.1f dBFS  rms %.1f dBFS  crest %.1f dB  clipped samples %d  dc %.5f  side/mid %.1f dB" % (
        frames / rate, db(peak), db(rms), db(peak) - db(rms), clipped, dc / frames, db(side) - db(rms)))

    half = [(mono[i] + mono[i + 1]) * 0.5 for i in range(0, frames - 1, 2)]
    rate2 = rate / 2.0
    fft = make_fft(N)
    window = [0.5 - 0.5 * math.cos(2 * math.pi * i / N) for i in range(N)]
    bin_hz = rate2 / N
    cues = load_cues(base)
    if cylinders is None:
        # audio_render.gd records the engine it rendered. 6 is its default car, the GT3 RS.
        cylinders = cues[0].get("cylinders", 6.0) if cues else 6.0
    top_rpm = max([7000.0] + [c["audio_rpm"] for c in cues]) * 1.1
    spectra = []
    errors = []
    harsh = []
    tracked = []
    prominence = []
    pos = 0
    while pos + N <= len(half):
        x = [half[pos + i] * window[i] for i in range(N)]
        spec = fft(x)
        mag = [abs(spec[i]) for i in range(N // 2)]
        spectra.append(mag)
        t = (pos + N / 2) / rate2
        cue = cue_at(cues, t)
        energy = sum(m * m for m in mag[2:])
        lo_bin = int(2000.0 / bin_hz)
        hi_bin = int(5000.0 / bin_hz)
        presence = sum(m * m for m in mag[lo_bin:hi_bin])
        if cue is not None and energy > 0.0:
            harsh.append((cue["audio_rpm"], 10.0 * math.log10(max(presence / energy, 1e-9)), db(math.sqrt(energy) / N * 2.0)))
            steady = True
            before = cue_at(cues, t - 0.09)
            after = cue_at(cues, t + 0.09)
            if abs(before["audio_rpm"] - after["audio_rpm"]) > 0.05 * cue["audio_rpm"]:
                steady = False
            fire = cue["audio_rpm"] * cylinders / 120.0
            on = 0.0
            off = 0.0
            for k in range(1, 5):
                b = int(round(k * fire / bin_hz))
                m = int(round((k + 0.25) * fire / bin_hz))
                if m + 3 < len(mag) and fire > 8 * bin_hz:
                    on += sum(v * v for v in mag[b - 2:b + 3])
                    off += sum(v * v for v in mag[m - 2:m + 3])
            if steady and off > 0.0:
                prominence.append(10.0 * math.log10(max(on, 1e-12) / off))
            if steady:
                est = comb_rpm(mag, bin_hz, cylinders, hi=top_rpm)
                tracked.append((t, cue["audio_rpm"], est))
                errors.append(abs(est - cue["audio_rpm"]) / cue["audio_rpm"])
        pos += HOP

    if errors:
        errors_sorted = sorted(errors)
        within = sum(1 for e in errors if e < 0.03) / len(errors)
        octave = 0
        for _, true, est in tracked:
            ratio = est / true
            if abs(ratio - 2.0) < 0.08 or abs(ratio - 0.5) < 0.03 or abs(ratio - 1.5) < 0.05:
                octave += 1
        print("  pitch tracking (blind harmonic comb vs audio rpm, %d frames): median error %.2f%%  within 3%%: %.0f%%  harmonic-confusion frames: %d" % (
            len(errors), errors_sorted[len(errors) // 2] * 100.0, within * 100.0, octave))
    if prominence:
        prominence.sort()
        print("  firing harmonics 1-4 at the cue rpm vs quarter-order gaps: median %.1f dB, 10th percentile %.1f dB (%d frames)" % (
            prominence[len(prominence) // 2], prominence[len(prominence) // 10], len(prominence)))
    if harsh:
        bands = [(0, 2000), (2000, 3500), (3500, 5000), (5000, 6200), (6200, 8000), (8000, 10000), (10000, 25000)]
        parts = []
        for lo, hi in bands:
            sel = [h for h in harsh if lo <= h[0] < hi]
            if sel:
                parts.append("%d-%d: level %.1f dB, 2-5k share %.1f dB" % (lo, hi, sum(h[2] for h in sel) / len(sel), sum(h[1] for h in sel) / len(sel)))
        print("  by rpm band  " + " | ".join(parts))

    if png and spectra:
        height = 400
        max_bin = int(4000.0 / bin_hz)
        cols = len(spectra)
        scale = 3
        top = max(max(m[:max_bin]) for m in spectra)
        rows = [[0] * (cols * scale * 3) for _ in range(height)]
        for c, mag in enumerate(spectra):
            for y in range(height):
                b0 = int((height - 1 - y) * max_bin / height)
                b1 = max(b0 + 1, int((height - y) * max_bin / height))
                v = max(mag[b0:b1])
                level = max(0.0, min(1.0, (db(v / top) + 70.0) / 70.0))
                g = int(255 * level)
                for s in range(scale):
                    o = (c * scale + s) * 3
                    rows[y][o] = g
                    rows[y][o + 1] = g
                    rows[y][o + 2] = g
            cue = cue_at(cues, (c * HOP + N / 2) / rate2)
            if cue is not None:
                for order, color in ((cylinders / 2.0, (255, 60, 60)), (0.5, (60, 160, 255))):
                    f = cue["audio_rpm"] / 60.0 * order
                    y = height - 1 - int(f / bin_hz * height / max_bin)
                    if 0 <= y < height:
                        o = (c * scale) * 3
                        rows[y][o], rows[y][o + 1], rows[y][o + 2] = color
        write_png(base + "_spectrogram.png", cols * scale, height, rows)
        print("  spectrogram: %s (0-4 kHz, red = firing order from cue rpm)" % (base + "_spectrogram.png"))
    return half, rate2, cues


def autocorr_report(half, rate, cues, start, seconds, label):
    n = 1
    want = int(seconds * rate)
    while n < want * 2:
        n *= 2
    fft = make_fft(n)
    seg = half[int(start * rate):int(start * rate) + want]
    if len(seg) < want:
        return
    mean = sum(seg) / len(seg)
    x = [s - mean for s in seg] + [0.0] * (n - want)
    spec = fft(x)
    power = [abs(s) ** 2 for s in spec]
    ac = fft(power)
    zero = ac[0].real
    norm = [ac[i].real / zero * want / max(want - i, 1) for i in range(want // 2)]
    cue = cue_at(cues, start + seconds / 2)
    cycle = 120.0 / cue["audio_rpm"] if cue else 0.0
    def peak_between(a, b):
        lo = int(a * rate)
        hi = min(int(b * rate), len(norm))
        if hi <= lo:
            return 0.0, 0.0
        best = max(range(lo, hi), key=lambda i: norm[i])
        return norm[best], best / rate
    one = peak_between(cycle * 0.9, cycle * 1.1) if cycle else (0.0, 0.0)
    mid = peak_between(0.25, 0.9)
    late = peak_between(0.9, seconds / 2)
    print("  repetition %s @%.1fs rpm %.0f: autocorr at 1 engine cycle %.3f | best 0.25-0.9s %.3f (lag %.3fs) | best 0.9-%.1fs %.3f (lag %.3fs)" % (
        label, start, cue["audio_rpm"] if cue else 0, one[0], mid[0], mid[1], seconds / 2, late[0], late[1]))


def levels_report(base, spans):
    path = base + "_levels.csv"
    if not os.path.exists(path):
        return
    with open(path) as f:
        rows = [{k: float(v) for k, v in row.items()} for row in csv.DictReader(f)]
    worst = max(r["out_peak_db"] for r in rows)
    pre = max(r["pre_master_peak_db"] for r in rows)
    comp = min(r["compressor_db"] for r in rows)
    print("  buses: max out peak %.1f dBFS  max pre-master peak %.1f dBFS  deepest compressor gain %.1f dB" % (worst, pre, comp))
    for label, a, b in spans:
        sel = [r for r in rows if a <= r["t"] < b]
        if not sel:
            continue
        def mean(key):
            return 10.0 * math.log10(sum(10 ** (r[key] / 10.0) for r in sel) / len(sel))
        print("    %-26s engine %6.1f  tires %6.1f  ambience %6.1f  impacts %6.1f  out %6.1f dB" % (
            label, mean("engine_db"), mean("tires_db"), mean("ambience_db"), mean("impacts_db"), mean("out_db")))


SPANS = {
    "01_accel_through_gears": [("idle", 0.3, 1.4), ("1st-2nd pull", 2.0, 6.0), ("mid pull", 8.0, 14.0), ("top-gear pull", 20.0, 26.0)],
    "02_lift_overrun_reapply": [("full throttle", 3.0, 7.0), ("overrun", 8.0, 10.4), ("reapply", 11.0, 13.0), ("braking downshifts", 15.5, 19.0)],
    "03_limiter_hold": [("idle", 0.2, 0.9), ("on limiter", 2.5, 5.4), ("lift-off", 5.6, 7.5)],
    "04_drift_power_oversteer": [("before slide", 0.6, 1.4), ("slide onset", 1.6, 2.6), ("held slide", 4.0, 9.0), ("recovered", 11.5, 13.5)],
    "05_understeer_scrub": [("straight", 0.6, 1.5), ("scrub onset", 2.5, 4.0), ("held understeer", 5.0, 7.4), ("released", 8.8, 10.0)],
    "06_brake_abs_then_lockup": [("abs braking", 1.7, 4.5), ("locked wheels", 9.2, 12.0)],
    "07_curb_grass_bump_landing": [("road cruise", 0.3, 1.4), ("one wheel on curb", 1.6, 2.9), ("two wheels, rising speed", 4.2, 7.4), ("grass", 9.3, 10.9), ("bumps", 12.0, 13.6), ("landing", 14.9, 15.5)],
    "08_steady_cruise": [("60 km/h", 2.0, 5.5), ("120 km/h", 8.0, 11.5), ("200 km/h", 14.0, 17.5)],
    "09_wheelspin_launch": [("idle", 0.2, 0.9), ("wheelspin", 1.3, 3.5), ("hooked up", 4.0, 6.0)],
    "10_track_lap": [("whole lap", 2.0, 74.0)],
    "13_long_drift_30s": [("before", 0.3, 1.9), ("onset 0-1 s", 2.0, 3.0), ("slide 2-6 s", 4.0, 8.0), ("slide 10-20 s", 12.0, 22.0), ("slide 20-30 s", 22.0, 32.0)],
    "12_idle_hold": [("idle", 0.5, 5.5), ("blip", 6.0, 6.6), ("settled", 8.0, 9.8)],
}
STEADY = {
    "08_steady_cruise": [(2.0, "60 km/h"), (8.0, "120 km/h"), (14.0, "200 km/h")],
    "01_accel_through_gears": [(0.2, "idle")],
    "03_limiter_hold": [(2.6, "limiter")],
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("paths", nargs="*")
    parser.add_argument("--dir", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "logs", "audio"))
    parser.add_argument("--cylinders", type=float, help="default: read from the render's cue file")
    parser.add_argument("--no-png", action="store_true")
    args = parser.parse_args()
    paths = args.paths or sorted(os.path.join(args.dir, f) for f in os.listdir(args.dir) if f.endswith(".wav"))
    for path in paths:
        half, rate, cues = analyze(path, args.cylinders, not args.no_png)
        name = os.path.basename(path)[:-4]
        key = next((k for k in SPANS if name.endswith(k)), None)
        if key:
            levels_report(path[:-4], SPANS[key])
            for start, label in STEADY.get(key, []):
                autocorr_report(half, rate, cues, start, 3.2 if key != "01_accel_through_gears" else 1.2, label)
    return 0


if __name__ == "__main__":
    sys.exit(main())
