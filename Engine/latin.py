"""将旧包的数英轮廓移入本机 iOS 27 模拟器的字体，保留新系统的映射和排版表。"""

import json
import logging
import os
import shutil
import subprocess
from contextlib import ExitStack
from pathlib import Path

import freetype
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.reverseContourPen import ReverseContourPen
from fontTools.pens.t2CharStringPen import T2CharStringPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTCollection, TTFont

# 已核对过的 14 → 27 文件。只允许明确列出的文件名，避免归档路径决定输出位置。
FAMILIES = {
    "Core": (
        "SFUI.ttf",
        "SFUIItalic.ttf",
        "Avenir.ttc",
        "Helvetica.ttc",
        "HelveticaNeue.ttc",
        "HelveticaNeueExtras.ttc",
        "PhonepadTwo.ttf",
        "AppleSymbols.ttf",
    ),
    "CoreUI": (
        "SFUISoft.ttc",
        "Keycaps.ttc",
        "KeycapsPad.ttc",
        "PhoneKeyCaps.ttf",
        "TrebuchetMS.ttf",
        "TrebuchetMSBold.ttf",
        "TrebuchetMSItalic.ttf",
        "TrebuchetMSBoldItalic.ttf",
    ),
    "WebFonts": (
        "Arial.ttf",
        "ArialBold.ttf",
        "ArialItalic.ttf",
        "ArialBoldItalic.ttf",
        "ArialRoundedMTBold.ttf",
        "Verdana.ttf",
        "VerdanaBold.ttf",
        "VerdanaItalic.ttf",
        "VerdanaBoldItalic.ttf",
    ),
}
DESTINATIONS = {name: Path(folder) / name for folder, names in FAMILIES.items() for name in names}
# 从访达启动时没有语言环境，bsdtar 会转义中文路径，导致无法按名称提取。
UTF8 = {**os.environ, "LC_ALL": "en_US.UTF-8"}
# 只替换拉丁文字、数字和日常标点。保留新系统图标、控制符和其他文字。
LATIN = set(range(33, 127)) | set(range(0xA1, 0x250)) | set(map(ord, "‘’“”–—…•€"))


def runtime_roots():
    """向 Xcode 查询运行时位置。新版 Xcode 的挂载点不固定，旧路径仅作后备。"""
    try:
        listing = subprocess.run(
            ["/usr/bin/xcrun", "simctl", "list", "runtimes", "--json"],
            capture_output=True,
            check=True,
            timeout=60,
        )
        runtimes = json.loads(listing.stdout)["runtimes"]
    except (OSError, subprocess.SubprocessError, ValueError, KeyError):
        runtimes = []
    found = [
        (runtime["version"], Path(runtime["runtimeRoot"]))
        for runtime in runtimes
        if runtime.get("version", "").split(".")[0] == "27"
        and "iOS" in runtime.get("identifier", "")
        and runtime.get("runtimeRoot")
    ]
    volumes = Path("/Library/Developer/CoreSimulator/Volumes")
    pattern = "iOS_*/Library/Developer/CoreSimulator/Profiles/Runtimes/iOS 27*.simruntime"
    for runtime in volumes.glob(pattern):
        version = runtime.stem.removeprefix("iOS ")
        found.append((version, runtime / "Contents/Resources/RuntimeRoot"))
    return [root for _, root in sorted(found)]


def runtime_fonts():
    """优先用本机 27.0，若未安装则选其他已挂载的 27.x。"""
    for root in runtime_roots():
        folder = root / "System/Library/Fonts"
        if (folder / "Core/SFUI.ttf").is_file():
            return folder
    raise FileNotFoundError("未找到 iOS 27 模拟器，请在 Xcode 中安装，或选择仅中文")


def english_root(path):
    """返回与 PingFang.ttc 同属一套的数英目录。"""
    for parent in list(path.parents)[:3]:
        root = parent / "英文/iOS14"
        if root.is_dir():
            return root
    return None


def sources(path, folder, only=None):
    """从指定压缩包或解压目录中定位 iOS 14 数英套件，不混用其他版本。"""
    wanted = {only} if only else DESTINATIONS.keys()
    if path.is_dir() or path.suffix.lower() == ".ttc":
        root = path if path.is_dir() else english_root(path)
        return {file.name: file for file in root.glob("*/*") if file.name in wanted} if root else {}
    listing = subprocess.check_output(["/usr/bin/tar", "-tf", path], text=True, env=UTF8)
    files = {}
    for member in listing.splitlines():
        parts = Path(member).parts
        if len(parts) < 3 or "__MACOSX" in parts or parts[-3].lower() != "ios14":
            continue
        name = parts[-1]
        if name not in wanted:
            continue
        if name in files:
            raise ValueError(f"包中存在多个 iOS 14 的 {name}，请按套解压后选择")
        file = folder / name
        with file.open("wb") as stream:
            subprocess.run(
                ["/usr/bin/tar", "-xOf", path, "--", member], stdout=stream, check=True, env=UTF8
            )
        files[name] = file
    return files


def freeze_metrics(font):
    """为静态轮廓寻找不改变字宽的 HVAR 项，不改动其他字形共用的数据。"""
    if "HVAR" not in font:
        return None
    table = font["HVAR"].table
    for outer, data in enumerate(table.VarStore.VarData):
        for inner, row in enumerate(data.Item):
            if not any(row):
                return outer << 16 | inner
    raise ValueError("当前系统字体没有可用的静态字宽映射")


def transplant(source, target):
    """按 Unicode 移植单个字体，先展开复合字，避免引用旧字形编号。"""
    if source["head"].unitsPerEm != target["head"].unitsPerEm:
        raise ValueError("数英字体的单位与系统模板不匹配")
    old = source.getBestCmap()
    new = target.getBestCmap()
    glyphs = source.getGlyphSet()
    names = set(target.getGlyphOrder())
    static_width = freeze_metrics(target)
    top = target["CFF "].cff.topDictIndex[0] if "CFF " in target else None
    digit_width = max(source["hmtx"][old[code]][0] for code in range(48, 58) if code in old)
    count = 0
    for code in sorted(old.keys() & new.keys() & LATIN):
        original = old[code]
        pen = DecomposingRecordingPen(glyphs)
        glyphs[original].draw(pen)
        if not pen.value:
            continue
        advance, bearing = source["hmtx"][original]
        name = new[code]
        variants = [name]
        if 48 <= code <= 57:
            variants.extend([name + ".tnum", name + ".1.tnum", name + ".1"])
        for variant in variants:
            if variant not in names:
                continue
            width = digit_width if variant.endswith(".tnum") else advance
            shift = (width - advance) // 2
            if top is None:
                writer = TTGlyphPen(None)
            else:
                private = top.Private
                delta = None if width == private.defaultWidthX else width - private.nominalWidthX
                writer = T2CharStringPen(delta, None)
            sink = ReverseContourPen(writer) if top else writer
            pen.replay(TransformPen(sink, (1, 0, 0, 1, shift, 0)))
            if top is None:
                glyph = writer.glyph()
                glyph.recalcBounds(target["glyf"])
                target["glyf"][variant] = glyph
                bearing = glyph.xMin - shift
            else:
                top.CharStrings[variant] = writer.getCharString(private, top.GlobalSubrs)
            target["hmtx"][variant] = width, bearing + shift
            # 新轮廓控制点与 SF 原版不同，原版形变数据不可用于新轮廓。
            if "gvar" in target:
                target["gvar"].variations[variant] = []
            if static_width is not None:
                target["HVAR"].table.AdvWidthMap.mapping[variant] = static_width
            count += 1
    if not count:
        raise ValueError("源文件没有可用的英文或数字字形")
    if "DSIG" in target:
        del target["DSIG"]
    target.recalcTimestamp = False


def open_faces(path, stack):
    """统一读取 TTF 与 TTC，文件句柄由本次转换的上下文关闭。"""
    if path.suffix == ".ttc":
        collection = stack.enter_context(TTCollection(path))
        return collection, collection.fonts
    font = stack.enter_context(TTFont(path))
    return font, [font]


def convert_file(source, template, result):
    """按 PostScript 名称而非下标匹配，回读并检查每个子字体。"""
    with ExitStack() as stack:
        _, original = open_faces(source, stack)
        output, targets = open_faces(template, stack)
        by_name = {face["name"].getDebugName(6): face for face in original}
        expected = []
        for target in targets:
            name = target["name"].getDebugName(6)
            transplant(by_name[name], target)
            expected.append((name, target["maxp"].numGlyphs))
        output.save(result)
    with ExitStack() as stack:
        _, faces = open_faces(result, stack)
        for index, (target, spec) in enumerate(zip(faces, expected, strict=True)):
            face = freetype.Face(str(result), index)
            if (target["name"].getDebugName(6), face.num_glyphs) != spec:
                raise ValueError(f"{source.name} 的名称或字形数量不符")
            for gid in range(face.num_glyphs):
                face.load_glyph(gid, freetype.FT_LOAD_NO_SCALE)
            for char in "AaZz0123456789":
                if face.get_char_index(ord(char)):
                    face.load_char(char, freetype.FT_LOAD_NO_SCALE)
                    if not face.glyph.outline.n_points:
                        raise ValueError(f"{source.name} 的 {char} 为空")


def add_compatibility_paths(output):
    """按用户提供的跨版本包补齐旧路径，同名字体保持逐字节相同。"""
    copies = {
        "CoreUI": ("SFUI.ttf", "SFUIItalic.ttf"),
        "CoreAddition": (
            *FAMILIES["WebFonts"],
            "Keycaps.ttc",
            "KeycapsPad.ttc",
            "PhoneKeyCaps.ttf",
        ),
    }
    for directory, filenames in copies.items():
        for name in filenames:
            source = output / DESTINATIONS[name]
            if source.is_file():
                destination = output / directory / name
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, destination)


def convert_english(path, folder, output, log, step):
    """输出到临时目录，调用者在整套转换成功后发布。"""
    files = sources(path, folder)
    if not files:
        return 0
    # 旧包存在大量填充字节和旧时间戳告警，异常仍通过逐文件回读检查报告。
    logging.getLogger("fontTools").setLevel(logging.ERROR)
    templates = runtime_fonts()
    log(f"读取 iOS 27 模拟器模板，转换 {len(files)} 个数英文件")
    for done, name in enumerate(sorted(files)):
        step(done / len(files))
        relative = DESTINATIONS[name]
        result = output / relative
        result.parent.mkdir(parents=True, exist_ok=True)
        try:
            convert_file(files[name], templates / relative, result)
        except Exception as error:
            raise ValueError(f"转换 {name} 失败，{error}") from error
    add_compatibility_paths(output)
    step(1)
    log(f"数英完成，已校验 {len(files)} 个文件")
    return len(files)
