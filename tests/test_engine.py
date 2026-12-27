"""无需字体素材即可运行的模板、目录和兼容副本检查。"""

import tempfile
import unittest
from pathlib import Path

from engine import discover, validate_template
from latin import add_compatibility_paths


class ConversionTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def test_missing_template(self):
        with self.assertRaisesRegex(ValueError, "PingFangUI"):
            validate_template(self.root / "missing.ttc")

    def test_skip_existing_output_and_application(self):
        for folder in ("App.app", "ready", ".hidden", "input"):
            path = self.root / folder
            path.mkdir()
            (path / "PingFang.ttc").touch()
        (self.root / "ready/PingFangUI.ttc").touch()
        self.assertEqual(list(discover(self.root)), [self.root / "input/PingFang.ttc"])

    def test_copy_only_available_files(self):
        (self.root / "Core").mkdir()
        (self.root / "Core/SFUI.ttf").write_bytes(b"test")
        add_compatibility_paths(self.root)
        self.assertEqual((self.root / "CoreUI/SFUI.ttf").read_bytes(), b"test")
        self.assertFalse((self.root / "CoreAddition").exists())
