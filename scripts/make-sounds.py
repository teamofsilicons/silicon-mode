#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["numpy>=1.26", "scipy>=1.11"]
# ///
"""Silicon Mode sound design: every UI sound and panic alarm, synthesised procedurally.

    uv run scripts/make-sounds.py                        # (re)writes apps/mac/App/Resources/Sounds/*.wav
    uv run scripts/make-sounds.py --report               # ...and prints duration / peak / RMS / loudness / loop seam
    uv run scripts/make-sounds.py --only enter,panic-siren --out /tmp/sm
    uv run --with matplotlib scripts/make-sounds.py --spectrograms /tmp/sm-spec
    uv run scripts/make-sounds.py --no-render --check-player   # headless test of SoundPlayer.swift (no audio out)
    uv run scripts/make-sounds.py --no-render --check-player-live   # real output device, inaudible, ~15 s

Output: 48 kHz, 16-bit, mono PCM WAV (TPDF-dithered). Deterministic: fixed seeds, no clock input.

Original near-field Foley, modelled as short friction gestures and resonant objects. No imported samples.
Sources render at 96 kHz. A short room impulse adds early reflections. One-shots are matched by momentary
K-weighted loudness with individual peak ceilings. Alarms use period-wrapped tails, filters, look-ahead
limiting and decimation to keep their loop points continuous.

The UI sound names match `UISound` raw values in apps/mac/App/Sources/Core/SoundPlayer.swift; panic sounds are
`panic-<id>.wav` for `SoundPlayer.panicSounds`.
"""
from __future__ import annotations

import argparse
import math
import sys
import wave
from dataclasses import dataclass
from pathlib import Path
from typing import Callable

import numpy as np
from scipy import signal

SR_OUT = 48_000
OS = 2
SR = SR_OUT * OS
TOP = 19_000.0                       # highest partial an oscillator may emit (Hz)
TAU = 2.0 * np.pi
ROOT = Path(__file__).resolve().parent.parent
DEFAULT_OUT = ROOT / "apps/mac/App/Resources/Sounds"


# ---------------------------------------------------------------------------------------------------------------
# Basics

def ns(sec: float, rate: int = SR) -> int:
    return max(0, int(round(sec * rate)))


def tv(n: int) -> np.ndarray:
    return np.arange(n) / SR


def smoothstep(e0: float, e1: float, x):
    u = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return u * u * (3.0 - 2.0 * u)


def rng(seed: int) -> np.random.Generator:
    return np.random.default_rng(seed)


def noise(n: int, seed: int) -> np.ndarray:
    return rng(seed).uniform(-1.0, 1.0, n)


# ---------------------------------------------------------------------------------------------------------------
# Envelopes (all end at exactly 0 so voices never click when they stop)

def end_fade(n: int, sec: float = 0.004) -> np.ndarray:
    m = min(n, ns(sec))
    f = np.ones(n)
    if m:
        f[-m:] = 0.5 + 0.5 * np.cos(np.pi * np.arange(1, m + 1) / m)
    return f


def perc(n: int, atk: float, t60: float, hold: float = 0.0) -> np.ndarray:
    """Sine-squared attack, optional hold, exponential decay reaching -60 dB `t60` seconds later."""
    t = tv(n)
    a = np.sin(0.5 * np.pi * np.clip(t / max(atk, 1e-6), 0.0, 1.0)) ** 2
    d = np.clip(t - atk - hold, 0.0, None)
    return a * 10.0 ** (-3.0 * d / t60) * end_fade(n)


def gate(n: int, atk: float, rel: float) -> np.ndarray:
    """Flat-top envelope: sine attack, sustain, cosine release ending at 0."""
    t = tv(n)
    T = n / SR
    a = np.sin(0.5 * np.pi * np.clip(t / atk, 0.0, 1.0)) ** 2
    r = np.cos(0.5 * np.pi * np.clip((t - (T - rel)) / rel, 0.0, 1.0)) ** 2
    return a * r


# ---------------------------------------------------------------------------------------------------------------
# Filters

def rbj(kind: str, f: float, q: float = 0.7071) -> np.ndarray:
    w = TAU * min(f, 0.45 * SR) / SR
    cw, sw = math.cos(w), math.sin(w)
    a = sw / (2 * q)
    b = {"lp": [(1 - cw) / 2, 1 - cw, (1 - cw) / 2],
         "hp": [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2],
         "bp": [a, 0.0, -a]}[kind]
    den = [1 + a, -2 * cw, 1 - a]
    return np.array([[*(x / den[0] for x in b), 1.0, den[1] / den[0], den[2] / den[0]]])


def biquad(x, kind: str, f: float, q: float = 0.7071):
    return signal.sosfilt(rbj(kind, f, q), x)


def butter(x, kind: str, f, order: int = 2, rate: int = SR):
    return signal.sosfilt(signal.butter(order, f, btype=kind, fs=rate, output="sos"), x)


def limit(x: np.ndarray, ceiling: float = 0.95, window: float = 0.005) -> np.ndarray:
    """Look-ahead peak limiter with a smooth gain curve: the per-sample required gain is min-filtered over
    +-window, then smoothed with a Hann kernel half as wide, so the result never exceeds the ceiling."""
    from scipy.ndimage import minimum_filter1d
    w = max(4, ns(window))
    g = np.minimum(1.0, ceiling / np.maximum(np.abs(x), 1e-12))
    g = minimum_filter1d(g, size=2 * w + 1, mode="nearest")
    h = np.hanning(w + 2)[1:-1]
    return x * np.convolve(g, h / h.sum(), mode="same")


# ---------------------------------------------------------------------------------------------------------------
# Space: synthetic two-band decaying-noise impulse responses

def make_ir(t60_lo: float, t60_hi: float, *, seed: int, predelay: float, xover: float = 2500.0,
            damp: float = 9000.0, er_level: float = 0.25) -> np.ndarray:
    n = ns(max(t60_lo, t60_hi) * 1.05)
    t = tv(n)
    nz = rng(seed).standard_normal(n)
    lo = butter(nz, "lowpass", xover, 2)
    hi = nz - lo
    ir = lo * 10.0 ** (-3.0 * t / t60_lo) + hi * 10.0 ** (-3.0 * t / t60_hi)
    ir *= smoothstep(0.0, 0.010, t) * end_fade(n, 0.05)
    ir = butter(ir, "lowpass", damp, 2)
    ir /= np.sqrt(np.sum(ir ** 2))
    er = np.zeros(n)                       # a few sparse early reflections for a sense of size
    r = rng(seed + 1)
    for i, d in enumerate((0.0043, 0.0071, 0.0109, 0.0157, 0.0213)):
        er[ns(d)] = er_level * (0.82 ** i) * (1 if r.random() > 0.5 else -1)
    ir = ir + er
    ir /= np.sqrt(np.sum(ir ** 2))
    return np.concatenate([np.zeros(ns(predelay)), ir])


ROOM = make_ir(0.23, 0.12, seed=11, predelay=0.003, er_level=0.43)


def reverb(x: np.ndarray, ir: np.ndarray, send: float, hp: float = 280.0, lp: float = 9500.0) -> np.ndarray:
    w = signal.fftconvolve(butter(butter(x, "highpass", hp, 2), "lowpass", lp, 2), ir)[: len(x)]
    return x + send * w


# ---------------------------------------------------------------------------------------------------------------
# A mixing track (one-shot or circular loop)

class Track:
    def __init__(self, dur: float, loop: bool = False):
        n = ns(dur)
        if loop:
            n -= n % OS
        self.x = np.zeros(n)
        self.loop = loop

    @property
    def n(self) -> int:
        return len(self.x)

    def add(self, sig: np.ndarray, at: float = 0.0, gain: float = 1.0) -> "Track":
        i = ns(at)
        if self.loop:                       # wrap tails around the loop point
            idx = (i + np.arange(len(sig))) % self.n
            np.add.at(self.x, idx, gain * sig)
        else:
            j = min(self.n, i + len(sig))
            if j > i:
                self.x[i:j] += gain * sig[: j - i]
        return self

    def process(self, fn: Callable[[np.ndarray], np.ndarray]) -> "Track":
        self.x = circular(fn, self.x) if self.loop else fn(self.x)
        return self

    def reverb(self, ir: np.ndarray, send: float, **kw) -> "Track":
        return self.process(lambda z: reverb(z, ir, send, **kw))


def circular(fn: Callable[[np.ndarray], np.ndarray], x: np.ndarray, down: int = 1, reps: int = 4) -> np.ndarray:
    """Apply a time-invariant process (filters, reverb, limiter, decimation: anything whose memory/look-ahead
    is shorter than a period) to a periodic signal and return its steady-state period, so the result loops
    seamlessly."""
    n = len(x)
    y = fn(np.tile(x, reps))
    m = n // down
    return y[(reps - 2) * m:(reps - 1) * m]


# ---------------------------------------------------------------------------------------------------------------
# Instruments

def burst(fc: float, q: float, tau: float, dur: float, seed: int, atk: float = 0.0002) -> np.ndarray:
    """A noise click: band-passed white noise with an exponential decay (time constant `tau`)."""
    n = ns(dur)
    t = tv(n)
    e = np.clip(t / atk, 0, 1) * np.exp(-t / tau) * end_fade(n, 0.001)
    return biquad(noise(n, seed) * e, "bp", fc, q) * math.sqrt(q)


# Sound registry

@dataclass
class Spec:
    name: str
    render: Callable[[], Track]
    loop: bool = False
    loudness: float = -20.0          # target K-weighted loudness (LUFS): momentary max (UI) / loop mean (panic)
    peak: float = -3.0               # true-peak ceiling (dBTP)
    hp: float = 50.0                 # final high-pass (Hz)


SPECS: list[Spec] = []


def sound(name: str, **kw):
    def deco(fn):
        SPECS.append(Spec(name, fn, **kw))
        return fn
    return deco


# ---- Materials --------------------------------------------------------------------------------------------

# Frequencies relative to the lowest mode, initial pressure and relative ring time.
# Two close modes on the porcelain rim beat gently as the strike dies away.
PORCELAIN = ((1, .74, 1), (1.0057, .29, .89), (2.68, .19, .38), (4.87, .084, .19), (7.06, .038, .12))
MAPLE = ((1, .8, 1), (1.61, .49, .78), (2.35, .29, .53), (3.92, .18, .33), (6.18, .07, .19))
STEEL = ((1, .52, .73), (1.493, .7, 1), (1.502, .28, .84), (2.975, .33, .4), (4.1, .19, .26), (6.9, .1, .15))


def strike(material, f: float, ring: float, seed: int, attack=.0016) -> np.ndarray:
    """Damped modes excited by a small contact patch. Vary the strike position and onset
    per hit, so successive taps on the same object sound related but never identical."""
    n = ns(ring * 1.05)
    t, r = tv(n), rng(seed)
    y = np.zeros(n)
    for ratio, amplitude, decay in material:
        if ratio * f > TOP:
            continue
        env = perc(n, attack / np.sqrt(ratio), ring * decay)
        weight = amplitude * r.uniform(.84, 1.12)
        y += weight * env * np.sin(TAU * f * ratio * t + r.uniform(-1.05, 1.05))
    return y


def latch(scale: float, seed: int, travel=.009) -> np.ndarray:
    """Spring contact, bottom-out, then a much smaller rebound."""
    t = Track(.087)
    t.add(burst(3450 * scale, 1.2, .0013, .012, seed), gain=1.65)
    t.add(strike(MAPLE, 480 * scale, .030, seed, .00055), .0004, .26)
    t.add(burst(1520 * scale, .92, .0022, .022, seed + 1), travel, 2.4)
    t.add(strike(MAPLE, 286 * scale, .043, seed + 1, .00083), travel, .53)
    t.add(burst(2360 * scale, 1.8, .0009, .008, seed + 2), travel + .0058, .71)
    return t.x


def felt(seed: int, length: float) -> np.ndarray:
    """Short friction gesture with an uneven grain, as if a key slid on cloth."""
    n = ns(length)
    grain = butter(noise(n, seed), "lowpass", 135, 1)
    air = butter(noise(n, seed + 1), "bandpass", [460, 3600])
    return air * gate(n, length * .56, length * .44) * np.clip(.66 + grain * 7, 0, 1)


# ---- UI sounds --------------------------------------------------------------------------------------------

def _keypress(scale: float, seed: int, travel: float) -> Track:
    return Track(.09).add(latch(scale, seed, travel))


@sound("keypress", loudness=-32, peak=-12)
def keypress():
    return _keypress(1, 102, .0078)


@sound("keypress-2", loudness=-32, peak=-12)
def keypress2():
    return _keypress(1.035, 109, .0085)


@sound("keypress-3", loudness=-32, peak=-12)
def keypress3():
    return _keypress(.965, 112, .0069)


def _tick(step: int) -> Track:
    # Four positions of a watch escapement. Open the damper on the last tick.
    t = Track(.16)
    t.add(latch(1.34, 211 + step, .005), gain=.38)
    t.add(strike(PORCELAIN, 814 + step * 9, .056 + step * .023, 235 + step, .001), .001, .35 + step * .042)
    return t


@sound("tick", loudness=-31, peak=-14)
def tick():
    return _tick(0)


@sound("tick-3", loudness=-31, peak=-14)
def tick3():
    return _tick(1)


@sound("tick-2", loudness=-30, peak=-13)
def tick2():
    return _tick(2)


@sound("tick-1", loudness=-29, peak=-12)
def tick1():
    return _tick(3)


@sound("countdown-start", loudness=-26, peak=-9)
def countdown_start():
    # A slightly hollow tap that sets the character of the seconds that follow.
    t = Track(.39)
    t.add(latch(.9, 306), gain=.48)
    t.add(strike(MAPLE, 307, .12, 311, .003), .006, .53)
    t.add(strike(PORCELAIN, 827, .275, 313, .004), .009, .45)
    return t.reverb(ROOM, .077)


@sound("enter", loudness=-22, peak=-7)
def enter():
    # The lid settles. A muted contact at the leading edge of the blur opens into
    # one warm, sustained resonance. The upper mode arrives through the body.
    t = Track(.89)
    t.add(felt(410, .118), gain=.32)
    t.add(latch(.72, 414, .014), .049, .23)
    t.add(strike(MAPLE, 174, .30, 415, .011), .06, .62)
    t.add(strike(PORCELAIN, 349.2, .77, 416, .023), .061, .59)
    t.add(strike(PORCELAIN, 523.4, .59, 417, .052), .076, .34)
    return t.reverb(ROOM, .15, lp=5200)


@sound("dismiss", loudness=-29, peak=-11)
def dismiss():
    t = Track(.205)
    t.add(felt(508, .080), gain=.77)
    t.add(latch(.83, 513, .012), .039, .32)
    t.add(strike(MAPLE, 223, .124, 516, .003), .05, .42)
    return t


@sound("unlock", loudness=-23.5, peak=-8)
def unlock():
    # The two halves of a clasp release. The same porcelain as entry, struck nearer the rim.
    t = Track(.54)
    t.add(latch(.77, 700), gain=.54)
    t.add(felt(702, .085), .003, .35)
    t.add(latch(1.22, 709, .006), .064, .40)
    t.add(strike(PORCELAIN, 524, .41, 710, .004), .068, .48)
    t.add(strike(PORCELAIN, 1046, .25, 711, .002), .069, .13)
    return t.reverb(ROOM, .098)


@sound("wrong-pin", loudness=-25.5, peak=-9)
def wrong_pin():
    # Two attempts against a felt stop, dry enough to be heard through fast typing.
    t = Track(.235)
    for i, at in enumerate([.0, .086]):
        t.add(latch(.81, 810 + i), at, .29)
        t.add(strike(MAPLE, 209 - 12 * i, .115, 817 + i, .003), at + .003, .72 - .13 * i)
    return t


@sound("question", loudness=-21.5, peak=-7)
def question():
    # Two taps on the rim, with the hand lifted on the second. Reserved for a human decision.
    t = Track(.84)
    t.add(strike(MAPLE, 400, .13, 912), gain=.29)
    t.add(strike(PORCELAIN, 659.25, .19, 914, .004), gain=.51)
    t.add(strike(PORCELAIN, 880, .63, 918, .004), .122, .62)
    t.add(strike(MAPLE, 438, .204, 924, .005), .123, .28)
    return t.reverb(ROOM, .138)


# ---- Alarms. Preserve saved identifiers and the visual beat periods. ---------------------------------------

@sound("panic-klaxon", loop=True, loudness=-15, peak=-2)
def signal_pair():
    t = Track(1.2, loop=True)
    for i in range(2):
        for j, at in enumerate([.014, .187]):
            s = strike(STEEL, 396 + 5 * i, .72 - .24 * j, 1130 + i + j, .008)
            t.add(s, i * .6 + at, .84 - .16 * j)
            t.add(strike(MAPLE, 299, .27, 1128 + i), i * .6 + at, .23)
    return t.reverb(ROOM, .09)


@sound("panic-mistake", loop=True, loudness=-15.5, peak=-2)
def bell_pair():
    # Default. Two different bells across a small interval. A quiet sympathetic ring
    # connects the strokes, keeping the alarm distinguishable from the question ping.
    t = Track(1.2, loop=True)
    for i, f in enumerate([783.99, 659.25]):
        at = i * .6 + .027
        t.add(strike(PORCELAIN, f, 1.1, 1223 + i, .008), at, .85)
        t.add(strike(STEEL, f * .5, .66, 1230 + i, .005), at, .44)
        t.add(strike(PORCELAIN, f * .999, .82, 1232 + i, .014), at + .092, .49)
    return t.reverb(ROOM, .12)


@sound("panic-siren", loop=True, loudness=-15, peak=-2)
def beacon():
    # Broad alternating pulses, rounded at both ends. Close upper partials carry the beat.
    t = Track(1.6, loop=True)
    for i, freq in enumerate([496, 662, 496, 662]):
        n = ns(.40)
        wave = tv(n) * TAU * freq
        body = .78 * np.sin(wave) + .32 * np.sin(wave * 1.009) + .29 * np.sin(wave * 2.002) + .14 * np.sin(wave * 2.99)
        t.add(body * gate(n, .032, .31), i * .4, .55)
        t.add(strike(STEEL, freq * .68, .48, 1302 + i, .008), i * .4, .61)
    return t.reverb(ROOM, .10)


@sound("panic-glitch", loop=True, loudness=-15, peak=-2)
def relay():
    t = Track(1.6, loop=True)
    for i in range(2):
        for j, at in enumerate([.013, .149, .296]):
            pitch = [420, 521, 622][j]
            t.add(strike(MAPLE, pitch, .32, 1410 + i + j, .004), i * .8 + at)
            t.add(strike(STEEL, pitch * 1.5, .52, 1451 + i + j, .006), i * .8 + at, .55)
    return t.reverb(ROOM, .09)


# Mastering, metering, output

DECIM = signal.firwin(255, 21_500.0, fs=SR, window=("kaiser", 10.0))
K_SOS = np.array([[1.53512485958697, -2.69169618940638, 1.19839281085285, 1.0, -1.69065929318241, 0.73248077421585],
                  [1.0, -2.0, 1.0, 1.0, -1.99004745483398, 0.99007225036621]])   # BS.1770 K-weighting @ 48 kHz


def decimate(x: np.ndarray) -> np.ndarray:
    return signal.resample_poly(x, 1, OS, window=DECIM)


def true_peak(y: np.ndarray, loop: bool) -> float:
    z = np.tile(y, 3) if loop else np.concatenate([y, np.zeros(64)])
    up = signal.resample_poly(z, 4, 1)
    if loop:
        up = up[len(up) // 3: 2 * len(up) // 3]
    return float(np.max(np.abs(up)))


def loudness(y: np.ndarray, loop: bool) -> tuple[float, float]:
    """(momentary-max LUFS over 400 ms windows, mean LUFS over the sound / loop)."""
    w = ns(0.4, SR_OUT)
    if loop:
        z = signal.sosfilt(K_SOS, np.tile(y, 4))[2 * len(y):3 * len(y)]
        ms_mean = float(np.mean(z ** 2))
        zz = np.concatenate([z, z[:w]])
    else:
        zz = signal.sosfilt(K_SOS, np.concatenate([np.zeros(w), y, np.zeros(w)]))
        ms_mean = float(np.mean(signal.sosfilt(K_SOS, y) ** 2))
    c = np.cumsum(np.concatenate([[0.0], zz ** 2]))
    mom = (c[w:] - c[:-w]) / w
    db = lambda v: -0.691 + 10.0 * math.log10(max(v, 1e-12))
    return db(float(mom.max())), db(ms_mean)


def master(spec: Spec, track: Track) -> tuple[np.ndarray, float]:
    """High-pass, decimate and level a rendered track. Loops are pushed into a look-ahead limiter until they
    reach their loudness target (returns the limiter's peak gain reduction in dB); one-shots are only scaled."""
    hp = lambda z: butter(z, "highpass", spec.hp, 2)
    if spec.loop:
        x = circular(hp, track.x)
        ceiling = 10 ** ((spec.peak - 0.4) / 20)
        drive = ceiling / np.max(np.abs(x))
        for _ in range(4):
            y = circular(lambda z: decimate(limit(drive * z, ceiling)), x, OS)
            delta = spec.loudness - loudness(y, True)[1]
            if abs(delta) < 0.15:
                break
            drive *= 10 ** (delta / 20)
        reduction = 20 * math.log10(max(1.0, drive * np.max(np.abs(x)) / ceiling))
        mean = loudness(y, True)[1]
        gain_db = min(spec.loudness - mean, spec.peak - 20 * math.log10(true_peak(y, True)))
        return y * 10 ** (gain_db / 20), reduction
    else:
        y = decimate(hp(track.x))
        # trim the tail once it is 72 dB below the peak, then fade the last 25 ms to zero
        env = np.abs(y)
        thresh = env.max() * 10 ** (-72 / 20)
        last = int(np.nonzero(env > thresh)[0][-1]) if np.any(env > thresh) else len(y) - 1
        y = y[: min(len(y), last + ns(0.012, SR_OUT))]
        m = min(len(y), ns(0.025, SR_OUT))
        y[-m:] *= 0.5 + 0.5 * np.cos(np.pi * np.arange(1, m + 1) / m)
        k = min(len(y), 24)
        y[:k] *= np.sin(0.5 * np.pi * np.arange(k) / k) ** 2
    mom = loudness(y, False)[0]
    gain_db = min(spec.loudness - mom, spec.peak - 20 * math.log10(true_peak(y, False)))
    return y * 10 ** (gain_db / 20), 0.0


def to_pcm16(y: np.ndarray, seed: int, loop: bool) -> np.ndarray:
    r = rng(seed)
    dither = r.uniform(-0.5, 0.5, len(y)) + r.uniform(-0.5, 0.5, len(y))       # TPDF, +-1 LSB
    if not loop:                                   # true digital silence at both ends of one-shots
        e = np.ones(len(y))
        e[:24] = 0.0
        e[-48:] = 0.0
        dither *= e
    q = np.round(y * 32767.0 + dither)
    if not loop:
        q[0] = 0
        q[-1] = 0
    return np.clip(q, -32768, 32767).astype("<i2")


def write_wav(path: Path, pcm: np.ndarray) -> None:
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR_OUT)
        w.writeframes(pcm.tobytes())


def read_wav(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as w:
        assert w.getnchannels() == 1 and w.getsampwidth() == 2 and w.getframerate() == SR_OUT, path
        return np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(float) / 32768.0


def stats(name: str, y: np.ndarray, loop: bool) -> str:
    dbfs = lambda v: 20 * math.log10(max(v, 1e-9))
    mom, mean = loudness(y, loop)
    active = y[np.abs(y) > 10 ** (-50 / 20)]
    rms = math.sqrt(float(np.mean(active ** 2))) if len(active) else 0.0
    line = (f"{name:18s} {len(y) / SR_OUT * 1000:7.0f} ms  peak {dbfs(np.max(np.abs(y))):6.1f} dBFS  "
            f"TP {dbfs(true_peak(y, loop)):6.1f} dBTP  RMS {dbfs(rms):6.1f}  M-max {mom:6.1f} LUFS")
    if loop:
        # seam check: the 2nd difference across the loop point vs. the largest 2nd differences inside the loop
        d2 = np.abs(np.diff(np.concatenate([y[-2:], y[:2]]), 2))
        inner = np.abs(np.diff(y, 2))
        line += (f"  mean {mean:6.1f} LUFS  seam d2 {d2.max() * 32768:5.0f} LSB"
                 f" (inner p99.9 {np.quantile(inner, .999) * 32768:5.0f})")
    else:
        line += f"  ends {int(round(y[0] * 32768))},{int(round(y[-1] * 32768))}"
    return line


def spectrogram(path: Path, y: np.ndarray, title: str) -> None:
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    fig, (a0, a1) = plt.subplots(2, 1, figsize=(10, 5.2), height_ratios=[1, 2.4], sharex=True)
    t = np.arange(len(y)) / SR_OUT
    a0.plot(t, y, lw=0.4, color="#3460F0")
    a0.set_ylim(-1, 1)
    a0.set_title(title, fontsize=10)
    f, tt, S = signal.spectrogram(y, fs=SR_OUT, nperseg=1024, noverlap=896, window="hann")
    a1.pcolormesh(tt, f[1:], 10 * np.log10(S[1:] + 1e-14), shading="auto", vmin=-120, vmax=-40, cmap="magma")
    a1.set_yscale("log")
    a1.set_ylim(50, 24000)
    a1.set_ylabel("Hz")
    a1.set_xlabel("s")
    fig.tight_layout()
    fig.savefig(path, dpi=90)
    plt.close(fig)


# Headless test of apps/mac/App/Sources/Core/SoundPlayer.swift: compiled together with this file (Swift 6, strict
# concurrency) and driven in AVAudioEngine's offline manual-rendering mode, so it never touches audio hardware.
PLAYER_TEST = r'''import Foundation
import AVFoundation

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let SR = 48_000
var failures = 0
@MainActor func check(_ cond: Bool, _ msg: String) {
    print((cond ? "PASS " : "FAIL ") + msg)
    if !cond { failures += 1 }
}
func samples(_ name: String) -> [Float] {
    let f = try! AVAudioFile(forReading: dir.appendingPathComponent("\(name).wav"), commonFormat: .pcmFormatFloat32, interleaved: false)
    let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
    try! f.read(into: b)
    return Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
}
func maxAbs(_ a: ArraySlice<Float>) -> Float { a.reduce(0) { max($0, abs($1)) } }
func maxStep(_ a: [Float]) -> Float { zip(a.dropFirst(), a).reduce(0) { max($0, abs($1.0 - $1.1)) } }

// 1. Every bundled file decodes.
let audit = SoundPlayer.audit(soundsDirectory: dir)
audit.forEach { print("   " + $0) }
check(audit.count == SoundPlayer.bundledSoundNames.count && audit.allSatisfy { $0.hasPrefix("ok ") }, "all \(audit.count) sounds decode with AVAudioFile")

let sp = SoundPlayer(soundsDirectory: dir, offlineRendering: true)

// 2. A UI one-shot comes out bit-exact, then silence.
sp.play(.enter)
let enter = samples("enter")
var out = sp.renderOffline(frames: enter.count + 4800)
var err: Float = 0
for i in 0..<enter.count { err = max(err, abs(out[i] - enter[i])) }
check(err < 1e-6, "enter plays sample-exact (max err \(err))")
check(maxAbs(out[enter.count...]) == 0, "silence after enter")

// 3. Overlap: three keypresses 10 ms apart rotate variants and sum.
let k1 = samples("keypress-2"), k2 = samples("keypress-3"), k3 = samples("keypress")
sp.play(.keypress); var a = sp.renderOffline(frames: 480)
sp.play(.keypress); a += sp.renderOffline(frames: 480)
sp.play(.keypress); a += sp.renderOffline(frames: 9600)
err = 0
for i in 0..<a.count {
    var e: Float = 0
    if i < k1.count { e += k1[i] }
    if i >= 480, i - 480 < k2.count { e += k2[i - 480] }
    if i >= 960, i - 960 < k3.count { e += k3[i - 960] }
    err = max(err, abs(a[i] - e))
}
check(err < 1e-5, "overlapping keypresses mix, variants rotate (max err \(err))")

// 4. Ticks: the last three seconds get their own sounds.
sp.playTick(remaining: 2)
let t2 = samples("tick-2")
out = sp.renderOffline(frames: t2.count)
err = zip(out, t2).reduce(0) { max($0, abs($1.0 - $1.1)) }
check(err < 1e-6, "playTick(remaining: 2) plays tick-2")

// 5. Panic: 150 ms fade-in, then a seamless loop at full volume.
sp.startPanic(soundID: "siren", volume: 1)
check(sp.isPanicPlaying, "isPanicPlaying after startPanic")
let siren = samples("panic-siren")
let L = siren.count
out = sp.renderOffline(frames: SR * 4)
check(abs(out[0]) < 1e-3, "fade-in starts from silence (first sample \(out[0]))")
let mid = 3600 // 75 ms → gain ≈ 0.5
let ratio = siren[mid] != 0 ? out[mid] / siren[mid] : 0.5
check(abs(ratio - 0.5) < 0.01, "fade-in is halfway at 75 ms (gain \(ratio))")
err = 0
for i in 7300..<out.count { err = max(err, abs(out[i] - siren[i % L])) }
check(err < 1e-6, "loop repeats sample-exact across \(out.count / L) loop points after the fade-in (max err \(err))")
let seam = abs(siren[0] - siren[L - 1])
check(seam <= maxStep(siren), "loop seam step \(seam) ≤ largest in-loop step \(maxStep(siren))")

// 6. Stop: 250 ms fade-out, no clicks, then digital silence.
let before = out
sp.stopPanic()
check(!sp.isPanicPlaying, "isPanicPlaying false after stopPanic")
out = sp.renderOffline(frames: SR / 2)
check(maxAbs(out[12_100...]) == 0, "silent after 250 ms fade-out")
let tail = 8192..<11_950
err = tail.reduce(0) { max($0, abs(out[$1] - siren[(before.count + $1) % L] * (1 - Float($1 + 1) / 12_000))) }
check(err < 0.001, "last render buffer retains the audible part of the fade (max err \(err))")
let steps = maxStep(Array(before.suffix(2000)) + out)
check(steps <= maxStep(siren) * 1.01, "no click across the stop (max step \(steps))")

// 7. Switching sounds while one plays fades the old one out (4 ms) and restarts the new one from its top.
sp.startPanic(soundID: "klaxon", volume: 0.5)
out = sp.renderOffline(frames: SR)
sp.startPanic(soundID: "glitch", volume: 0.5)
let sw = sp.renderOffline(frames: SR)
let klaxon = samples("panic-klaxon"), glitch = samples("panic-glitch")
let swStep = maxStep(Array(out.suffix(1000)) + Array(sw.prefix(2000)))
check(swStep <= max(maxStep(klaxon), maxStep(glitch)) * 0.25 + 0.02, "switching klaxon → glitch fades without a click (max step \(swStep))")
var bestOffset = -1
for off in 0...400 {
    var e: Float = 0
    for i in 8000..<12_800 { e = max(e, abs(sw[i] - 0.25 * glitch[(i - off) % glitch.count])) }
    if e < 1e-5 { bestOffset = off; break }
}
check(bestOffset >= 0, "switched loop starts from its first sample after the fade (offset \(bestOffset) frames)")

// 8. Unknown ids fall back to the first panic sound; volume changes ramp.
sp.startPanic(soundID: "does-not-exist", volume: 1)
out = sp.renderOffline(frames: SR)
check(sp.isPanicPlaying && maxAbs(out[...]) > 0.1, "unknown panic id still sounds (falls back to klaxon)")
sp.setPanicVolume(0)
out = sp.renderOffline(frames: SR / 4)
check(maxAbs(out[4000...]) == 0, "setPanicVolume(0) ramps to silence in 80 ms")
sp.stopPanic()
_ = sp.renderOffline(frames: SR / 2)

// 9. Preview: one loop (≥1.2 s) then fade, at volume²; ignored during a real alarm.
sp.preview(panicSoundID: "mistake", volume: 0.5)
out = sp.renderOffline(frames: SR * 2)
let mistake = samples("panic-mistake")
let pk = maxAbs(out[0..<57_600])
check(pk > 0.1 && pk <= maxAbs(mistake[...]) * 0.25 + 1e-4, "preview plays at volume² (peak \(pk))")
check(maxAbs(out[(57_600 + 12_100)...]) == 0, "preview fades out after one loop")
sp.startPanic(soundID: "siren", volume: 1)
sp.preview(panicSoundID: "glitch", volume: 1)
out = sp.renderOffline(frames: SR)
err = 0
for i in 7300..<out.count { err = max(err, abs(out[i] - siren[i % L])) }
check(err < 1e-6, "preview ignored while the alarm sounds")
sp.stopPanic()

_ = sp.renderOffline(frames: SR / 2)

// 10. Idle suspend: refuses while something sounds; after a stop/restart one-shots and the alarm still play.
sp.play(.question)
check(!sp.suspendIfIdle(), "does not suspend while a one-shot is playing")
_ = sp.renderOffline(frames: SR)
Thread.sleep(forTimeInterval: 2.4)  // busy-until is wall-clock; offline rendering outruns it
check(sp.suspendIfIdle(), "suspends once everything is silent")
sp.play(.unlock)
let unlock = samples("unlock")
out = sp.renderOffline(frames: unlock.count)
err = zip(out, unlock).reduce(0) { max($0, abs($1.0 - $1.1)) }
check(err < 1e-6, "one-shot plays sample-exact after an engine suspend/restart (max err \(err))")
Thread.sleep(forTimeInterval: 1.5)
check(sp.suspendIfIdle(), "suspends again")
sp.startPanic(soundID: "siren", volume: 1)
check(!sp.suspendIfIdle(), "does not suspend during an alarm")
out = sp.renderOffline(frames: SR * 2)
err = 0
for i in 7300..<out.count { err = max(err, abs(out[i] - siren[i % L])) }
check(err < 1e-6, "alarm loops sample-exact after an engine restart (max err \(err))")
sp.stopPanic()

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
'''


# Live variant: runs on the real default output device (the render block on the real-time IO thread, idle
# suspend/restart), inaudibly: UI volume 0 and the alarm at gain 1e-8 (-160 dB).
PLAYER_LIVE_TEST = r'''import Foundation
import AVFoundation

// Live (hardware) test, inaudible: UI volume 0 and panic gain ~1e-8 (-160 dB, below the DAC's LSB).
// Verifies the render block runs on the real-time IO thread without isolation crashes, and that the engine
// starts on demand and suspends itself when idle.
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
var failures = 0
@MainActor func check(_ cond: Bool, _ msg: String) {
    print((cond ? "PASS " : "FAIL ") + msg)
    if !cond { failures += 1 }
}
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

let sp = SoundPlayer(soundsDirectory: dir)
sp.uiVolume = 0
check(!sp.isEngineRunning, "engine not started by init")
sp.play(.keypress)
check(sp.isEngineRunning, "first sound starts the engine")
sp.startPanic(soundID: "siren", volume: 0.0001)   // gain 1e-8
wait(0.6)
check(sp.isPanicPlaying && sp.isPanicAudible, "panic voice rendering on the IO thread (no isolation crash)")
sp.setPanicVolume(0.0001)
sp.stopPanic()
wait(0.5)
check(!sp.isPanicAudible, "panic voice faded to silence on the IO thread")
sp.preview(panicSoundID: "glitch", volume: 0.0001)
wait(0.3)
check(sp.isPanicAudible, "preview rendering")
wait(1.6)
check(!sp.isPanicAudible, "preview stopped by itself after one loop")
print("waiting for the idle suspend (10 s)…")
wait(11.5)
check(!sp.isEngineRunning, "engine suspended itself after 10 s of silence")
sp.play(.tick)
check(sp.isEngineRunning, "engine restarts on the next sound")
wait(0.4)
print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
'''


def check_player(sounds: Path, test: str = PLAYER_TEST) -> int:
    import platform
    import subprocess
    import tempfile
    sys.stdout.flush()
    source = ROOT / "apps/mac/App/Sources/Core/SoundPlayer.swift"
    with tempfile.TemporaryDirectory() as tmp:
        main_swift, exe = Path(tmp) / "main.swift", Path(tmp) / "soundplayer-check"
        main_swift.write_text(test)
        build = subprocess.run(["xcrun", "swiftc", "-swift-version", "6", "-strict-concurrency=complete", "-O",
                                "-target", f"{platform.machine()}-apple-macos26.0",
                                str(source), str(main_swift), "-o", str(exe)])
        if build.returncode:
            return build.returncode
        return subprocess.run([str(exe), str(sounds)]).returncode


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT)
    ap.add_argument("--only", default="", help="comma-separated sound names")
    ap.add_argument("--report", action="store_true", help="print stats for the written files")
    ap.add_argument("--spectrograms", type=Path, help="write a waveform + spectrogram PNG per sound here")
    ap.add_argument("--no-render", action="store_true", help="don't render (use with --check-player)")
    ap.add_argument("--check-player", action="store_true",
                    help="compile SoundPlayer.swift with a headless test and run it against --out")
    ap.add_argument("--check-player-live", action="store_true",
                    help="same, on the real output device (inaudible; ~15 s)")
    args = ap.parse_args()
    if args.no_render:
        return checks(args)
    only = {s for s in args.only.split(",") if s}
    args.out.mkdir(parents=True, exist_ok=True)
    if args.spectrograms:
        args.spectrograms.mkdir(parents=True, exist_ok=True)
    for i, spec in enumerate(SPECS):
        if only and spec.name not in only:
            continue
        y, reduction = master(spec, spec.render())
        pcm = to_pcm16(y, 5000 + i, spec.loop)
        path = args.out / f"{spec.name}.wav"
        write_wav(path, pcm)
        back = read_wav(path)
        if args.report or args.spectrograms:
            print(stats(spec.name, back, spec.loop) + (f"  limiter GR {reduction:4.1f} dB" if spec.loop else ""))
        else:
            print(f"wrote {path.relative_to(ROOT) if path.is_relative_to(ROOT) else path}")
        if args.spectrograms:
            spectrogram(args.spectrograms / f"{spec.name}.png", np.tile(back, 2) if spec.loop else back,
                        spec.name + (" (2 loops)" if spec.loop else ""))
    return checks(args)


def checks(args) -> int:
    status = check_player(args.out) if args.check_player else 0
    if args.check_player_live and status == 0:
        status = check_player(args.out, PLAYER_LIVE_TEST)
    return status


if __name__ == "__main__":
    sys.exit(main())
