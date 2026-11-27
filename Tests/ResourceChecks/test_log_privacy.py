import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class LogPrivacyTest(unittest.TestCase):
    def test_app_does_not_explicitly_publish_interpolated_log_values(self):
        # Application logs may include user-created words, answers and paths.
        # Keep dynamic values private even when adding new log statements.
        for source in (ROOT / 'Sources/KotobaCoreApp').rglob('*.swift'):
            text = source.read_text(encoding='utf-8')
            self.assertIsNone(re.search(r'privacy\s*:\s*\.public|%\{public\}', text), source.name)


if __name__ == '__main__':
    unittest.main()
