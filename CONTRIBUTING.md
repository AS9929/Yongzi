# 参与永字

欢迎提 issue 和 pull request。

## 提问题之前

- 请不要上传字体文件，仓库和 issue 里都不放字体。
- 转换失败时，附上「窗口 › 转换日志」里的内容。日志里可能有本机的文件名和路径，粘贴前请检查。
- 请写明永字的版本、macOS 版本和 Mac 型号。目前只在 macOS 27 上实际测试过，旧系统上的问题尤其需要这些信息。

## 改代码

准备环境、构建和运行测试的步骤见 [README](README.md#从源码构建)。

提交之前请在仓库根目录运行这些检查，CI 会运行同样的检查。

```sh
.venv/bin/pip install ruff
.venv/bin/ruff check . && .venv/bin/ruff format --check .
swift format lint --strict Yongzi/*.swift Scripts/make-icon.swift iOS/App/*.swift iOS/UITests/*.swift iOS/Sources/*/*.swift
(cd Engine && ../.venv/bin/python -m unittest discover -s tests)
bash Scripts/check-ios-engine.sh
```

几点约定：

- 引擎的改动要有测试。测试用 `Engine/tests/fonts.py` 现场生成合成字体，不要往仓库里加真实字体。
- 转换规则有两份实现：`Engine/` 里的 Python 和 `iOS/Sources/YongziCore` 里的 Swift。改了一边，另一边要跟着改，`Scripts/check-ios-engine.sh` 会核对两边的结果。
- 界面的文字用用户能看懂的说法，错误要说清楚原因和下一步该做什么。
- 界面的改动请在 pull request 里附上浅色和深色的截图。
- 用户能感觉到的变化，记到 [CHANGELOG](CHANGELOG.md) 里。
