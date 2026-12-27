#!/bin/bash
# 在独立目录中生成应用，避免增量打包混入上次构建的字体或其他资源。
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build dist
stage="$(mktemp -d "$PWD/build/package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/永字.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources"
pyinstaller --clean --noconfirm --onedir --name FontEngine --distpath "$stage" \
    --collect-all fontTools --collect-all freetype \
    --exclude-module PIL --exclude-module tkinter engine.py
mv "$stage/FontEngine" "$resources/"
swift icon.swift
iconutil -c icns build/Font.iconset -o "$resources/Font.icns"
swiftc -O main.swift Specimen.swift Engine.swift -o "$app/Contents/MacOS/Converter"
cp Info.plist "$app/Contents/"
cp LICENSE "$resources/LICENSE.txt"
python notices.py "$resources/ThirdParty.txt"
if find "$app" -type f | grep -Eiq '\.(ttc|ttf|otf|woff2?|rar)$'; then
    echo '构建中发现字体或压缩包，请检查依赖。' >&2
    exit 1
fi
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
target="dist/永字.app"
if [[ -e "$target" ]]; then
    mv "$target" "$stage/previous.app"
fi
mv "$app" "$target"
