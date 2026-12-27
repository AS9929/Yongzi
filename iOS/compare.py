"""对比 Swift 引擎和 Python 引擎生成的 PingFangUI.ttc：条目数、每个条目的表和表内容都要逐字节一致。"""

import sys

from fontTools.ttLib import TTCollection


def main(expected_path, actual_path):
    problems = 0
    with (
        TTCollection(expected_path, lazy=True) as expected,
        TTCollection(actual_path, lazy=True) as actual,
    ):
        if len(expected) != len(actual):
            print(f"条目数不同：{len(expected)} 和 {len(actual)}")
            return 1
        same = {}
        for index, (a, b) in enumerate(zip(expected, actual, strict=True)):
            if sorted(a.reader.keys()) != sorted(b.reader.keys()):
                print(f"条目 {index} 的表不同")
                problems += 1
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
                    print(f"条目 {index} 的 {tag} 不同")
                    problems += 1
        # 共用关系也要相同，否则文件大小会不一样。
        for which in ("glyf", "name"):
            shared = [
                len({f.reader.tables[which].offset for f in fonts}) for fonts in (expected, actual)
            ]
            if shared[0] != shared[1]:
                print(f"{which} 的份数不同：{shared}")
                problems += 1
    print("一致" if not problems else f"{problems} 处不一致")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
