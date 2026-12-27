"""对比 Swift 引擎和 Python 引擎的转换结果。

两个结果目录里的文件必须一一对应。内容逐字节相同就通过。不相同时，字体集合逐表比较，
单个字体文件让 fontTools 把两边都重新编译一遍再比较，排除同一内容的不同写法。
"""

import io
import sys
from pathlib import Path

from fontTools.ttLib import TTCollection, TTFont


def normalized(path):
    """读入所有表再重新保存，得到 fontTools 的规范写法。"""
    font = TTFont(path, recalcTimestamp=False, recalcBBoxes=False)
    for tag in font.keys():  # noqa: SIM118 逐表读入才会解析
        font[tag]
    stream = io.BytesIO()
    font.save(stream)
    stream.seek(0)
    result = TTFont(stream, lazy=True)
    return {tag: result.reader[tag] for tag in result.reader.keys()}  # noqa: SIM118 读取器不是字典


def same_collection(expected_path, actual_path):
    problems = []
    with (
        TTCollection(expected_path, lazy=True) as expected,
        TTCollection(actual_path, lazy=True) as actual,
    ):
        if len(expected) != len(actual):
            return [f"条目数不同：{len(expected)} 和 {len(actual)}"]
        same = {}
        for index, (a, b) in enumerate(zip(expected, actual, strict=True)):
            if sorted(a.reader.keys()) != sorted(b.reader.keys()):
                problems.append(f"条目 {index} 的表不同")
                continue
            for tag in a.reader.keys():  # noqa: SIM118 读取器不是字典
                key = tag, a.reader.tables[tag].offset, b.reader.tables[tag].offset
                if key not in same:
                    first, second = a.reader[tag], b.reader[tag]
                    if tag == "head":
                        # 集合里的 checkSumAdjustment 没有意义，规范要求忽略，两个引擎写的值不同。
                        first, second = first[:8] + first[12:], second[:8] + second[12:]
                    same[key] = first == second
                if not same[key]:
                    problems.append(f"条目 {index} 的 {tag} 不同")
        # 共用关系也要相同，否则文件大小会不一样。
        for which in ("glyf", "name"):
            shared = [
                len({f.reader.tables[which].offset for f in fonts}) for fonts in (expected, actual)
            ]
            if shared[0] != shared[1]:
                problems.append(f"{which} 的份数不同：{shared}")
    return problems


def same_font(expected_path, actual_path):
    first, second = normalized(expected_path), normalized(actual_path)
    if sorted(first) != sorted(second):
        return [f"表不同：{sorted(set(first) ^ set(second))}"]
    return [f"{tag} 不同" for tag in first if first[tag] != second[tag]]


def main(expected_root, actual_root):
    expected_root, actual_root = Path(expected_root), Path(actual_root)
    listing = [
        sorted(str(p.relative_to(root)) for p in root.rglob("*") if p.is_file())
        for root in (expected_root, actual_root)
    ]
    if listing[0] != listing[1]:
        print(f"文件不同：{sorted(set(listing[0]) ^ set(listing[1]))}")
        return 1
    failed = 0
    for name in listing[0]:
        a, b = expected_root / name, actual_root / name
        if a.read_bytes() == b.read_bytes():
            continue
        problems = same_collection(a, b) if name.endswith("PingFangUI.ttc") else same_font(a, b)
        for problem in problems[:5]:
            print(f"{name}：{problem}")
        failed += bool(problems)
    print(f"{len(listing[0])} 个文件一致" if not failed else f"{failed} 个文件不一致")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
