"""按 iOS 27 的样式顺序整理旧版 SFUI，仅使用输入文件本身的数据。"""

from struct import pack, pack_into, unpack_from

from fontTools.otlLib.builder import buildStatTable
from fontTools.ttLib import TTCollection, TTFont, newTable
from fontTools.ttLib.tables import otTables
from fontTools.varLib import builder

WEIGHTS = ("Ultralight", "Thin", "Light", "Regular", "Medium", "Semibold", "Bold", "Heavy", "Black")
SOFT_NAMES = [
    f".SFUISoft-{weight}{grade}"
    for weight in WEIGHTS
    for grade in (("",) if weight == "Black" else ("", "G1", "G2", "G3", "G4"))
]


def reorder_soft(source, result):
    """只调整完整的 41 款 TTC v1 索引，不重编码共享的字体表。"""
    data = bytearray(source.read_bytes())
    if data[:12] != pack(">4sII", b"ttcf", 0x00010000, len(SOFT_NAMES)):
        return False
    with TTCollection(source, lazy=True) as collection:
        names = [face["name"].getDebugName(6) for face in collection]
    if set(names) != set(SOFT_NAMES) or names == SOFT_NAMES:
        return False
    offsets = unpack_from(">41I", data, 12)
    by_name = dict(zip(names, offsets, strict=True))
    pack_into(">41I", data, 12, *(by_name[name] for name in SOFT_NAMES))
    result.write_bytes(data)
    with TTCollection(result, lazy=True) as collection:
        if [face["name"].getDebugName(6) for face in collection] != SOFT_NAMES:
            raise ValueError("圆体字重顺序校验失败")
    return True


def add_constant_variations(font, tags):
    """原包只有一套轮廓。每个字形都无轮廓增量，所有轴上的字宽保持原值。"""
    glyphs = font.getGlyphOrder()
    font["gvar"] = newTable("gvar")
    font["gvar"].variations = {name: [] for name in glyphs}
    font["avar"] = newTable("avar")
    font["avar"].segments = {tag: {-1: -1, 0: 0, 1: 1} for tag in tags}

    # 不定义任何变化区域。隐式映射按字形编号索引，每个条目均为空增量。
    regions = builder.buildVarRegionList([], tags)
    widths = builder.buildVarData([], [[] for _ in glyphs])
    table = otTables.HVAR()
    table.Version = 0x00010000
    table.VarStore = builder.buildVarStore(regions, [widths])
    table.AdvWidthMap = table.LsbMap = table.RsbMap = None
    font["HVAR"] = newTable("HVAR")
    font["HVAR"].table = table


def adapt_sfui(source, result):
    """处理旧版仅有 fvar 的 TrueType 数英字体。已有变化数据或静态字体原样保留。"""
    with TTFont(source, lazy=True, recalcTimestamp=False, recalcBBoxes=False) as font:
        if "glyf" not in font or "fvar" not in font:
            return False
        if any(tag in font for tag in ("gvar", "avar", "HVAR", "MVAR", "cvar", "DSIG")):
            return False
        axes = font["fvar"].axes
        tags = [axis.axisTag for axis in axes]
        if "wght" not in tags:
            return False

        # 先列出默认等级的各宽度，再列出 G1–G4。斜体 YAXS 随字重变化，
        # 不能据此过滤 Medium、Semibold 和 Bold。
        defaults = {axis.axisTag: axis.defaultValue for axis in axes}

        def style_order(item):
            width = item.coordinates.get("wdth")
            grade = item.coordinates.get("GRAD")
            return (
                grade != defaults.get("GRAD"),
                width != defaults.get("wdth"),
                width,
                item.coordinates["wght"],
                grade,
            )

        instances = font["fvar"].instances
        instances.sort(key=style_order)
        primary = [item for item in instances if not any(style_order(item)[:2])]
        if "STAT" not in font:
            styles = [{"tag": axis.axisTag, "name": axis.axisNameID} for axis in axes]
            styles[tags.index("wght")]["values"] = [
                {"value": item.coordinates["wght"], "name": item.subfamilyNameID}
                for item in primary
            ]
            buildStatTable(font, styles, elidedFallbackName=2)
        add_constant_variations(font, tags)
        font.save(result)

        with TTFont(result, lazy=True) as output:
            for tag in ("glyf", "loca", "cmap", "hmtx", "maxp"):
                if output.reader[tag] != font.reader[tag]:
                    raise ValueError(f"数英原始数据发生变化（{tag}）")
            if len(output["gvar"].variations) != font["maxp"].numGlyphs:
                raise ValueError("数英字形数量不一致")
    return True
