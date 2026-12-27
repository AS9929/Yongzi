"""生成一套合成的旧版字体包：中文集合、iOS 14 数英文件和几个应当被忽略的路径。

用法：fixtures.py <输出目录>。生成解压后的文件夹，以及同样内容的 ZIP 和 RAR。
"""

import shutil
import sys
from pathlib import Path

from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTCollection

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Engine"))
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Engine" / "tests"))
sys.path.insert(0, str(Path(__file__).resolve().parent))

import rar

import fonts
from sfui import SOFT_NAMES


def sample(name, code, size=400):
    builder, names = fonts.start([code], truetype=True)
    pen = TTGlyphPen(None)
    fonts.box(pen, size, clockwise=True)
    builder.setupGlyf(dict.fromkeys(names, pen.glyph()))
    fonts.finish(builder, names, name)
    return builder


def variable(path, name, italic):
    """只有 fvar、没有轮廓变化的旧版数英字体。样式故意打乱，带宽度和等级。"""
    builder = sample(name, ord("A"))
    axes = [
        ("wdth", 50, 100, 120, "Width"),
        ("wght", 1, 400, 1000, "Weight"),
        ("GRAD", 400, 400, 1000, "Grade"),
    ]
    if italic:
        axes.append(("YAXS", 400, 400, 1000, "YAxis"))
    styles = [
        ("Compressed", 50, 400, 400),
        ("Bold G2", 100, 700, 600),
        ("Bold", 100, 700, 400),
        ("Regular G1", 100, 400, 500),
        ("Regular", 100, 400, 400),
        ("Expanded Light", 120, 300, 400),
        ("Light", 100, 300, 400),
    ]
    instances = []
    for label, width, weight, grade in styles:
        location = {"wdth": width, "wght": weight, "GRAD": grade}
        if italic:
            location["YAXS"] = 400 + weight / 10
        instances.append({"location": location, "stylename": label})
    builder.setupFvar(axes, instances)
    builder.save(path)


def collection(path, names, first):
    result = TTCollection()
    result.fonts = [sample(name, first + index).font for index, name in enumerate(names)]
    result.save(path)


def main(output):
    root = output / "演示包"
    chinese = root / "中文"
    latin = root / "英文" / "iOS14"
    for folder in (chinese, latin / "Core", latin / "CoreUI", latin / "WebFonts"):
        folder.mkdir(parents=True)
    fonts.legacy(chinese / "PingFang.ttc", {"Light": 300, "Regular": 500, "Semibold": 700})
    variable(latin / "Core" / "SFUI.ttf", ".SFUI-Regular", italic=False)
    variable(latin / "Core" / "SFUIItalic.ttf", ".SFUI-RegularItalic", italic=True)
    collection(latin / "CoreUI" / "SFUISoft.ttc", list(reversed(SOFT_NAMES)), 65)
    collection(latin / "CoreUI" / "Keycaps.ttc", ["Keycaps-Regular", "Keycaps-Bold"], 48)
    sample("ArialMT", ord("a")).save(latin / "WebFonts" / "Arial.ttf")
    sample("PhonepadTwo", ord("1")).save(latin / "Core" / "PhonepadTwo.ttf")
    # 以下路径都不应该进入结果：其他系统版本、没列出的文件名和访达留下的目录。
    other = root / "英文" / "iOS13" / "Core"
    other.mkdir(parents=True)
    sample("Old", ord("z")).save(other / "SFUI.ttf")
    sample("Unlisted", ord("y")).save(latin / "Core" / "Unlisted.ttf")
    junk = root / "__MACOSX" / "中文"
    junk.mkdir(parents=True)
    (junk / "PingFang.ttc").write_bytes(b"junk")
    (root / "说明.txt").write_text("合成的测试字体包")

    shutil.make_archive(str(output / "演示包"), "zip", output, "演示包")
    rar.write(output / "演示包.rar", root)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
