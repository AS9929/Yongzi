#!/bin/bash
# iOS 版的 Swift 引擎和 Mac 版的 Python 引擎转换同一个合成字体包，结果必须逐字节一致。
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swift build -c release --package-path iOS
.venv/bin/python - "$work/PingFang.ttc" <<'PY'
import sys

sys.path.insert(0, "Engine/tests")
from fonts import legacy

legacy(sys.argv[1], {"Light": 300, "Regular": 500, "Semibold": 700})
PY
.venv/bin/python Engine/engine.py --mode chinese --output "$work/python" "$work/PingFang.ttc"
iOS/.build/release/yongzi-native "$work/PingFang.ttc" "$work/swift.ttc"
.venv/bin/python iOS/compare.py "$(find "$work/python" -name PingFangUI.ttc)" "$work/swift.ttc"
