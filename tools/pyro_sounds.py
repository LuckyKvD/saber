#!/usr/bin/env python3
"""Erzeugt die Töne von Pyrojet (Rechteck, Dreieck, Rauschen) als WAV-Dateien in assets/sounds/.

Aufruf: python3 tools/pyro_sounds.py
Alles ist selbst berechnet, es gibt keine fremden Klänge.
"""
import wave
import numpy as np

SR = 22050
rng = np.random.default_rng(5)


def save(name, x, sr=SR, bits=16):
    x = np.clip(x, -1, 1)
    with wave.open(f'assets/sounds/{name}.wav', 'wb') as w:
        w.setnchannels(1)
        w.setframerate(sr)
        if bits == 8:
            w.setsampwidth(1)
            w.writeframes(((x * 0.9 * 127) + 128).astype(np.uint8).tobytes())
        else:
            w.setsampwidth(2)
            w.writeframes((x * 0.9 * 32767).astype('<i2').tobytes())


def t(sec, sr=SR):
    return np.arange(int(sec * sr)) / sr


def phase(freq, sr=SR):
    return 2 * np.pi * np.cumsum(freq) / sr


def square(freq, duty=0.5, sr=SR):
    p = (phase(freq, sr) / (2 * np.pi)) % 1
    return np.where(p < duty, 1.0, -1.0)


def tri(freq, sr=SR):
    p = (phase(freq, sr) / (2 * np.pi)) % 1
    return 4 * np.abs(p - 0.5) - 1


def saw(freq, sr=SR):
    p = (phase(freq, sr) / (2 * np.pi)) % 1
    return 2 * p - 1


def noise(n):
    return rng.uniform(-1, 1, n)


def lowpass(x, k):
    y = np.zeros_like(x)
    a = 0
    for i, v in enumerate(x):
        a += (v - a) * k
        y[i] = a
    return y


def env(n, attack=0.002, decay=4.0, sr=SR):
    tt = np.arange(n) / sr
    e = np.exp(-decay * tt / (n / sr))
    a = np.minimum(1, tt / attack)
    return e * a


def fade_out(x, sec=0.01):
    n = int(sec * SR)
    x[-n:] *= np.linspace(1, 0, n)
    return x


# Laser: Rechteck, schneller Sweep nach unten, ~100 ms
d = t(0.10)
f = np.linspace(1900, 260, len(d))
save('pyro_laser', fade_out(square(f, 0.5) * env(len(d), decay=2.2) * 0.6))

# Bombe: fallender Pfeifton, Dreieck, ~200 ms
d = t(0.20)
f = np.linspace(1100, 180, len(d))
save('pyro_bomb', fade_out(tri(f) * env(len(d), decay=1.8) * 0.8))

# Gegner-Explosion: knackiges Rauschen, ~250 ms
n = int(0.25 * SR)
x = noise(n) * env(n, decay=7)
x = x * 0.8 + lowpass(noise(n), 0.3) * env(n, decay=5) * 0.6
save('pyro_bang', fade_out(x))

# Tank-Explosion: tiefe dumpfe Detonation ~450 ms, dann helles Zwei-Ton-Signal
n = int(0.45 * SR)
x = lowpass(noise(n), 0.06) * env(n, attack=0.004, decay=4.5) * 2.2
bass = tri(np.linspace(95, 38, n)) * env(n, decay=3.0)
boom = np.clip(x * 0.7 + bass * 0.9, -1, 1)
d1 = t(0.09)
d2 = t(0.14)
b1 = square(np.full(len(d1), 880.0), 0.25) * env(len(d1), decay=1.2) * 0.45
b2 = square(np.full(len(d2), 1320.0), 0.25) * env(len(d2), decay=2.2) * 0.45
save('pyro_fuelbang', np.concatenate([fade_out(boom, 0.02), np.zeros(int(0.03 * SR)), fade_out(b1, 0.005), fade_out(b2, 0.01)]))

# Feuerball: zischendes Rauschen, fallender Sweep, ~350 ms
n = int(0.35 * SR)
tt = np.arange(n) / n
cut = 0.55 * (1 - tt) ** 1.4 + 0.04
y = np.zeros(n)
a = 0.0
z = noise(n)
for i in range(n):
    a += (z[i] - a) * cut[i]
    y[i] = a
y = y * 3.2 * np.sin(np.pi * np.minimum(1, tt * 1.6)) ** 0.5 * np.exp(-1.6 * tt)
y += square(np.linspace(900, 140, n), 0.5) * 0.12 * np.exp(-3 * tt)
save('pyro_fireball', fade_out(y))

# UFO: Warble (Rechteck mit schneller Tonhöhen-Schwingung), 0,5 s, leise, gut wiederholbar
d = t(0.5)
f = 620 + 170 * np.sin(2 * np.pi * 9 * d)
x = (square(f, 0.5) * 0.5 + tri(f * 2) * 0.25) * 0.55
x *= np.minimum(1, d / 0.01) * np.minimum(1, (0.5 - d) / 0.02)
save('pyro_ufo', x)

# Wenig Treibstoff: kurzer hoher Doppelpiepton
d = t(0.05)
p = square(np.full(len(d), 2200.0), 0.5) * env(len(d), decay=0.6) * 0.5
save('pyro_low', np.concatenate([fade_out(p, 0.004), np.zeros(int(0.05 * SR)), fade_out(p, 0.004)]))

# Absturz: lange dunkle Explosion
n = int(0.9 * SR)
x = lowpass(noise(n), 0.12) * env(n, attack=0.003, decay=4.0) * 2.6
x += noise(n) * env(n, decay=9) * 0.5
x += tri(np.linspace(140, 40, n)) * env(n, decay=3.0) * 0.6
save('pyro_die', fade_out(np.clip(x, -1, 1), 0.03))

# Extraleben: aufsteigendes Arpeggio
parts = []
for fr in (523, 659, 784, 1047):
    d = t(0.08)
    parts.append(fade_out(square(np.full(len(d), float(fr)), 0.25) * env(len(d), decay=1.5) * 0.45, 0.004))
save('pyro_extra', np.concatenate(parts))

# Basis zerstört / Stage-Clear: mehrstufige Mega-Explosion, dann Arpeggio-Fanfare
seg = []
for i, dur in enumerate((0.45, 0.4, 0.55)):
    n = int(dur * SR)
    k = 0.2 - 0.05 * i
    x = lowpass(noise(n), k) * env(n, attack=0.003, decay=3.5) * 2.4 + tri(np.linspace(120 - 25 * i, 35, n)) * env(n, decay=2.4) * 0.7
    seg.append(fade_out(np.clip(x, -1, 1), 0.02))
    seg.append(np.zeros(int(0.04 * SR)))
fan = []
for fr, dur in ((392, 0.09), (494, 0.09), (587, 0.09), (784, 0.09), (987, 0.09), (784, 0.09), (587, 0.09), (784, 0.09), (1175, 0.35)):
    d = t(dur)
    fan.append(fade_out(square(np.full(len(d), float(fr)), 0.25) * env(len(d), decay=0.9) * 0.45, 0.004))
save('pyro_clear', np.concatenate(seg + [np.zeros(int(0.1 * SR))] + fan))

# Ersatzmusik: C64-artige Bassline mit Arpeggio und Schlagzeug, 8-Bit, 16 kHz, nahtlos
sr = 16000
bpm = 132
beat = 60 / bpm
step = beat / 4  # Sechzehntel
roots = [110, 110, 87.31, 98.0]  # a, a, f, g (je ein Takt)
chords = {110: [0, 3, 7, 12], 87.31: [0, 4, 7, 12], 98.0: [0, 4, 7, 12]}
bars = 8
total = int(bars * 16 * step * sr)
out = np.zeros(total)
for b in range(bars):
    root = roots[b % 4]
    for s in range(16):
        i0 = int((b * 16 + s) * step * sr)
        n = int(step * sr)
        tt = np.arange(n) / sr
        # Bass: Rechteck 25 %
        bf = root * (2 if s % 4 == 3 else 1)
        bass = square(np.full(n, bf), 0.25, sr) * np.exp(-6 * tt / step) * 0.4
        # Arpeggio: Dreieck/Rechteck
        semi = chords[root][s % 4]
        af = root * 4 * 2 ** (semi / 12)
        arp = square(np.full(n, af), 0.125, sr) * np.exp(-5 * tt / step) * 0.18
        # Schlagzeug
        dr = np.zeros(n)
        if s % 4 == 0:
            dr += tri(np.linspace(150, 50, n), sr) * np.exp(-9 * tt / step) * 0.6
        if s % 8 == 4:
            dr += rng.uniform(-1, 1, n) * np.exp(-14 * tt / step) * 0.35
        if s % 2 == 1:
            dr += rng.uniform(-1, 1, n) * np.exp(-40 * tt / step) * 0.1
        out[i0:i0 + n] += bass + arp + dr
save('pyro_music', out, sr=sr, bits=8)
print('fertig')
