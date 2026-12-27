"""离线转换旧版中文集合及配套的 iOS 14 数英字体。"""

import argparse
import json
import os
import signal
import subprocess
import sys
import tempfile
import threading
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import freetype
from fontTools.pens.reverseContourPen import ReverseContourPen
from fontTools.pens.t2CharStringPen import T2CharStringPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTCollection, TTFont, TTLibError
from fontTools.ttLib.tables.DefaultTable import DefaultTable

from latin import DESTINATIONS, UTF8, convert_english, english_root, sources

DEFAULT_TEMPLATE = Path.home() / "Library/Application Support/local.fonts.Yongzi/PingFangUI.ttc"
WEIGHTS = ("ultralight", "thin", "light", "regular", "medium", "semibold", "bold", "heavy")
TABLES = ("CFF ", "head", "hmtx", "vmtx", "hhea", "vhea")
SAMPLE = "中华人民共和国上海银行字体转换测试"


# 图形界面设置此变量后，每行输出一个 JSON 事件。子进程会继承同一设置。
EVENTS = bool(os.environ.get("CONVERTER_EVENTS"))
CHILDREN = set()
CANCELLED = threading.Event()


def emit(**event):
    """向图形界面推送结构化事件，命令行下不输出。"""
    if EVENTS:
        print(json.dumps(event), flush=True)


def log(message):
    if EVENTS:
        emit(log=message)
    else:
        print(message, flush=True)


def explain(error):
    """字体库的解析错误是英文术语，换成能看懂的说明，原文留在日志里。"""
    if isinstance(error, (TTLibError, AssertionError, KeyError, IndexError, EOFError)):
        log(f"解析错误　{error!r}")
        return "字体文件已损坏，或不是受支持的格式"
    return str(error)


def cancel(*_):
    """结束字重子进程后退出，临时目录由上下文管理器清理。"""
    CANCELLED.set()
    for child in list(CHILDREN):
        child.terminate()
    raise SystemExit(130)


def spawn(command):
    if CANCELLED.is_set():
        raise ValueError("已取消")
    child = subprocess.Popen(command)
    CHILDREN.add(child)
    try:
        if CANCELLED.is_set():
            child.terminate()
        if child.wait():
            raise ValueError("转换字形时出错，详情见日志")
    finally:
        CHILDREN.discard(child)


def worker_count():
    """每个字重进程都会完整载入模板，按每 4 GB 内存一个进程控制并发。"""
    memory = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES")
    return max(1, min(6, os.cpu_count() or 1, memory // (4 << 30)))


def style(font):
    return font["name"].getDebugName(6).rsplit("-", 1)[-1].lower()


def select_faces(path):
    """仅用具备完整常用中文的 SC 子字体，按共享数据表去重。"""
    candidates = {}
    with TTCollection(path, lazy=True) as fonts:
        for index, font in enumerate(fonts):
            name = font["name"].getDebugName(6) or ""
            if not name.lstrip(".").startswith("PingFangSC-") or "glyf" not in font:
                continue
            weight = style(font)
            if weight not in WEIGHTS or weight in candidates:
                continue
            cmap = font.getBestCmap() or {}
            if len(cmap) >= 3000 and all(ord(char) in cmap for char in SAMPLE):
                key = tuple(
                    font.reader.tables[tag].offset
                    for tag in ("glyf", "loca", "hmtx", "cmap", "head")
                )
                candidates[weight] = (key, index)
    if not candidates:
        raise ValueError("未找到可用的旧版 TrueType PingFangSC 中文字体")
    unique = {}
    result = {}
    for position, weight in enumerate(WEIGHTS):
        nearest = min(candidates, key=lambda item: abs(WEIGHTS.index(item) - position))
        key, index = candidates[nearest]
        result[weight] = unique.setdefault(key, index)
    result["default"] = result["regular"]
    return result


def substitutes(target, mapping):
    """地区替代字形没有独立编码，保持它们与基础字形一致。"""
    layout = target["GSUB"].table
    encoded = set(target.getBestCmap().values())
    for record in layout.FeatureList.FeatureRecord:
        if record.FeatureTag != "locl":
            continue
        for index in record.Feature.LookupListIndex:
            for sub in layout.LookupList.Lookup[index].SubTable:
                for base, variant in getattr(sub, "ExtSubTable", sub).mapping.items():
                    if base in mapping and variant not in encoded:
                        mapping.setdefault(variant, mapping[base])


def outline(source, glyphs, name, top):
    """转换坐标系、方向和曲线。空轮廓或远离字框的损坏字形交给调用方回退。"""
    scale = 1000 / source["head"].unitsPerEm
    advance = round(source["hmtx"][name][0] * scale)
    private = top.FDArray[0].Private
    width = None if advance == private.defaultWidthX else advance - private.nominalWidthX
    pen = T2CharStringPen(width, None)
    # 复合字由 ReverseContourPen 转发，需在缩放前展开。
    from fontTools.pens.recordingPen import DecomposingRecordingPen

    recording = DecomposingRecordingPen(glyphs)
    glyphs[name].draw(recording)
    recording.replay(ReverseContourPen(TransformPen(pen, (scale, 0, 0, scale, 0, 0))))
    char = pen.getCharString(private, top.GlobalSubrs)
    bounds = char.calcBounds(None)
    if not bounds or max(map(abs, bounds)) > 3000:
        return None
    char.compile()
    return char, advance, tuple(round(value) for value in bounds)


def build_face(path, index, regular, output, template):
    """每个进程独占模板，避免并行修改共享 CFF 索引。"""
    source = TTFont(path, fontNumber=index)
    target = TTFont(template, fontNumber=0, recalcTimestamp=False, recalcBBoxes=False)
    top = target["CFF "].cff.topDictIndex[0]
    old = source.getBestCmap()
    new = target.getBestCmap()
    mapping = {}
    for code in sorted(new.keys() & old.keys()):
        if code not in (0, 127, 32, 160, 0x3000):
            mapping.setdefault(new[code], code)
    substitutes(target, mapping)
    glyphs = source.getGlyphSet()
    fallback = None
    cache = {}
    replaced = set()
    xmin, ymin, xmax, ymax = top.FontBBox
    vertical = target["vmtx"].metrics
    for name, code in mapping.items():
        if code not in cache:
            item = outline(source, glyphs, old[code], top)
            if not item and index != regular:
                if fallback is None:
                    fallback = TTFont(path, fontNumber=regular)
                    alt_glyphs = fallback.getGlyphSet()
                    alt_map = fallback.getBestCmap()
                if code in alt_map:
                    item = outline(fallback, alt_glyphs, alt_map[code], top)
                    if item:
                        replaced.add(code)
            cache[code] = item
        if not cache[code]:
            continue
        char, advance, (left, bottom, right, upper) = cache[code]
        top.CharStrings[name] = char
        target["hmtx"][name] = (advance, left)
        vertical[name] = (vertical[name][0], target["VORG"][name] - upper)
        xmin, ymin = min(xmin, left), min(ymin, bottom)
        xmax, ymax = max(xmax, right), max(ymax, upper)
    top.FontBBox = [xmin, ymin, xmax, ymax]
    head = target["head"]
    head.xMin, head.yMin, head.xMax, head.yMax = top.FontBBox
    for tag in ("hhea", "vhea"):
        target[tag].recalc(target)
    target.save(output)
    missing = len(new.keys() - old.keys()) + sum(item is None for item in cache.values())
    log(f"{style(source)} 完成，模板补字 {missing}，常规体补字 {len(replaced)}")


def assemble(weights, folder, result, template):
    """替换轮廓及度量，保持 232 个名称、地区、排版表和目录顺序。"""
    shared = {}
    for index in set(weights.values()):
        with TTFont(folder / f"{index}.otf", lazy=True) as single:
            shared[index] = {}
            for tag in TABLES:
                table = DefaultTable(tag)
                table.data = single.getTableData(tag)
                shared[index][tag] = table
    with TTCollection(template, lazy=True) as fonts:
        for font in fonts:
            index = weights[style(font)]
            del font.tables["name"]
            font.recalcTimestamp = False
            font.recalcBBoxes = False
            for tag, table in shared[index].items():
                font[tag] = table
        fonts.save(result)


def verify(path, weights, template):
    """核对名称、字重映射，并让 FreeType 逐个解析不同轮廓集。"""
    checked = {}
    with TTCollection(template, lazy=True) as reference, TTCollection(path, lazy=True) as fonts:
        for index, (original, font) in enumerate(zip(reference, fonts, strict=True)):
            if original.getTableData("name") != font.getTableData("name"):
                raise ValueError("集合名称校验失败")
            key = weights[style(original)]
            offset = font.reader.tables["CFF "].offset
            if key in checked:
                if checked[key] != offset:
                    raise ValueError("共享字重校验失败")
                continue
            checked[key] = offset
            face = freetype.Face(str(path), index)
            for gid in range(face.num_glyphs):
                face.load_glyph(gid, freetype.FT_LOAD_NO_SCALE)
            for char in SAMPLE:
                face.load_char(char, freetype.FT_LOAD_NO_SCALE)
                if not face.glyph.outline.n_points:
                    raise ValueError(f"字形为空 {char}")


def unpack(path, folder):
    """只将指定成员流式写入临时文件，忽略归档内其他路径。没有中文集合时返回 None。"""
    if path.is_dir():
        return None
    if path.suffix.lower() == ".ttc":
        return path
    listing = subprocess.check_output(["/usr/bin/tar", "-tf", path], text=True, env=UTF8)
    members = [
        line
        for line in listing.splitlines()
        if line.split("/")[-1].lower() == "pingfang.ttc" and "__MACOSX" not in line
    ]
    if not members:
        return None
    if len(members) > 1:
        raise ValueError("压缩包中有多个 PingFang.ttc，请解压后单独选择")
    source = folder / "source.ttc"
    with source.open("wb") as stream:
        subprocess.run(
            ["/usr/bin/tar", "-xOf", path, "--", members[0]], stdout=stream, check=True, env=UTF8
        )
    return source


def convert_chinese(source, folder, output, template, step):
    """逐字重转换，校验完毕后将中文集合放入待发布目录。"""
    weights = select_faces(source)
    jobs = sorted(set(weights.values()))
    log(f"识别出 {len(jobs)} 套独立轮廓，正在转换")

    def run(index):
        command = [sys.executable]
        if not getattr(sys, "frozen", False):
            command.append(__file__)
        spawn(
            [
                *command,
                "--template",
                str(template),
                "--face",
                str(source),
                str(index),
                str(weights["regular"]),
                str(folder / f"{index}.otf"),
            ]
        )

    with ThreadPoolExecutor(max_workers=worker_count()) as workers:
        tasks = [workers.submit(run, index) for index in jobs]
        for done, task in enumerate(as_completed(tasks), 1):
            task.result()
            step(0.85 * done / len(jobs))
    log("正在封装并检查所有字形")
    result = folder / "PingFangUI.ttc"
    assemble(weights, folder, result, template)
    step(0.92)
    verify(result, weights, template)
    final = output / "LanguageSupport"
    final.mkdir()
    result.rename(final / result.name)
    step(1)


def title(path):
    """用字体包自身的名称命名结果，跳过包内固定的目录层级。"""
    name = path.name if path.is_dir() else path.stem
    if name.lower() in ("pingfang", "ios14"):
        parent = path.parent
        while parent.name in ("LanguageSupport", "中文", "英文"):
            parent = parent.parent
        name = parent.name
    return name if name not in ("", ".", "..") else "PingFang"


def convert(path, destination, mode, template, step=lambda _: None):
    """中文和数英共用临时目录，全套通过后再发布，重名自动编号。"""
    with tempfile.TemporaryDirectory(dir=destination, prefix=".convert-") as temp:
        folder = Path(temp)
        ready = folder / "ready"
        ready.mkdir()
        source = unpack(path, folder) if mode != "english" else None
        share = 0.4 if source else 1
        count = 0
        if mode != "chinese":
            count = convert_english(path, folder, ready, log, lambda part: step(part * share))
            if not count:
                if mode == "english":
                    raise ValueError("没有找到 iOS14 目录下的配套数英字体，请选择原始压缩包")
                log("未找到 iOS 14 数英套件，仅处理中文")
        if source:
            start = share if count else 0
            convert_chinese(
                source, folder, ready, template, lambda part: step(start + part * (1 - start))
            )
        elif mode == "chinese" or not count:
            raise ValueError("没有找到旧版 PingFang.ttc")
        elif mode == "both":
            log("没有找到旧版 PingFang.ttc，仅处理数英")
        name = title(path)
        for number in range(1, 10000):
            output = destination / (name if number == 1 else f"{name} ({number})")
            try:
                output.mkdir()
            except FileExistsError:
                continue
            ready.replace(output)
            log(f"已保存　{output.name}")
            emit(saved=str(output), source=str(path))
            return
        raise ValueError("同名文件夹过多")


def export_faces(path, weights, folder):
    """将各字重拆成单字体文件供界面预览，数据表原样复制。"""
    files = {}
    for index in set(weights.values()):
        files[index] = folder / f"face-{index}.font"
        with TTFont(path, fontNumber=index, lazy=True, recalcTimestamp=False) as font:
            font.save(files[index], reorderTables=None)
    return {weight: str(files[weights[weight]]) for weight in WEIGHTS if weight in weights}


def preview(path, folder):
    """提取原字体，不做转换。"""
    source = unpack(path, folder)
    weights = export_faces(source, select_faces(source), folder) if source else {}
    english = sources(path, folder, only="SFUI.ttf").get("SFUI.ttf")
    if not weights and not english and not sources(path, folder):
        raise ValueError("没有找到旧版 PingFang.ttc 或 iOS14 数英字体")
    emit(weights=weights, english=str(english) if english else None)


def preview_result(path, folder):
    """从转换结果中为每个字重取一个简体条目。"""
    weights = {}
    chinese = path / "LanguageSupport/PingFangUI.ttc"
    if chinese.is_file():
        faces = {}
        with TTCollection(chinese, lazy=True) as fonts:
            for index, font in enumerate(fonts):
                faces.setdefault(style(font), (font.reader.tables["CFF "].offset, index))
        unique = {}
        for weight, (offset, index) in faces.items():
            weights[weight] = unique.setdefault(offset, index)
        weights = export_faces(chinese, weights, folder)
    english = path / "Core/SFUI.ttf"
    emit(weights=weights, english=str(english) if english.is_file() else None)


def discover(path):
    """跳过应用包和隐藏目录，避免把运行库中的 ZIP 当成用户字体。"""
    if not path.is_dir():
        yield path
        return
    for root, directories, files in path.walk():
        if root.name.lower() == "ios14":
            directories.clear()
            if any(file.name in DESTINATIONS for file in root.glob("*/*")):
                yield root
            continue
        directories[:] = sorted(
            name for name in directories if not name.startswith(".") and not name.endswith(".app")
        )
        # 多版本示例包同时带有旧版和新版集合，目录批量模式不递归处理成品。
        if "PingFangUI.ttc" in files:
            directories.clear()
            continue
        for name in sorted(files):
            if not name.startswith("."):
                yield root / name


def collect(inputs):
    """列出待转换的字体包。数英目录若已属于某个 PingFang.ttc，则不再单独列出。"""
    found = {}
    for path in inputs:
        for item in discover(path):
            if item.is_dir():
                found[item.resolve()] = None
                continue
            archive = item.suffix.lower() in (".rar", ".zip")
            if not (
                archive
                or item.name.lower() == "pingfang.ttc"
                or (item == path and item.suffix.lower() == ".ttc")
            ):
                continue
            if item != path and archive:
                listing = subprocess.run(
                    ["/usr/bin/tar", "-tf", item],
                    capture_output=True,
                    check=False,
                    text=True,
                    errors="replace",
                    env=UTF8,
                )
                if "PingFangUI.ttc" in listing.stdout and "/iOS14/" not in listing.stdout:
                    log(f"跳过已有新版集合的压缩包　{item.name}")
                    continue
            found[item.resolve()] = None
    covered = {english_root(path) for path in found if path.suffix.lower() == ".ttc"}
    return [path for path in found if path not in covered]


def validate_template(path):
    """只支持共享同一套 CFF 轮廓和字符映射的模板，避免把不同编号的表拼接。"""
    if not path.is_file():
        raise ValueError("请选择自备的 PingFangUI.ttc 中文模板")
    with TTCollection(path, lazy=True) as fonts:
        if len(fonts) != 232:
            raise ValueError(f"中文模板需要包含 232 个字体条目，这个文件有 {len(fonts)} 个")
        first = fonts[0]
        required = {*TABLES, "VORG", "GSUB", "cmap"}
        if not required.issubset(first.keys()) or first["head"].unitsPerEm != 1000:
            raise ValueError("请选择 1000 UPM 的 CFF 中文模板，暂不支持 TrueType 模板")
        top = first["CFF "].cff.topDictIndex[0]
        if len(getattr(top, "FDArray", [])) != 1:
            raise ValueError("中文模板需要单一 CFF 字体字典")
        for font in fonts:
            if style(font) not in (*WEIGHTS, "default"):
                raise ValueError("模板包含未支持的字重")
            if any(
                font.reader.tables[tag].offset != first.reader.tables[tag].offset
                for tag in ("CFF ", "cmap")
            ):
                raise ValueError("请选择所有字重共用同一套轮廓和字符映射的模板")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--face", nargs=4, help=argparse.SUPPRESS)
    parser.add_argument("--output", type=Path)
    parser.add_argument(
        "--template", type=Path, default=DEFAULT_TEMPLATE, help="自备的 CFF PingFangUI.ttc"
    )
    parser.add_argument("--mode", choices=("both", "chinese", "english"), default="both")
    parser.add_argument("--check-template", action="store_true", help="只检查中文模板是否可用")
    parser.add_argument("--preview", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("--preview-result", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("inputs", nargs="*", type=Path)
    args = parser.parse_args()
    if args.face:
        source, index, regular, output = args.face
        build_face(source, int(index), int(regular), output, args.template)
        return 0
    if args.preview or args.preview_result:
        return run_preview(args)
    if args.check_template:
        try:
            validate_template(args.template)
        except Exception as error:  # noqa: BLE001  将不同的字体解析错误统一报告给界面。
            reason = explain(error)
            log(f"模板不能使用　{reason}")
            emit(failed="中文模板", reason=reason)
            return 1
        log("模板可以使用")
        return 0
    if not args.output or not args.inputs:
        parser.error("请指定 --output 和至少一个输入")
    signal.signal(signal.SIGTERM, cancel)
    if args.mode != "english":
        try:
            validate_template(args.template)
        except Exception as error:  # noqa: BLE001  将不同的字体解析错误统一报告给界面。
            reason = explain(error)
            log(f"模板检查失败　{reason}")
            emit(failed="中文模板", reason=reason)
            return 1
    packs = collect(args.inputs)
    if not packs:
        log("没有找到 RAR、ZIP、旧版 PingFang.ttc 或 iOS14 数英目录")
        return 1
    args.output.mkdir(parents=True, exist_ok=True)
    failed = 0
    for number, path in enumerate(packs):
        log(f"[{number + 1}/{len(packs)}] {title(path)}")

        def step(part, number=number):
            emit(progress=(number + part) / len(packs))

        try:
            convert(path, args.output, args.mode, args.template, step)
        except Exception as error:  # noqa: BLE001  单个损坏字体不应终止整批任务。
            failed += 1
            reason = explain(error)
            log(f"失败　{title(path)}　{reason}")
            emit(failed=title(path), reason=reason)
        step(1)
    log(f"成功 {len(packs) - failed} 套，失败 {failed} 套")
    return int(bool(failed))


def run_preview(args):
    """界面先取得字体包列表和第一套预览，切换时再单独请求其他套。"""
    try:
        if args.preview_result:
            preview_result(args.inputs[0], args.preview_result)
            return 0
        packs = collect(args.inputs)
        emit(packs=[{"name": title(path), "path": str(path)} for path in packs])
        if not packs:
            raise ValueError("没有找到 RAR、ZIP、旧版 PingFang.ttc 或 iOS14 数英目录")
        preview(packs[0], args.preview)
    except Exception as error:  # noqa: BLE001  预览失败的原因交给界面显示。
        emit(failed="预览", reason=explain(error))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
