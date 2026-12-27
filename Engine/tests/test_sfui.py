"""合成数英字体，验证原包缺字、轴坐标和圆体条目均保留。"""

import tempfile
import unittest
from pathlib import Path

from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTCollection, TTFont

import fonts
from sfui import SOFT_NAMES, adapt_sfui, reorder_soft


def sample(name, code):
    """每个子字体只有一个字符，便于检测跨字重补字。"""
    builder, names = fonts.start([code], truetype=True)
    pen = TTGlyphPen(None)
    fonts.box(pen, 400, clockwise=True)
    builder.setupGlyf(dict.fromkeys(names, pen.glyph()))
    fonts.finish(builder, names, name)
    return builder


class StyleTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def test_weight_order_and_original_tables(self):
        source = self.root / "SFUI.ttf"
        result = self.root / "converted.ttf"
        builder = sample(".SFUI-Regular", ord("A"))
        builder.setupFvar(
            [("wdth", 50, 100, 120, "Width"), ("wght", 1, 400, 1000, "Weight")],
            [
                {"location": {"wdth": 50, "wght": 400}, "stylename": "Compressed"},
                {"location": {"wdth": 100, "wght": 700}, "stylename": "Bold"},
                {"location": {"wdth": 100, "wght": 400}, "stylename": "Regular"},
            ],
        )
        builder.save(source)
        self.assertTrue(adapt_sfui(source, result))
        with TTFont(source) as old, TTFont(result) as new:
            for tag in ("glyf", "loca", "hmtx", "cmap", "maxp"):
                self.assertEqual(old.reader[tag], new.reader[tag])
            self.assertEqual(set(new.getBestCmap()), {ord("A")})
            instances = new["fvar"].instances
            self.assertEqual(
                [new["name"].getDebugName(item.subfamilyNameID) for item in instances],
                ["Regular", "Bold", "Compressed"],
            )
            self.assertEqual(new["STAT"].table.AxisValueCount, 2)
            self.assertEqual(new["HVAR"].table.VarStore.VarData[0].ItemCount, 2)
            self.assertFalse(any(new["gvar"].variations.values()))
            self.assertEqual(new["avar"].segments["wght"][1], 1)
        self.assertFalse(adapt_sfui(result, self.root / "duplicate.ttf"))

    def test_soft_keeps_per_face_coverage(self):
        source = self.root / "SFUISoft.ttc"
        result = self.root / "ordered.ttc"
        collection = TTCollection()
        collection.fonts = [
            sample(name, 65 + index).font for index, name in enumerate(reversed(SOFT_NAMES))
        ]
        collection.save(source)
        self.assertTrue(reorder_soft(source, result))
        with TTCollection(result) as output:
            for index, face in enumerate(output):
                self.assertEqual(face["name"].getDebugName(6), SOFT_NAMES[index])
                self.assertEqual(set(face.getBestCmap()), {65 + len(SOFT_NAMES) - index - 1})
        self.assertFalse(reorder_soft(result, self.root / "duplicate.ttc"))
