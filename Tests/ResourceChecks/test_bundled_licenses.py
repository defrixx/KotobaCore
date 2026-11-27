import json
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LICENSES = ROOT / 'Sources/KotobaCoreApp/Resources/Licenses'


class BundledLicensesTest(unittest.TestCase):
    def test_license_documents_are_bundled_by_xcode_and_selected_by_app(self):
        names = ['THIRD_PARTY_NOTICES', 'EDRDG-license', 'JMdict-DTD-documentation',
                 'KANJIDIC2-overview', 'KANJIDIC2-DTD-documentation', 'CC-BY-SA-4.0', 'KotobaCore-MIT']
        project_file = ROOT / 'KotobaCore.xcodeproj/project.pbxproj'
        project = json.loads(subprocess.check_output(['plutil', '-convert', 'json', '-o', '-', str(project_file)]))
        objects = project['objects']
        targets = [obj for obj in objects.values() if obj.get('isa') == 'PBXNativeTarget' and obj.get('name') == 'KotobaCore']
        self.assertEqual(len(targets), 1)
        phases = [objects[phase] for phase in targets[0]['buildPhases']
                  if objects[phase].get('isa') == 'PBXResourcesBuildPhase']
        self.assertEqual(len(phases), 1)
        resource_paths = {objects[objects[item]['fileRef']].get('path') for item in phases[0]['files']
                          if 'fileRef' in objects[item]}
        app = (ROOT / 'Sources/KotobaCoreApp/KotobaCoreApp.swift').read_text()
        for name in names:
            self.assertTrue((LICENSES / f'{name}.txt').is_file(), name)
            self.assertIn(f'Sources/KotobaCoreApp/Resources/Licenses/{name}.txt', resource_paths)
            self.assertIn(f'"{name}"', app)
        self.assertEqual((LICENSES / 'THIRD_PARTY_NOTICES.txt').read_bytes(),
                         (ROOT / 'THIRD_PARTY_NOTICES.md').read_bytes())
        self.assertEqual((LICENSES / 'KotobaCore-MIT.txt').read_bytes(), (ROOT / 'LICENSE').read_bytes())

    def test_jmdict_documentation_is_nonempty_and_identifies_source(self):
        doc = (LICENSES / 'JMdict-DTD-documentation.txt').read_text()
        self.assertIn('https://www.edrdg.org/jmdict/jmdict_dtd_h.html', doc)
        self.assertIn('<!DOCTYPE JMdict', doc)
        self.assertIn('<!ELEMENT entry', doc)
        self.assertGreater(len(doc), 10000)


if __name__ == '__main__':
    unittest.main()
