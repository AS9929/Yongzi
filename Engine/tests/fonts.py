"""生成符合转换器要求的合成字体，测试无需任何受版权保护的字体文件。"""

from fontTools.cffLib import FDArrayIndex, FDSelect, FontDict
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.t2CharStringPen import T2CharStringPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTCollection, TTFont, newTable

from engine import SAMPLE, WEIGHTS

# 转换器要求来源至少含 3000 个字符。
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


def template(path, codes=CODES, size=100, count=232):
    """CID 键控的 CFF 模板，所有条目共用轮廓和字符映射。"""
    builder, names = start(codes, truetype=False)
    pen = T2CharStringPen(1000, None)
    box(pen, size, clockwise=False)
    char = pen.getCharString()
    builder.setupCFF("Test", {}, dict.fromkeys(names, char), {})
    finish(builder, names, "Test-Regular")
    font = builder.font
    top = font["CFF "].cff.topDictIndex[0]
    entry = FontDict()
    entry.Private = top.Private
    top.FDArray = FDArrayIndex()
    top.FDArray.append(entry)
    top.FDSelect = FDSelect()
    top.FDSelect.format = 3
    top.FDSelect.gidArray = [0] * len(names)
    top.ROS = ("Adobe", "Identity", 0)
    top.CIDCount = len(names)
    top.FontBBox = [0, 0, 1000, 1000]
    top.CharStrings.fdArray = top.FDArray
    top.CharStrings.fdSelect = top.FDSelect
    del top.Private
    origin = font["VORG"] = newTable("VORG")
    origin.majorVersion, origin.minorVersion = 1, 0
    origin.defaultVertOriginY = 880
    origin.VOriginRecords = {}
    base, variant = names[1], names[2]
    addOpenTypeFeaturesFromString(font, f"feature locl {{ sub {base} by {variant}; }} locl;")
    single = path.with_suffix(".single")
    font.save(single)
    collection = TTCollection()
    styles = [*WEIGHTS, "default"]
    for index in range(count):
        face = TTFont(single, recalcTimestamp=False, recalcBBoxes=False)
        weight = styles[index % len(styles)].capitalize()
        face["name"].setName(f"Test{index}-{weight}", 6, 3, 1, 0x409)
        collection.fonts.append(face)
    collection.save(path)
    single.unlink()
