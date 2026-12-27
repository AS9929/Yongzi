"""按新版目录整理原包数英文件。保留字体内部的所有源数据。"""

import filecmp
import os
import shutil
import subprocess
from pathlib import Path

import freetype

from sfui import adapt_sfui, reorder_soft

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


def convert_file(source, result):
    """适配主字体和圆体，其他配套字体按字节保留。"""
    face = freetype.Face(str(source))
    for index in range(face.num_faces):
        if not freetype.Face(str(source), index).num_glyphs:
            raise ValueError(f"{source.name} 的第 {index + 1} 个字体为空")
    if source.name in ("SFUI.ttf", "SFUIItalic.ttf") and adapt_sfui(source, result):
        return "已重建样式表，原包无轮廓变化，各字重保持原字形"
    if source.name == "SFUISoft.ttc" and reorder_soft(source, result):
        return "已按 iOS 27 字重顺序重排圆体集合"
    shutil.copyfile(source, result)
    if not filecmp.cmp(source, result, shallow=False):
        raise ValueError(f"{source.name} 与原始文件内容不一致")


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
    log(f"正在转换 {len(files)} 个数英文件")
    for done, name in enumerate(sorted(files)):
        step(done / len(files))
        relative = DESTINATIONS[name]
        result = output / relative
        result.parent.mkdir(parents=True, exist_ok=True)
        try:
            change = convert_file(files[name], result)
            if change:
                log(f"{name} {change}")
        except Exception as error:
            raise ValueError(f"转换 {name} 失败，{error}") from error
    add_compatibility_paths(output)
    step(1)
    log(f"数英完成，已校验 {len(files)} 个文件")
    return len(files)
