#!/usr/bin/env python3
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from audio_analyze import make_fft, read_wav, db

N = 32768


def main():
    fft = make_fft(N)
    window = [0.5 - 0.5 * math.cos(2 * math.pi * i / N) for i in range(N)]
    for path in sys.argv[1:]:
        samples, channels, rate = read_wav(path)
        frames = len(samples) // channels
        mono = [sum(samples[i * channels:(i + 1) * channels]) / channels / 32768.0 for i in range(frames)]
        while len(mono) < N:
            mono = mono + mono
        spec = fft([mono[i] * window[i] for i in range(N)])
        mag = [abs(s) for s in spec[:N // 2]]
        bin_hz = rate / N
        rms = math.sqrt(sum(m * m for m in mono) / len(mono))
        peak = max(abs(m) for m in mono)
        edges = [20, 60, 120, 250, 500, 1000, 2000, 4000, 8000, 16000]
        total = sum(m * m for m in mag[1:])
        bands = []
        for lo, hi in zip(edges[:-1], edges[1:]):
            e = sum(m * m for m in mag[int(lo / bin_hz):int(hi / bin_hz)])
            bands.append("%d:%.0f" % (lo, 10 * math.log10(max(e / total, 1e-12))))
        top = sorted(range(2, N // 2 - 1), key=lambda i: -mag[i])
        picked = []
        for i in top:
            if mag[i] > mag[i - 1] and mag[i] >= mag[i + 1] and all(abs(i - j) > 6 for j in picked):
                picked.append(i)
            if len(picked) >= 8:
                break
        ref = mag[picked[0]]
        peaks = " ".join("%.0fHz(%.0f)" % (i * bin_hz, db(mag[i] / ref)) for i in sorted(picked))
        print("%-18s %.2fs rms %.1f peak %.1f | bands dB %s | peaks %s" % (os.path.basename(path), frames / rate, db(rms), db(peak), " ".join(bands), peaks))


if __name__ == "__main__":
    main()
