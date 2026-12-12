"""Synthesize the player's slide loop.

The loop used to be a cut of the title screen's debris recording, which is why
it read as the intro whenever the player slid. It is now generated here instead:
band-limited noise for the scrape, a low body under it and a sparse crackle for
grit. Nothing from `melt_debris.mp3` is involved.

The tail is equal-power crossfaded onto the head, so the file loops without the
seam click the docs warn about.

    python tools/make_slide_loop.py
    -> assets/audio/sfx/slide_loop.ogg   (1.80 s, mono, Ogg Vorbis)
"""

import math
import os
import random
import subprocess
import tempfile
import wave

SR = 44100
LOOP_SECONDS = 1.80
CROSS_SECONDS = 0.25
SEED = 20261204
OUT = os.path.join("assets", "audio", "sfx", "slide_loop.ogg")


def one_pole_lowpass(samples, cutoff):
    """Single-pole low pass. Cheap, and the roll-off is what shapes the noise."""
    alpha = math.exp(-2.0 * math.pi * cutoff / SR)
    out = [0.0] * len(samples)
    y = 0.0
    for i, x in enumerate(samples):
        y = (1.0 - alpha) * x + alpha * y
        out[i] = y
    return out


def band(noise, low, high):
    """Band-limit white noise by subtracting two one-pole low passes."""
    low_part = one_pole_lowpass(noise, low)
    high_part = one_pole_lowpass(noise, high)
    return [h - l for h, l in zip(high_part, low_part)]


def crackle_envelope(count, total, tau_range):
    """Sparse decaying grains: the grit under a boot, not a smooth hiss."""
    env = [0.0] * total
    rng = random.Random(SEED + 17)
    for _ in range(count):
        start = rng.randrange(total)
        tau = rng.uniform(*tau_range) * SR
        length = min(total - start, int(tau * 6.0))
        gain = rng.uniform(0.15, 1.0)
        for i in range(length):
            env[start + i] += gain * math.exp(-i / tau)
    return env


def slow_modulation(total):
    """Uneven drag: the scrape never holds one level for the whole take."""
    rng = random.Random(SEED + 31)
    waves = []
    for freq in (1.7, 3.9, 7.3, 11.9):
        waves.append((freq, rng.uniform(0.0, math.tau), rng.uniform(0.10, 0.28)))
    out = [0.0] * total
    for i in range(total):
        t = i / SR
        value = 0.72
        for freq, phase, depth in waves:
            value += depth * math.sin(math.tau * freq * t + phase)
        out[i] = value
    return out


def build():
    rng = random.Random(SEED)
    length = int(round(LOOP_SECONDS * SR))
    fade = int(round(CROSS_SECONDS * SR))
    total = length + fade
    white = [rng.uniform(-1.0, 1.0) for _ in range(total)]

    # Concrete under a boot: bright scrape over a dull body.
    scrape = band(white, 350.0, 3200.0)
    mid = band(white, 90.0, 900.0)
    body = band(white, 35.0, 160.0)

    # A second noise source gives the grit its own texture instead of doubling
    # the scrape's.
    rng2 = random.Random(SEED + 7)
    grit_noise = [rng2.uniform(-1.0, 1.0) for _ in range(total)]
    grit = band(grit_noise, 900.0, 5200.0)
    grit_env = crackle_envelope(520, total, (0.004, 0.014))

    mod = slow_modulation(total)
    mix = [0.0] * total
    for i in range(total):
        m = max(0.0, mod[i])
        mix[i] = (
            0.55 * scrape[i] * m
            + 1.00 * mid[i] * m
            + 1.20 * body[i]
            + 0.35 * grit[i] * min(3.0, grit_env[i])
        )

    # Normalise, then soft clip so the loud crackles round off instead of
    # clicking.
    peak = max(abs(v) for v in mix) or 1.0
    mix = [math.tanh(1.6 * v / peak) for v in mix]
    peak = max(abs(v) for v in mix) or 1.0
    mix = [0.88 * v / peak for v in mix]

    # Equal-power crossfade of the tail onto the head so the loop has no seam.
    out = mix[:length]
    for i in range(fade):
        w = i / fade
        head = math.cos(w * math.pi * 0.5)
        tail = math.sin(w * math.pi * 0.5)
        out[i] = mix[length + i] * head + mix[i] * tail
    return out


def write_wav(samples, path):
    frames = bytearray()
    for v in samples:
        s = int(max(-1.0, min(1.0, v)) * 32767.0)
        frames += s.to_bytes(2, "little", signed=True)
    with wave.open(path, "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(SR)
        handle.writeframes(bytes(frames))


def main():
    samples = build()
    with tempfile.TemporaryDirectory() as tmp:
        wav_path = os.path.join(tmp, "slide_loop.wav")
        write_wav(samples, wav_path)
        subprocess.run(
            [
                "ffmpeg", "-y", "-loglevel", "error",
                "-i", wav_path,
                "-c:a", "libvorbis", "-q:a", "6",
                OUT,
            ],
            check=True,
        )
    print("wrote %s (%.2f s)" % (OUT, len(samples) / SR))


if __name__ == "__main__":
    main()
