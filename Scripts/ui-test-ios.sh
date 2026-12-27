#!/bin/bash
# 在已经启动的 iOS 模拟器里实际点一遍选取文件、转换的流程。
# 用法：bash Scripts/ui-test-ios.sh <模拟器的设备标识>，标识用 xcrun simctl list devices 查看。
# 模拟器的系统语言要是英文，测试按英文的按钮名称操作系统的文件选取器。
set -euo pipefail
cd "$(dirname "$0")/.."
device="${1:?请给出模拟器的设备标识}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
.venv/bin/python -W ignore iOS/checks/fixtures.py "$work"

# 「我的 iPhone」在模拟器里对应的目录。
storage="$(ls -d "$HOME/Library/Developer/CoreSimulator/Devices/$device/data/Containers/Shared/AppGroup"/*/"File Provider Storage" | head -1)"
rm -rf "$storage/演示包.zip" "$storage/字体包" "$storage/解压的包"
mkdir "$storage/字体包"
cp "$work/演示包.zip" "$storage/演示包.zip"
cp "$work/演示包.zip" "$storage/字体包/演示包.zip"
cp -R "$work/演示包" "$storage/解压的包"

xcodebuild test -project iOS/Yongzi-iOS.xcodeproj -scheme Yongzi-iOSUITests \
    -destination "platform=iOS Simulator,id=$device" -derivedDataPath build/DerivedData-iOS-UITests \
    -parallel-testing-enabled NO 2>&1 | grep -E "error:|Test Case.*(passed|failed)|\*\* TEST"
