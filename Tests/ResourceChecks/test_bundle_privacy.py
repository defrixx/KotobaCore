import os
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'Scripts'))
import check_bundle_privacy as audit


class BundlePrivacyTest(unittest.TestCase):
    def test_finds_binary_paths_and_validates_framework_symlinks(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = Path(tmp) / 'Example.app'
            version = app / 'Contents/Frameworks/F.framework/Versions/A'
            version.mkdir(parents=True)
            (version / 'F').write_bytes(b'\x00/Users/' + b'privateuser/project/file.swift\x00')
            os.symlink('A', version.parent / 'Current')
            os.symlink('../../../../outside', app / 'Contents/Frameworks/unsafe')
            os.symlink(str(version), app / 'Contents/Frameworks/absolute')
            result = audit.audit(app)['counts']
            self.assertEqual(result['regular_files'], 1)
            self.assertEqual(result['home_directory_path'], 1)
            self.assertEqual(result['symlinks'], 3)
            self.assertEqual(result['unsafe_symlink'], 2)

    def test_clean_app_and_empty_app(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = Path(tmp) / 'Example.app'
            app.mkdir()
            with self.assertRaises(ValueError):
                audit.audit(app)
            (app / 'content').write_bytes(b'clean binary\x00')
            self.assertEqual(audit.audit(app)['counts'], {'regular_files': 1, 'symlinks': 0})


if __name__ == '__main__':
    unittest.main()
