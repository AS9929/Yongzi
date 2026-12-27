"""从构建环境生成随应用提供的第三方许可，避免版本和安装位置写死。"""

import sys
import sysconfig
from importlib.metadata import distribution
from pathlib import Path


def generate(destination):
    """将依赖的许可原文写到应用资源内，缺失时中止构建。"""
    sections = [
        "第三方软件声明",
        "以下许可仅适用于所列组件。源字体、模板和输出字体的权利归各自权利人。",
        (
            "Portions of this software are copyright © 2023 The FreeType Project "
            "(www.freetype.org). All rights reserved."
        ),
        (Path(__file__).parent / "licenses/FTL.txt").read_text(),
        f"Python {sys.version.split()[0]}",
        (Path(sysconfig.get_path("stdlib")) / "LICENSE.txt").read_text(),
    ]
    for name, filename in (
        ("fonttools", "LICENSE"),
        ("freetype-py", "LICENSE.txt"),
        ("pyinstaller", "COPYING.txt"),
    ):
        package = distribution(name)
        license_path = next(item for item in package.files if item.name == filename)
        sections.extend(
            [f"{name} {package.version}", package.locate_file(license_path).read_text()]
        )
    destination.write_text("\n\n".join(sections), encoding="utf-8")


if __name__ == "__main__":
    generate(Path(sys.argv[1]))
