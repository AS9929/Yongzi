"""使用合成字体检查完整转换、取消、预览和目录识别。"""

import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import zipfile
from pathlib import Path

from fontTools.pens.boundsPen import BoundsPen
from fontTools.ttLib import TTCollection, TTFont

import fonts
from engine import collect, discover, title, validate_template
from latin import add_compatibility_paths, sources

ENGINE = Path(__file__).parent.parent / "engine.py"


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

    def test_extracted_english_folder(self):
        folder = self.root / "某字体/英文/iOS14/Core"
        folder.mkdir(parents=True)
        (folder / "SFUI.ttf").touch()
        pack = folder.parent.resolve()
        self.assertEqual(collect([self.root]), [pack])
        self.assertEqual(title(pack), "某字体")
        self.assertEqual(list(sources(pack, self.root)), ["SFUI.ttf"])
        # 同一套里有中文集合时，英文目录随它一起转换，不重复列出。
        chinese = self.root / "某字体/中文/PingFang.ttc"
        chinese.parent.mkdir()
        chinese.touch()
        self.assertEqual(collect([self.root]), [chinese.resolve()])

    def test_chinese_archive_paths_without_locale(self):
        archive = self.root / "pack.zip"
        with zipfile.ZipFile(archive, "w") as file:
            file.writestr("包/英文/iOS14/Core/SFUI.ttf", b"test")
        code = (
            "import sys; from pathlib import Path; from latin import sources;"
            "print(sources(Path(sys.argv[1]), Path(sys.argv[2]))['SFUI.ttf'].read_text())"
        )
        result = subprocess.run(
            [sys.executable, "-c", code, archive, self.root],
            env={"PYTHONPATH": str(ENGINE.parent)},
            capture_output=True,
            check=True,
            text=True,
        )
        self.assertEqual(result.stdout.strip(), "test")


class EndToEndTests(unittest.TestCase):
    """合成字体只生成一次，各测试写入独立目录。"""

    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory()
        cls.addClassCleanup(directory.cleanup)
        cls.root = Path(directory.name)
        cls.template = cls.root / "PingFangUI.ttc"
        # 模板比来源多一个字，应保留模板自己的字形。
        fonts.template(cls.template, [*fonts.CODES, 0x9FA5])
        cls.pack = cls.root / "测试字体.zip"
        legacy = cls.root / "legacy.ttc"
        fonts.legacy(legacy, {"Light": 300, "Regular": 500, "Semibold": 700})
        with zipfile.ZipFile(cls.pack, "w") as file:
            file.write(legacy, "测试/中文/PingFang.ttc")

    def command(self, *arguments):
        return subprocess.Popen(
            [sys.executable, ENGINE, "--template", self.template, *arguments],
            env={**os.environ, "CONVERTER_EVENTS": "1"},
            stdout=subprocess.PIPE,
            text=True,
        )

    def run_engine(self, *arguments):
        process = self.command(*arguments)
        output, _ = process.communicate(timeout=120)
        events = {}
        for line in output.splitlines():
            for key, value in json.loads(line).items():
                events.setdefault(key, []).append(value)
        return process.returncode, events

    def test_convert_and_preview(self):
        output = self.root / "convert"
        code, events = self.run_engine("--output", output, self.pack)
        self.assertEqual(code, 0, events)
        self.assertEqual(events["progress"], sorted(events["progress"]))
        self.assertEqual(events["progress"][-1], 1)
        result = Path(events["saved"][0])
        self.assertEqual(result, output / "测试字体")

        expected = {"Light": 300, "Regular": 500, "Default": 500, "Medium": 500, "Heavy": 700}
        with TTCollection(result / "LanguageSupport/PingFangUI.ttc", lazy=True) as faces:
            self.assertEqual(len(faces), 232)
            for face in faces.fonts[:9]:
                weight = face["name"].getDebugName(6).rsplit("-")[-1]
                if weight in expected:
                    self.assertEqual(self.height(face, "中"), expected[weight], weight)
                    self.assertEqual(self.height(face, "\u9fa5"), 100)

        for option, source in (("--preview", self.pack), ("--preview-result", result)):
            folder = self.root / option
            folder.mkdir()
            code, events = self.run_engine(option, folder, source)
            self.assertEqual(code, 0, events)
            files = events["weights"][0]
            self.assertEqual(len(files), 8)
            self.assertEqual(len(set(files.values())), 3)
            with TTFont(files["semibold"]) as face:
                self.assertEqual(self.height(face, "中"), 700)

    def test_cancel_removes_partial_files(self):
        output = self.root / "cancel"
        process = self.command("--output", output, self.pack)
        for line in process.stdout:
            if "识别出" in json.loads(line).get("log", ""):
                break
        time.sleep(0.3)
        process.send_signal(signal.SIGTERM)
        process.communicate(timeout=30)
        self.assertEqual(process.returncode, 130)
        self.assertEqual(list(output.iterdir()), [])

    def test_damaged_font_is_explained(self):
        broken = self.root / "broken" / "PingFang.ttc"
        broken.parent.mkdir()
        broken.write_bytes(b"not a font")
        code, events = self.run_engine("--output", self.root / "damaged", broken)
        self.assertEqual(code, 1)
        self.assertIn("已损坏", events["reason"][0])
        code, events = self.run_engine("--template", broken, "--output", self.root, self.pack)
        self.assertEqual((code, events["failed"]), (1, ["中文模板"]))
        self.assertIn("已损坏", events["reason"][0])

    def test_check_template(self):
        code, events = self.run_engine("--check-template")
        self.assertEqual((code, events.get("failed")), (0, None))
        small = self.root / "small.ttc"
        fonts.template(small, fonts.CODES[:200], count=32)
        code, events = self.run_engine("--check-template", "--template", small)
        self.assertEqual(code, 1)
        self.assertIn("这个文件有 32 个", events["reason"][0])

    def test_failure_reports_reason(self):
        code, events = self.run_engine(
            "--mode", "english", "--output", self.root / "failure", self.pack
        )
        self.assertEqual(code, 1)
        self.assertEqual(events["failed"], ["测试字体"])
        self.assertIn("iOS14", events["reason"][0])
        self.assertIn("数英", events["reason"][0])

    @staticmethod
    def height(face, char):
        glyphs = face.getGlyphSet()
        pen = BoundsPen(glyphs)
        glyphs[face.getBestCmap()[ord(char)]].draw(pen)
        return pen.bounds[3]
