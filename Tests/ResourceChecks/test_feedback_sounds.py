import io
import struct
import sys
import unittest
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'Scripts'))
import generate_feedback_sounds as synth


def decode(data):
    with wave.open(io.BytesIO(data), 'rb') as wav:
        params = (wav.getnchannels(), wav.getsampwidth(), wav.getframerate(), wav.getnframes())
        raw = wav.readframes(wav.getnframes())
    return params, struct.unpack('<' + 'h' * (len(raw) // 2), raw)


class FeedbackSoundTest(unittest.TestCase):
    def test_bundled_sounds_match_synthesis_without_external_samples(self):
        generated = []
        for name, notes in synth.SOUNDS.items():
            with self.subTest(name=name):
                actual_params, actual = decode((ROOT / 'Sources/KotobaCoreApp/Resources/Sounds' / name).read_bytes())
                expected_params, expected = decode(synth.generate(notes))
                self.assertEqual(actual_params, (1, 2, 44100, 8820))
                self.assertEqual(actual_params, expected_params)
                # Account for possible platform libm rounding near an integer boundary.
                self.assertLessEqual(max(abs(a-b) for a, b in zip(actual, expected)), 1)
                self.assertEqual(actual[0], 0)
                self.assertEqual(actual[-1], 0)
                self.assertGreater(max(abs(x) for x in actual), 1000)
                self.assertLessEqual(max(abs(x) for x in actual), 6554)
                generated.append(actual)
        self.assertNotEqual(*generated)


if __name__ == '__main__':
    unittest.main()
