# 永字 · Yongzi

[![CI](https://github.com/AS9929/Yongzi/actions/workflows/ci.yml/badge.svg)](https://github.com/AS9929/Yongzi/actions/workflows/ci.yml)

把旧版 iOS 字体包转换成 iOS 27 字体文件的 macOS 工具，全程在本机离线完成。拖入字体包，先看样张，再转换。原名「苹方字体转换器」，由 Max 开发。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/window-dark.png">
  <img src="docs/window-light.png" width="720" alt="转换进行到 65% 的永字窗口：样张左侧已填实，右侧还是描边">
</picture>

截图里的样张用系统自带的宋体演示，项目本身不包含任何字体。

## 下载

在 [Releases](https://github.com/AS9929/Yongzi/releases/latest) 下载 `Yongzi.dmg`，打开后把「永字」拖进「应用程序」。需要 Apple 芯片的 Mac，系统为 macOS 12 或更高版本。目前只在 macOS 27 上实际测试过。

应用使用本地临时签名，没有经过 Apple 公证，第一次打开会被系统拦下。到「系统设置 › 隐私与安全性」，在页面下方点「仍要打开」。

## 使用

1. 把旧版 RAR、ZIP、PingFang.ttc，或装着它们的文件夹拖进窗口。窗口用包里的字体显示样张，下面一排「永」是各个字重，点一下切换。一次拖入多套时，在左上角切换预览。
2. 选择「中文和数英」「仅中文」或「仅数英」。数英包括数字、英文字母和常用标点。第一次转换中文时，选择自备的中文模板。
3. 点「转换」。样张随进度从描边填成实心。中途可以取消，取消后不会留下未完成的文件。
4. 转换完成后，在右上角切换「原字体」和「转换结果」对比，或在访达中显示结果。

没有转换成功的字体包会连同原因列在窗口里，完整记录在「窗口 › 转换日志」。结果按字体包名称分目录保存，重名时自动编号。

## iOS 27 字体文件对照

在转换结果里找中文，看 `LanguageSupport/PingFangUI.ttc`。找日常界面里的英文字母和数字，看 `Core/SFUI.ttf`。以下路径都相对于单套字体的输出目录，实际生成的文件取决于转换模式和原包内容。

| 输出文件 | 主要用途 |
| --- | --- |
| `LanguageSupport/PingFangUI.ttc` | 中文字体集合，包含多个字重和地区条目 |
| `Core/SFUI.ttf` | 常规英文字母、数字和常用标点，包含等宽数字变体 |
| `Core/SFUIItalic.ttf` | 数英斜体 |
| `CoreUI/SFUISoft.ttc` | 部分数字、冒号等字形，具体使用场景取决于系统界面 |

**为什么有两份 SFUI？** 为兼容旧目录结构，永字会在 `CoreUI` 下生成 `SFUI.ttf` 和 `SFUIItalic.ttf` 的副本，内容与 `Core` 下的同名文件一致。

**锁屏大时钟也会变吗？** 目前没有验证。锁屏时钟可能使用独立的时间字体，永字目前不生成 `ADTTime.ttc`。模拟器中已验证常规数英和斜体的字形渲染，尚未验证真机系统替换效果。

## 需要准备

| 转换 | 字体包里要有 | 本机要有 |
| --- | --- | --- |
| 中文 | 包含 TrueType PingFangSC 的旧版 PingFang.ttc | 有权使用的 CFF 格式 PingFangUI.ttc 模板 |
| 数英 | `iOS14` 目录下的配套数英字体，压缩包或已解压的文件夹都可以 | 在 Xcode 中安装的 iOS 27 模拟器 |

选「中文和数英」时，包里只有其中一种，就只转换那一种。转换中文不需要 Xcode。转换数英需要能安装 iOS 27 模拟器的 Xcode，所以要用较新的系统。

### 中文模板

模板是一份 PingFangUI.ttc，永字把旧字体的轮廓写进它，名称和排版信息保持不变。它要满足这些条件：

- 232 个字体条目
- CFF 轮廓，1000 UPM，单一 CFF 字体字典
- 所有条目共用同一套轮廓和字符映射

选好模板后永字会立刻检查，不合要求会在窗口里说明原因。也可以在命令行检查。

```sh
.venv/bin/python Engine/engine.py --check-template --template ./PingFangUI.ttc
```

iOS 27 模拟器和 macOS 27 自带的 PingFangUI.ttc 只有 32 个条目，是另一种格式，不能当模板用。项目不提供模板，请使用你有权使用的文件。

## 限制

- 旧字体里没有的字，沿用模板的字形。
- 转换后的数英是固定轮廓，不再随字重和字号连续变化。用「原字体」和「转换结果」对比可以看到差别。
- 字体文件通过校验，不代表在真机上替换系统字体一定可用。永字只转换文件，不写入设备。
- 请只处理可信、并且你有权使用的字体文件。

## 从源码构建

这是一个 Xcode 项目。界面用 Swift 和 AppKit 编写，转换引擎用 Python 和 fontTools 编写，构建时打包进应用，两者通过子进程通信。

| 位置 | 内容 |
| --- | --- |
| `Yongzi.xcodeproj` | Xcode 项目 |
| `Yongzi/` | 应用源码、图标和 Info.plist |
| `Engine/` | 转换引擎和它的测试 |
| `Scripts/` | 打包引擎、生成 DMG 和绘制图标的脚本 |

需要 Xcode 和 Python 3.13。先准备引擎的依赖，Xcode 构建时会用到。

```sh
python3.13 -m venv .venv
.venv/bin/pip install -r Engine/requirements.txt
```

然后打开 `Yongzi.xcodeproj` 直接运行，或者用脚本生成 `dist/永字.app` 和 `dist/Yongzi.dmg`。

```sh
bash Scripts/package.sh
```

引擎的测试用现场生成的合成字体跑完整的中文转换，不需要任何字体素材，几秒钟结束。

```sh
cd Engine && ../.venv/bin/python -m unittest discover -s tests
```

中文转换每 4 GB 内存运行一个进程，8 GB 的 Mac 上是两个。引擎也可以单独在命令行运行。

```sh
.venv/bin/python Engine/engine.py --mode chinese --template ./PingFangUI.ttc --output ./out ./PingFang.ttc
.venv/bin/python Engine/engine.py --mode english --output ./out ./fonts.zip
```

更新记录见 [CHANGELOG](CHANGELOG.md)，参与方式见 [CONTRIBUTING](CONTRIBUTING.md)。

## 隐私

永字不联网。它只读取你选择的文件，只写入你选择的保存位置。应用在本机记住中文模板和保存位置，预览用的临时文件在退出时删除。日志里可能有本地文件名和路径，分享前请检查。

## 许可

© 2026 Max。项目原创代码采用 [MIT 许可](LICENSE)。字体、模板、转换结果和第三方组件各自适用其权利人的授权条款，第三方许可可在应用的「帮助 › 开源许可」里查看。

本项目独立开发，与 Apple 和 lara-f2 没有隶属关系，不包含 lara-f2 的代码，也不包含字体、安装包、设备数据或个人证书。
