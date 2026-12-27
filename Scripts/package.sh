#!/bin/bash
# 用 Xcode 构建发布版，生成 dist/永字.app 和 dist/Yongzi.dmg。
set -euo pipefail
cd "$(dirname "$0")/.."
derived="$PWD/build/DerivedData"
xcodebuild -project Yongzi.xcodeproj -scheme Yongzi -configuration Release \
    -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$derived" -quiet build
app="$derived/Build/Products/Release/永字.app"
# 引擎里的动态库也要纳入签名。本地临时签名，不含开发者证书或 Apple 公证。
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
stage="$(mktemp -d "$PWD/build/dmg.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir -p dist
rm -rf "dist/永字.app" dist/Yongzi.dmg
ditto "$app" "dist/永字.app"
ditto "$app" "$stage/永字.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "永字" -srcfolder "$stage" -format UDZO dist/Yongzi.dmg
echo "dist/永字.app"
echo "dist/Yongzi.dmg"
