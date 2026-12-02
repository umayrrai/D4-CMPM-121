# /// script
# requires-python = ">=3.11"
# ///
"""Sound as code: synthesize the train game's sound effects into sfx/*.wav.

Standard library only. Each sound is a list of samples between -1 and 1;
change a frequency or a shape, run `deno task sfx`, and replay.
"""
import math
import os
import random
import struct
import wave

RATE = 22050


def sweep(start_hz: float, end_hz: float, seconds: float, shape: str = "square") -> list[float]:
    """A tone gliding from start_hz to end_hz, fading out as it goes."""
    samples, phase, count = [], 0.0, int(RATE * seconds)
    for i in range(count):
        progress = i / count
        phase += (start_hz + (end_hz - start_hz) * progress) / RATE
        if shape == "square":
            value = 1.0 if phase % 1 < 0.5 else -1.0
        elif shape == "noise":
            value = random.uniform(-1, 1)
        else:
            value = math.sin(2 * math.pi * phase)
        samples.append(value * (1 - progress) ** 2)
    return samples


def soften(samples: list[float], amount: float = 0.3) -> list[float]:
    """Smooth out noise so it sounds like steam instead of static."""
    out, last = [], 0.0
    for s in samples:
        last += (s - last) * amount
        out.append(last)
    return out


def blast(seconds: float, hz: float) -> list[float]:
    """One whistle toot: two notes a third apart, a bit of breath, short fade in and out."""
    samples = []
    for i in range(int(RATE * seconds)):
        t = i / RATE
        fade = min(1.0, t / 0.02, (seconds - t) / 0.08)
        tone = math.sin(2 * math.pi * hz * t) + math.sin(2 * math.pi * hz * 1.25 * t)
        samples.append((tone * 0.5 + random.uniform(-0.08, 0.08)) * fade)
    return samples


def save(name: str, samples: list[float], volume: float = 0.35) -> None:
    os.makedirs("sfx", exist_ok=True)
    with wave.open(f"sfx/{name}.wav", "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(b"".join(struct.pack("<h", int(s * volume * 32767)) for s in samples))


def whistle() -> list[float]:
    """Toot, toooot."""
    return blast(0.16, 440) + [0.0] * int(RATE * 0.07) + blast(0.34, 440)


def crash() -> list[float]:
    """A low thud, a roar of noise, and some metal ringing."""
    count = int(RATE * 1.2)
    thud = sweep(140, 30, 0.6, "sine")
    roar = soften([random.uniform(-1, 1) * math.exp(-5 * i / RATE) for i in range(count)])
    clang = [
        (math.sin(2 * math.pi * 310 * i / RATE) + math.sin(2 * math.pi * 487 * i / RATE))
        * math.exp(-7 * i / RATE) * 0.15
        for i in range(count)
    ]
    thud += [0.0] * (count - len(thud))
    return [t + r * 2 + c for t, r, c in zip(thud, roar, clang)]


def chuffs(count: int = 8, spacing: float = 0.12) -> list[float]:
    """Engine loop: one chuff per game tick, the first one a little louder.
    The last chuff wraps into the start, so it repeats without a click."""
    total = int(RATE * spacing * count)
    samples = [0.0] * total
    for n in range(count):
        loudness = 1.0 if n % 4 == 0 else 0.6
        puff = soften([random.uniform(-1, 1) for _ in range(int(RATE * 0.1))], 0.2)
        for i, s in enumerate(puff):
            samples[(int(RATE * spacing * n) + i) % total] += s * 4 * loudness * math.exp(-35 * i / RATE) * min(1.0, i / 40) 
    return samples


random.seed(121)  
save("train_whistle", whistle(), volume=0.5)
save("train_crash", crash(), volume=0.4)
save("steam_chuff", chuffs(), volume=0.4)
print("Built sfx/train_whistle.wav, sfx/train_crash.wav, sfx/steam_chuff.wav")