#!/usr/bin/env python3
"""Generate the app's short feedback tones from sine waves without samples."""
import argparse
import io
import math
import struct
import wave
from pathlib import Path

RATE = 44_100
AMPLITUDE = 0.20
# Each note fades in and out to avoid clicks; no recorded or external audio is used.
SOUNDS = {'answer_success.wav': (660.0, 880.0), 'answer_failure.wav': (440.0, 330.0)}


def generate(frequencies):
    samples = []
    frames_per_note = round(RATE * 0.09)
    gap_frames = round(RATE * 0.01)
    fade_frames = round(RATE * 0.012)
    for frequency in frequencies:
        for n in range(frames_per_note):
            fade = min(1.0, n / fade_frames, (frames_per_note - 1 - n) / fade_frames)
            value = AMPLITUDE * fade * math.sin(2 * math.pi * frequency * n / RATE)
            samples.append(round(value * 32767))
        samples.extend([0] * gap_frames)
    out = io.BytesIO()
    with wave.open(out, 'wb') as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(RATE)
        wav.writeframes(struct.pack('<' + 'h' * len(samples), *samples))
    return out.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output-dir', type=Path, required=True, help='existing directory; output files must not exist')
    args = parser.parse_args()
    if not args.output_dir.is_dir():
        parser.error('output directory must already exist')
    data = {name: generate(notes) for name, notes in SOUNDS.items()}
    if any((args.output_dir / name).exists() for name in data):
        parser.error('refusing to overwrite an existing output')
    for name, raw in data.items():
        with (args.output_dir / name).open('xb') as f:
            f.write(raw)
    print('Generated two original PCM feedback tones; no samples used')


if __name__ == '__main__':
    main()
