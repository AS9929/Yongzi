#!/bin/bash
# 由 Xcode 的「构建转换引擎」阶段调用，把 Python 引擎和许可文件放进应用的 Resources。
set -euo pipefail
resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
python="$SRCROOT/.venv/bin/python"
if [[ ! -x "$python" ]]; then
    echo "error: 没有找到 .venv，请先按 README 创建虚拟环境并安装 Engine/requirements.txt" >&2
    exit 1
fi
# 在独立目录中打包，避免混入上次构建的文件。
work="$DERIVED_FILE_DIR/engine"
rm -rf "$work" "$resources/FontEngine"
mkdir -p "$work" "$resources"
cd "$SRCROOT/Engine"
"$python" -m PyInstaller --clean --noconfirm --onedir --name FontEngine \
    --distpath "$work/dist" --workpath "$work/build" --specpath "$work" \
    --collect-all fontTools --collect-all freetype \
    --exclude-module PIL --exclude-module tkinter engine.py
mv "$work/dist/FontEngine" "$resources/FontEngine"
cp "$SRCROOT/LICENSE" "$resources/LICENSE.txt"
"$python" notices.py "$resources/ThirdParty.txt"
if find "$resources" -type f | grep -Eiq '\.(ttc|ttf|otf|woff2?|rar)$'; then
    echo "error: 构建中发现字体或压缩包，请检查依赖" >&2
    exit 1
fi
