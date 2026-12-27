"""离线转换旧版中文集合及配套的 iOS 14 数英字体。"""

import argparse
import json
import os
import signal
import subprocess
import sys
import tempfile
from pathlib import Path

from fontTools.ttLib import TTFont, TTLibError

from collection import WEIGHTS, convert_chinese, select_faces
from latin import DESTINATIONS, UTF8, convert_english, english_root, sources

# 图形界面设置此变量后，每行输出一个 JSON 事件。
EVENTS = bool(os.environ.get("CONVERTER_EVENTS"))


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
    """退出时由临时目录上下文清理未发布的文件。"""
    raise SystemExit(130)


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


def title(path):
    """用字体包自身的名称命名结果，跳过包内固定的目录层级。"""
    name = path.name if path.is_dir() else path.stem
    if name.lower() in ("pingfang", "ios14"):
        parent = path.parent
        while parent.name in ("LanguageSupport", "中文", "英文"):
            parent = parent.parent
        name = parent.name
    return name if name not in ("", ".", "..") else "PingFang"


def convert(path, destination, mode, step=lambda _: None):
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
            convert_chinese(source, ready, log, lambda part: step(start + part * (1 - start)))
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
        weights = export_faces(chinese, select_faces(chinese), folder)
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--mode", choices=("both", "chinese", "english"), default="both")
    parser.add_argument("--preview", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("--preview-result", type=Path, help=argparse.SUPPRESS)
    parser.add_argument("inputs", nargs="*", type=Path)
    args = parser.parse_args()
    if args.preview or args.preview_result:
        return run_preview(args)
    if not args.output or not args.inputs:
        parser.error("请指定 --output 和至少一个输入")
    signal.signal(signal.SIGTERM, cancel)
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
            convert(path, args.output, args.mode, step)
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
