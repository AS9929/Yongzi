#!/bin/bash
# 构建 iOS 版，生成未签名的 dist/Yongzi-iOS.ipa。安装前需要自行签名。
set -euo pipefail
cd "$(dirname "$0")/.."
derived="$PWD/build/DerivedData-iOS"
xcodebuild -project iOS/Yongzi-iOS.xcodeproj -scheme Yongzi-iOS -configuration Release \
    -sdk iphoneos -destination "generic/platform=iOS" -derivedDataPath "$derived" \
    CODE_SIGNING_ALLOWED=NO -quiet build
stage="$(mktemp -d "$PWD/build/ipa.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir -p dist "$stage/Payload"
rm -f dist/Yongzi-iOS.ipa
ditto "$derived/Build/Products/Release-iphoneos/Yongzi.app" "$stage/Payload/Yongzi.app"
(cd "$stage" && zip -qry "$OLDPWD/dist/Yongzi-iOS.ipa" Payload)
echo "dist/Yongzi-iOS.ipa"
