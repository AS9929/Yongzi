#!/bin/bash
# iOS 版的 Swift 引擎和 Mac 版的 Python 引擎转换同一套合成字体包，结果必须一致。
# 字体包分别以 ZIP、RAR 和解压后的文件夹三种形式输入，三种转换模式各跑一遍。
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swift build -c release --package-path iOS
native=iOS/.build/release/yongzi-native
.venv/bin/python -W ignore iOS/checks/fixtures.py "$work/in"

for kind in zip rar; do
    for mode in both chinese english; do
        .venv/bin/python Engine/engine.py --mode "$mode" --output "$work/python-$kind-$mode" "$work/in/演示包.$kind" >/dev/null
        "$native" --mode "$mode" "$work/in/演示包.$kind" "$work/swift-$kind-$mode" >/dev/null
        echo "$kind $mode"
        .venv/bin/python -W ignore iOS/checks/compare.py "$work/python-$kind-$mode/演示包" "$work/swift-$kind-$mode/演示包"
    done
done

# 解压后的文件夹应当得到和压缩包相同的结果。
"$native" "$work/in/演示包" "$work/swift-folder" >/dev/null
diff -rq "$work/swift-folder/演示包" "$work/swift-zip-both/演示包"
echo "文件夹与压缩包的结果相同"

# 再转换一次，结果自动编号，原来的结果保持不变。
before="$(find "$work/swift-zip-both/演示包" -type f -exec shasum {} + | shasum)"
"$native" "$work/in/演示包.zip" "$work/swift-zip-both" >/dev/null
test -d "$work/swift-zip-both/演示包 (2)"
test "$before" = "$(find "$work/swift-zip-both/演示包" -type f -exec shasum {} + | shasum)"
echo "重名的结果自动编号，没有覆盖"

# iOS 版「关于」页显示的许可文件是仓库根目录那份的副本，两份必须相同。
cmp LICENSE iOS/App/LICENSE.txt
echo "iOS 版的许可文件与仓库一致"
