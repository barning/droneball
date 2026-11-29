#!/usr/bin/env python3
"""Synthesises the small park-crowd sound set into godot/audio/ (numpy only, deterministic).

  crowd_murmur.wav    10 s seamless loop: distant babble of ~25 people
  crowd_cheer.wav     a "yeah!" burst with claps
  crowd_applause.wav  scattered applause
  crowd_groan.wav     falling "ohhh" (net / missed chance)
  crowd_ooh.wav       rising-falling "oooh" (close line call)

Voices are glottal saw pulses shaped per syllable by vowel formants (FFT domain), then a short
park "reverb". Run:  python3 tools/gen_crowd_audio.py
"""
import os
import wave

import numpy as np

SR = 22050
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "godot", "audio")
rng = np.random.default_rng(20141127)

VOWELS = {
    "a": (730, 1250, 2500), "e": (530, 1850, 2500), "i": (330, 2250, 2900),
    "o": (480, 880, 2400), "u": (340, 750, 2350), "ae": (650, 1700, 2450),
}


def formant_filter(sig, vowel, bw=(90, 120, 160), tilt=1.0):
    n = len(sig)
    spec = np.fft.rfft(sig)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    resp = np.zeros_like(f)
    for fc, b, g in zip(VOWELS[vowel], bw, (1.0, 0.6, 0.25)):
        resp += g * np.exp(-0.5 * ((f - fc) / b) ** 2)
    resp *= 1.0 / (1.0 + (f / 3200.0) ** (2 * tilt))
    return np.fft.irfft(spec * resp, n)


def voice(dur, f0_start, f0_end, vowel, breath=0.25, attack=0.04, release=0.15):
    n = max(int(dur * SR), 64)
    t = np.arange(n) / SR
    f0 = np.linspace(f0_start, f0_end, n) * (1.0 + 0.012 * np.sin(2 * np.pi * rng.uniform(4, 6) * t))
    phase = np.cumsum(f0) / SR
    saw = 2.0 * (phase % 1.0) - 1.0
    sig = saw + breath * rng.standard_normal(n)
    sig = formant_filter(sig, vowel)
    env = np.ones(n)
    a = min(int(attack * SR), n // 2)
    r = min(int(release * SR), n // 2)
    env[:a] = np.linspace(0, 1, a) ** 1.5
    env[n - r:] *= np.linspace(1, 0, r) ** 2
    return sig * env


def reverb(sig, length=0.35, mix=0.25):
    n = int(length * SR)
    ir = rng.standard_normal(n) * np.exp(-np.arange(n) / (n / 5.0))
    ir /= np.sqrt(np.sum(ir ** 2))
    wet = np.fft.irfft(np.fft.rfft(sig, len(sig) + n) * np.fft.rfft(ir, len(sig) + n))[: len(sig)]
    return (1 - mix) * sig + mix * wet


def lowpass(sig, fc):
    spec = np.fft.rfft(sig)
    f = np.fft.rfftfreq(len(sig), 1.0 / SR)
    return np.fft.irfft(spec / (1.0 + (f / fc) ** 4), len(sig))


def add(buf, snd, start):
    i = int(start * SR)
    if i >= len(buf):
        return
    j = min(len(buf), i + len(snd))
    buf[i:j] += snd[: j - i]


def claps(dur, people, rate=(3.0, 5.0), start_spread=0.3, fade=(0.5, 1.0)):
    buf = np.zeros(int(dur * SR))
    for _ in range(people):
        t = rng.uniform(0.0, start_spread)
        hz = rng.uniform(*rate)
        stop = dur * rng.uniform(*fade)
        loud = rng.uniform(0.4, 1.0)
        centre = rng.uniform(900, 2600)
        while t < stop:
            n = int(rng.uniform(0.006, 0.014) * SR)
            burst = rng.standard_normal(n * 4) * np.exp(-np.arange(n * 4) / n)
            spec = np.fft.rfft(burst)
            f = np.fft.rfftfreq(len(burst), 1.0 / SR)
            burst = np.fft.irfft(spec * np.exp(-0.5 * ((f - centre) / 900.0) ** 2), len(burst))
            fall = 1.0 - max(0.0, (t - stop * 0.6) / (stop * 0.4 + 1e-6))
            add(buf, burst * loud * fall, t)
            t += 1.0 / hz * rng.uniform(0.85, 1.15)
    return buf


def normalise(sig, peak=0.7):
    return sig / (np.max(np.abs(sig)) + 1e-9) * peak


def write(name, sig):
    data = np.clip(sig, -1, 1)
    pcm = (data * 32767).astype("<i2")
    path = os.path.join(OUT, name)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print("wrote", os.path.normpath(path), "%.1f s" % (len(sig) / SR))


def murmur(length=10.0, people=26):
    tail = 1.0
    buf = np.zeros(int((length + tail) * SR))
    names = list(VOWELS)
    for p in range(people):
        base = rng.uniform(95, 140) if p % 2 == 0 else rng.uniform(170, 250)
        level = rng.uniform(0.25, 1.0)
        t = rng.uniform(0, 1.5)
        while t < length + tail - 0.4:
            # a phrase of 2..7 syllables, then a pause
            for _ in range(rng.integers(2, 8)):
                d = rng.uniform(0.09, 0.26)
                f = base * rng.uniform(0.9, 1.15)
                add(buf, level * voice(d, f, f * rng.uniform(0.9, 1.05), names[rng.integers(len(names))],
                                       breath=0.35, attack=0.02, release=0.06), t)
                t += d + rng.uniform(0.0, 0.05)
            t += rng.uniform(0.4, 2.6)
    buf = lowpass(reverb(buf, 0.4, 0.35), 2400)
    # seamless loop: crossfade the tail into the head
    n = int(length * SR)
    k = int(tail * SR)
    out = buf[:n].copy()
    fade = np.linspace(0, 1, k)
    out[:k] = out[:k] * fade + buf[n:n + k] * (1 - fade)
    return normalise(out, 0.5)


def shout(dur, people, f0_range, contour, vowels, spread, breath=0.3):
    buf = np.zeros(int(dur * SR))
    for _ in range(people):
        d = rng.uniform(*contour["dur"])
        f = rng.uniform(*f0_range)
        st = rng.uniform(0, spread)
        add(buf, rng.uniform(0.4, 1.0) * voice(d, f * contour["start"], f * contour["end"],
                                               vowels[rng.integers(len(vowels))], breath=breath,
                                               attack=contour.get("attack", 0.05), release=d * 0.5), st)
    return buf


def main():
    os.makedirs(OUT, exist_ok=True)
    write("crowd_murmur.wav", murmur())

    cheer = shout(3.2, 26, (170, 340), {"dur": (0.6, 1.5), "start": 0.95, "end": 1.2, "attack": 0.03},
                  ["e", "ae", "a", "o"], 0.35, breath=0.45)
    cheer += 0.55 * claps(3.2, 18, start_spread=0.5, fade=(0.6, 1.0))
    env = np.minimum(1.0, np.linspace(1.4, 0.0, len(cheer)) ** 0.8)
    write("crowd_cheer.wav", normalise(reverb(lowpass(cheer * env, 4200), 0.4, 0.3), 0.8))

    write("crowd_applause.wav", normalise(reverb(claps(3.0, 22, start_spread=0.25, fade=(0.45, 1.0)), 0.3, 0.25), 0.6))

    groan = shout(1.9, 22, (120, 230), {"dur": (0.8, 1.4), "start": 1.15, "end": 0.75, "attack": 0.08},
                  ["o", "u", "o"], 0.2, breath=0.35)
    write("crowd_groan.wav", normalise(reverb(lowpass(groan, 2600), 0.4, 0.3), 0.7))

    ooh = shout(1.8, 22, (150, 280), {"dur": (0.8, 1.3), "start": 0.85, "end": 1.2, "attack": 0.12},
                ["u", "o", "u"], 0.15, breath=0.3)
    write("crowd_ooh.wav", normalise(reverb(lowpass(ooh, 2800), 0.4, 0.3), 0.65))


if __name__ == "__main__":
    main()
