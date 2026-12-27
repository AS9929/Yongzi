"""按 UI 字体命名约定重建集合索引。所有字形、字符映射和宽度均来自当前源文件。"""

from copy import deepcopy

import freetype
from fontTools.ttLib import TTCollection, TTFont
from fontTools.ttLib.tables.DefaultTable import DefaultTable

REGIONS = ("SC", "TC", "HK", "MO")
STYLES = (
    "Regular",
    "Ultralight",
    "Thin",
    "Light",
    "Medium",
    "Semibold",
    "Bold",
    "Heavy",
    "Default",
)
WEIGHTS = ("ultralight", "thin", "light", "regular", "medium", "semibold", "bold", "heavy")
# 不同用途和地区可以指向同一个源子字体，但不在各子字体间拼接字符。
FAMILIES = (
    (".PingFang UI Text", 9),
    (".PingFang UI Display", 9),
    (".PingFang UI Watch Text", 9),
    (".PingFang UI Watch Display", 9),
    ("PingFang", 6),
    (".PingFang", 8),
    (".PingFang Watch", 8),
)
PROTECTED_TABLES = ("glyf", "loca", "cmap", "hmtx", "maxp")


def entries():
    """按 144 个 UI、24 个公开及 64 个内部条目的顺序生成名称。"""
    for family, count in FAMILIES:
        for region in REGIONS:
            for style in STYLES[:count]:
                yield family, region, style


def available(fonts):
    """按地区记录源子字体，优先使用公开名称，忽略说明页及空的字符表。"""
    result = {}
    valid = {}
    for index, font in enumerate(fonts):
        name = font["name"].getDebugName(6) or ""
        family, _, style = name.lstrip(".").partition("-")
        region = family.removeprefix("PingFang")
        if family != "PingFang" + region or region not in REGIONS or style.lower() not in WEIGHTS:
            continue
        if not all(tag in font for tag in PROTECTED_TABLES):
            continue
        offset = font.reader.tables["cmap"].offset
        if offset not in valid:
            valid[offset] = bool(font.getBestCmap())
        if not valid[offset]:
            continue
        choices = result.setdefault(region, {})
        if style.lower() not in choices or not name.startswith("."):
            choices[style.lower()] = index
    if not result:
        raise ValueError("未找到带字符映射的旧版 TrueType PingFang 子字体")
    return result


def resolve(available_faces, region, weight):
    """缺少目标条目时只建立整套别名，不改动任何源字重的内容。"""
    regions = (region, "TC", "HK", "SC", "MO") if region != "SC" else REGIONS
    choices = next(available_faces[key] for key in regions if key in available_faces)
    wanted = "regular" if weight == "default" else weight
    position = WEIGHTS.index(wanted)
    closest = min(
        choices, key=lambda item: (abs(WEIGHTS.index(item) - position), WEIGHTS.index(item))
    )
    return choices[closest]


def select_faces(path):
    """预览使用与成品相同的简体映射，共享同一组原始表的字重仅提取一次。"""
    with TTCollection(path, lazy=True) as fonts:
        choices = available(fonts)
        seen = {}
        result = {}
        for weight in WEIGHTS:
            index = resolve(choices, "SC", weight)
            key = tuple(fonts[index].reader.tables[tag].offset for tag in PROTECTED_TABLES)
            result[weight] = seen.setdefault(key, index)
        return result


def names_for(source, family, region, style):
    """仅重建身份记录。作者、版权、许可及版本说明沿用原字体。"""
    names = deepcopy(source["name"])
    identity = {1, 2, 3, 4, 6, 16, 17, 18, 21, 22, 25}
    names.names = [record for record in names.names if record.nameID not in identity]
    display = f"{family} {region}"
    postscript = f"{display.replace(' ', '')}-{style}"
    group = "TC" if region == "MO" else region
    typographic = f"{'.' if family.startswith('.') else ''}PingFang {group}"
    records = {
        1: display,
        2: style,
        3: postscript,
        4: f"{display} {style}",
        6: postscript,
        16: typographic,
        17: style,
    }
    for platform, encoding, language in ((0, 4, 0), (3, 1, 0x409)):
        for key, value in records.items():
            names.setName(value, key, platform, encoding, language)
    return names


def assemble(fonts, plan, result):
    """按原始表偏移复用数据，避免反复解析和重写轮廓、提示指令与排版表。"""
    output = TTCollection()
    tables = {}
    for (family, region, style), index in plan:
        source = fonts[index]
        target = TTFont(recalcTimestamp=False, recalcBBoxes=False)
        target.sfntVersion = source.sfntVersion
        for tag, entry in source.reader.tables.items():
            if tag in ("name", "DSIG"):
                continue
            key = tag, entry.offset
            if key not in tables:
                table = DefaultTable(tag)
                table.data = source.reader[tag]
                tables[key] = table
            target[tag] = tables[key]
        target["name"] = names_for(source, family, region, style)
        output.fonts.append(target)
    output.save(result)


def verify(source, plan, result):
    """逐条核对源表。即使源文件本身缺字也不会从其他字体填补。"""
    checked = set()
    with TTCollection(result, lazy=True) as faces:
        for position, (face, (entry, index)) in enumerate(zip(faces, plan, strict=True)):
            family, region, style = entry
            expected = f"{family.replace(' ', '')}{region}-{style}"
            if face["name"].getDebugName(6) != expected:
                raise ValueError(f"字体名称校验失败 {expected}")
            for tag in PROTECTED_TABLES:
                key = tag, source[index].reader.tables[tag].offset, face.reader.tables[tag].offset
                if key not in checked:
                    if source[index].reader[tag] != face.reader[tag]:
                        raise ValueError(f"{expected} 的 {tag} 与源文件不一致")
                    checked.add(key)
            reader = freetype.Face(str(result), position)
            if reader.num_glyphs != source[index]["maxp"].numGlyphs:
                raise ValueError(f"{expected} 字形数校验失败")


def convert_chinese(source, output, log, step):
    """在调用者的临时目录内生成并验证中文集合，不访问外部模板。"""
    with TTCollection(source, lazy=True) as fonts:
        choices = available(fonts)
        plan = [(entry, resolve(choices, entry[1], entry[2].lower())) for entry in entries()]
        log(f"识别出 {len({index for _, index in plan})} 个源条目，正在封装中文集合")
        step(0.1)
        final = output / "LanguageSupport"
        final.mkdir()
        result = final / "PingFangUI.ttc"
        assemble(fonts, plan, result)
        step(0.75)
        verify(fonts, plan, result)
        log(f"中文完成，已核对 {len(plan)} 个条目的原始字形和字符映射")
        step(1)
