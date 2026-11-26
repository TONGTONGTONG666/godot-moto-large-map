"""Bake the model-specific loops from the credited field recordings and firing models."""

from dataclasses import dataclass
from pathlib import Path
import struct
import wave

import numpy as np
from scipy.ndimage import gaussian_filter1d
from scipy.signal import resample


AUDIO = Path(__file__).resolve().parents[1] / "assets" / "audio"
RATE = 48000
REFERENCE_RPM = 3200
CYCLES = 64
FRAMES = RATE * 120 * CYCLES // REFERENCE_RPM
REFERENCE_BAND_LIMIT = 4000
LAYERS = ("body", "rev", "drive")


@dataclass(frozen=True)
class Voice:
    rpm: int
    band_hz: tuple[int, int]
    resonances: tuple[tuple[int, float], ...]
    texture_donor: str
    texture_level: float


@dataclass(frozen=True)
class Engine:
    firing_degrees: tuple[int, ...]
    cylinder_levels: tuple[float, ...]
    variation: float
    voices: tuple[Voice, Voice, Voice]


ENGINES = {
    "bmw_s1000rr": Engine(
        (0, 180, 360, 540), (1.0, 0.98, 1.02, 0.99), 0.035,
        (
            Voice(1900, (40, 550), ((155, 0.9), (470, 1.1)), "four_idle", 0.34),
            Voice(9700, (115, 3500), ((420, 0.9), (1330, 1.5), (2600, 0.7)), "four_rev", 0.38),
            Voice(10200, (780, 4800), ((1760, 1.7), (3250, 1.2)), "four_rev", 0.48),
        ),
    ),
    "yamaha_mt07": Engine(
        (0, 270), (1.0, 0.94), 0.065,
        (
            Voice(1750, (42, 520), ((116, 1.2), (335, 1.15)), "twin_idle", 0.36),
            Voice(6300, (65, 2200), ((275, 1.15), (780, 1.7)), "twin_rev", 0.34),
            Voice(6600, (380, 3150), ((670, 0.85), (1470, 1.5)), "twin_rev", 0.46),
        ),
    ),
    "honda_crf1100l": Engine(
        (0, 270), (1.0, 0.89), 0.055,
        (
            Voice(1600, (30, 330), ((76, 1.6), (191, 0.9)), "twin_idle", 0.30),
            Voice(5250, (38, 1280), ((138, 1.6), (392, 1.15)), "twin_rev", 0.29),
            Voice(5500, (220, 1690), ((440, 1.4), (880, 0.9)), "twin_rev", 0.39),
        ),
    ),
}


def unit_rms(samples):
    samples = samples - samples.mean()
    return samples / np.sqrt(np.mean(samples**2))


def voicing(frequency, voice):
    low, high = voice.band_hz
    band = (frequency**2 / (frequency**2 + low**2)) / (1.0 + (frequency / high)**2)**1.4
    for center, strength in voice.resonances:
        band *= 1.0 + strength * np.exp(-0.5 * ((frequency - center) / (center * 0.36))**2)
    return band


def firing_wave(engine, voice):
    cycle_rate = REFERENCE_RPM / 120
    orders = np.arange(1, int(REFERENCE_BAND_LIMIT / cycle_rate) + 1)
    angles = np.array(engine.firing_degrees) / 720
    impulses = np.exp(-2j * np.pi * orders[:, None] * angles) @ engine.cylinder_levels
    frequency = orders * voice.rpm / 120
    pressure_response = (1.0 + 1j * orders / 13.0)**-1.3
    rolloff = np.exp(-2 * (orders * cycle_rate / REFERENCE_BAND_LIMIT)**6)
    spectrum = np.zeros(FRAMES // 2 + 1, dtype=np.complex128)
    spectrum[orders * CYCLES] = impulses * pressure_response * voicing(frequency, voice) * rolloff
    return unit_rms(np.fft.irfft(spectrum, FRAMES))


def field_texture(voice):
    with wave.open(str(AUDIO / f"{voice.texture_donor}.wav"), "rb") as donor:
        if donor.getnchannels() != 1 or donor.getsampwidth() != 2:
            raise ValueError(f"Expected mono PCM16 in {voice.texture_donor}.wav")
        samples = np.frombuffer(donor.readframes(donor.getnframes()), dtype="<i2").astype(float)
        seconds = donor.getnframes() / donor.getframerate()

    repeats = max(1, round(CYCLES * 120 / voice.rpm / seconds))
    samples = resample(np.tile(samples, repeats), FRAMES)
    spectrum = np.fft.rfft(samples)
    phase_hz = np.fft.rfftfreq(FRAMES, 1 / RATE)
    sound_hz = phase_hz * voice.rpm / REFERENCE_RPM
    power = abs(spectrum)**2
    neighborhood = gaussian_filter1d(power, sigma=18)
    detone = np.minimum(1.0, np.sqrt(1.7 * neighborhood / np.maximum(power, 1e-9)))
    low = max(voice.band_hz[0], 150)
    contour = sound_hz**2 / (sound_hz**2 + low**2) / (1 + (sound_hz / voice.band_hz[1])**2)
    cutoff = np.exp(-2 * (phase_hz / REFERENCE_BAND_LIMIT)**6)
    return unit_rms(np.fft.irfft(spectrum * detone * contour * cutoff, FRAMES))


def render(engine, voice, variation):
    pulses = firing_wave(engine, voice)
    texture = field_texture(voice)
    envelope = 0.78 + 0.30 * np.tanh(abs(pulses))
    samples = pulses * variation + voice.texture_level * texture * envelope
    samples = unit_rms(samples)
    return samples * min(0.23, 0.80 / max(abs(samples)))


def write_loop(path, samples):
    pcm = np.rint(samples * 32767).astype("<i2").tobytes()
    fmt = struct.pack("<HHIIHH", 1, 1, RATE, RATE * 2, 2, 16)
    sampler = struct.pack("<15I", 0, 0, round(1e9 / RATE), 60, 0, 0, 0, 1, 0,
                          0, 0, 0, len(samples) - 1, 0, 0)
    chunks = b"".join(
        tag + struct.pack("<I", len(data)) + data
        for tag, data in ((b"fmt ", fmt), (b"smpl", sampler), (b"data", pcm))
    )
    path.write_bytes(b"RIFF" + struct.pack("<I", 4 + len(chunks)) + b"WAVE" + chunks)


def main():
    revolution = np.arange(FRAMES) * (2 * np.pi / FRAMES)
    for index, (engine_id, engine) in enumerate(ENGINES.items()):
        variation = 1 + engine.variation * (
            np.sin(7 * revolution + index) + 0.55 * np.sin(17 * revolution + 0.8)
        )
        for layer, voice in zip(LAYERS, engine.voices):
            samples = render(engine, voice, variation)
            path = AUDIO / f"{engine_id}_{layer}.wav"
            write_loop(path, samples)
            print(f"{path.name}  peak {max(abs(samples)):.3f}  RMS {np.sqrt(np.mean(samples**2)):.3f}")


if __name__ == "__main__":
    main()
