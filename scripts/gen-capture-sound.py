#!/usr/bin/env python3
"""Generate the capture sound (F-015 FR-60): a short two-part shutter click.

The sound is synthesised here (filtered noise bursts with exponential decay and a low thump), so it is
our own work with no third-party licence. Output: Sources/SShotApp/Resources/capture-shutter.wav
Usage: python3 scripts/gen-capture-sound.py
"""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parent.parent / "Sources/SShotApp/Resources/capture-shutter.wav"


def click(length_s: float, decay: float, tone_hz: float, noise_mix: float, rng: random.Random) -> list[float]:
    n = int(RATE * length_s)
    out, prev = [], 0.0
    for i in range(n):
        t = i / RATE
        env = math.exp(-t * decay)
        noise = rng.uniform(-1, 1)
        prev = prev * 0.55 + noise * 0.45  # gentle low-pass keeps it from sounding harsh
        out.append(env * (noise_mix * prev + (1 - noise_mix) * math.sin(2 * math.pi * tone_hz * t)))
    return out


def main() -> None:
    rng = random.Random(15)  # fixed seed: the file is reproducible
    first = click(0.05, 70, 1800, 0.8, rng)
    gap = [0.0] * int(RATE * 0.035)
    second = click(0.07, 45, 900, 0.7, rng)
    samples = first + gap + second
    peak = max(abs(s) for s in samples) or 1.0
    scale = 0.6 / peak  # leave headroom: this plays on every capture
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s * scale)) * 32767)) for s in samples))
    print(f"wrote {OUT} ({len(samples) / RATE:.3f}s)")


if __name__ == "__main__":
    main()
