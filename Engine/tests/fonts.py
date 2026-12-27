"""生成符合转换器要求的合成字体，测试无需任何受版权保护的字体文件。"""

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTCollection

SAMPLE = "中华人民共和国上海银行字体转换测试"

# 生成含中英文的可控字符集，用于比对每个字重。
CODES = sorted({*range(33, 127), *range(0x4E00, 0x4E00 + 3000), *map(ord, SAMPLE)})


def box(pen, size, clockwise):
    points = [(50, 0), (50, size), (50 + size, size), (50 + size, 0)]
    if not clockwise:
        points.reverse()
    pen.moveTo(points[0])
    for point in points[1:]:
        pen.lineTo(point)
    pen.closePath()


def start(codes, truetype):
    names = [".notdef", *(f"cid{index:05d}" for index in range(1, len(codes) + 1))]
    builder = FontBuilder(1000, isTTF=truetype)
    builder.setupGlyphOrder(names)
    builder.setupCharacterMap(dict(zip(codes, names[1:], strict=True)))
    return builder, names


def finish(builder, names, postscript):
    builder.setupHorizontalMetrics(dict.fromkeys(names, (1000, 50)))
    builder.setupHorizontalHeader(ascent=880, descent=-120)
    builder.setupVerticalMetrics(dict.fromkeys(names, (1000, 100)))
    builder.setupVerticalHeader(ascent=500, descent=-500)
    builder.setupNameTable({"familyName": "Test", "styleName": "Test", "psName": postscript})
    builder.setupOS2()
    builder.setupPost()


def legacy(path, sizes):
    """旧版 TrueType 集合。sizes 为字重到方块边长的映射。"""
    collection = TTCollection()
    for weight, size in sizes.items():
        builder, names = start(CODES, truetype=True)
        pen = TTGlyphPen(None)
        box(pen, size, clockwise=True)
        builder.setupGlyf(dict.fromkeys(names, pen.glyph()))
        finish(builder, names, f"PingFangSC-{weight}")
        collection.fonts.append(builder.font)
    collection.save(path)
