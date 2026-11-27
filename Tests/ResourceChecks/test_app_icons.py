import json
import struct
import unittest
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ICONS = ROOT / 'Packaging/AppIcon.iconset'


def png_size(data):
    if data[:8] != b'\x89PNG\r\n\x1a\n' or data[12:16] != b'IHDR':
        raise ValueError('invalid PNG')
    return struct.unpack('>II', data[16:24])


class AppIconTest(unittest.TestCase):
    def test_icons_contain_only_necessary_png_chunks(self):
        allowed = {b'IHDR', b'PLTE', b'IDAT', b'IEND', b'sRGB', b'gAMA', b'cHRM', b'tRNS'}
        files = list(ICONS.glob('*.png')) + list((ROOT / 'Packaging/Assets.xcassets/AppIcon.appiconset').glob('*.png'))
        self.assertEqual(len(files), 28)
        for path in files:
            data = path.read_bytes()
            png_size(data)
            offset, seen = 8, []
            while offset + 12 <= len(data):
                length = struct.unpack('>I', data[offset:offset + 4])[0]
                end = offset + 12 + length
                self.assertLessEqual(end, len(data), path.name)
                kind = data[offset + 4:offset + 8]
                self.assertIn(kind, allowed, path.name)
                actual_crc = struct.unpack('>I', data[end - 4:end])[0]
                self.assertEqual(actual_crc, zlib.crc32(data[offset + 4:end - 4]), path.name)
                seen.append(kind)
                offset = end
                if kind == b'IEND':
                    break
            self.assertEqual(offset, len(data), path.name)
            self.assertEqual(seen[0], b'IHDR', path.name)
            self.assertEqual(seen[-1], b'IEND', path.name)
            self.assertIn(b'IDAT', seen, path.name)

    def test_icns_chunks_match_generated_pngs_and_dimensions(self):
        files = {'icp4': ('icon_16x16.png', 16), 'icp5': ('icon_32x32.png', 32),
                 'icp6': ('icon_32x32@2x.png', 64), 'ic07': ('icon_128x128.png', 128),
                 'ic08': ('icon_256x256.png', 256), 'ic09': ('icon_512x512.png', 512),
                 'ic10': ('icon_512x512@2x.png', 1024), 'ic11': ('icon_16x16@2x.png', 32),
                 'ic12': ('icon_32x32@2x.png', 64), 'ic13': ('icon_128x128@2x.png', 256),
                 'ic14': ('icon_256x256@2x.png', 512)}
        data = (ROOT / 'Packaging/AppIcon.icns').read_bytes()
        self.assertEqual(data[:4], b'icns')
        self.assertEqual(struct.unpack('>I', data[4:8])[0], len(data))
        offset, seen = 8, set()
        while offset < len(data):
            kind = data[offset:offset + 4].decode('ascii')
            length = struct.unpack('>I', data[offset + 4:offset + 8])[0]
            self.assertGreaterEqual(length, 8)
            self.assertLessEqual(offset + length, len(data))
            self.assertIn(kind, files)
            self.assertNotIn(kind, seen)
            filename, size = files[kind]
            chunk = data[offset + 8:offset + length]
            self.assertEqual(chunk, (ICONS / filename).read_bytes())
            self.assertEqual(png_size(chunk), (size, size))
            seen.add(kind)
            offset += length
        self.assertEqual(offset, len(data))
        self.assertEqual(seen, set(files))

    def test_ios_asset_dimensions_match_catalog(self):
        directory = ROOT / 'Packaging/Assets.xcassets/AppIcon.appiconset'
        catalog = json.loads((directory / 'Contents.json').read_text())
        for entry in catalog['images']:
            filename = entry.get('filename')
            if not filename:
                continue
            width, height = map(float, entry['size'].split('x'))
            scale = int(entry['scale'].removesuffix('x'))
            self.assertEqual(png_size((directory / filename).read_bytes()),
                             (int(width * scale), int(height * scale)), filename)


if __name__ == '__main__':
    unittest.main()
