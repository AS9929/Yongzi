# 永字 · Yongzi

[![CI](https://github.com/AS9929/Yongzi/actions/workflows/ci.yml/badge.svg)](https://github.com/AS9929/Yongzi/actions/workflows/ci.yml)

把旧版 iOS 字体包转换成 iOS 27 字体文件的工具，有 macOS 版和 iOS 版，全程在本机离线完成。拖入字体包，先看样张，再转换。原名「苹方字体转换器」，由 Max 开发。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/window-dark.png">
  <img src="docs/window-light.png" width="720" alt="转换进行到 65% 的永字窗口：样张左侧已填实，右侧还是描边">
</picture>

截图里的样张用系统自带的宋体演示，项目本身不包含任何字体。

## 下载

在 [Releases](https://github.com/AS9929/Yongzi/releases/latest) 下载 `Yongzi.dmg`，打开后把「永字」拖进「应用程序」。需要 Apple 芯片的 Mac，系统为 macOS 12 或更高版本。目前只在 macOS 27 上实际测试过。

应用使用本地临时签名，没有经过 Apple 公证，第一次打开会被系统拦下。到「系统设置 › 隐私与安全性」，在页面下方点「仍要打开」。

### iOS 版

同一页还有 `Yongzi-iOS.ipa`，可以不经过 Mac，直接在 iPhone 上转换。需要 iOS 16 或更高版本。

<img src="docs/ios.png" width="280" alt="iOS 版读入字体包后的界面：两行大字样张，下面一排字重，底部是转换内容的选择和转换按钮">

这个安装包**没有签名**，不能直接安装。请用自己的证书或常用的自签工具签名后再装。

1. 点「选择字体包」，在「文件」里选旧版的 RAR、ZIP 或 `PingFang.ttc`，可以一次选多套。已经解压的字体包，点「选择解压后的文件夹」，进入那个文件夹后点右上角的「打开」。
2. 点下面一排「永」切换字重，看样张。选了多套时，点列表里的一行切换。
3. 选择「中文和数英」「仅中文」或「仅数英」，点「转换」。
4. 结果保存在「文件 › 我的 iPhone › 永字」里，以字体包命名的文件夹下。重名时自动编号，不会覆盖已有的结果。
5. 右上角的「记录」列出每一次转换，可以查看文件和日志，导出、改名或删除结果。

iOS 版和 Mac 版的转换规则相同，同一个字体包得到的文件内容一致。和 Mac 版的区别：

- 压缩包由系统自带的 libarchive 读取，支持 RAR、ZIP 和 7z，不支持带密码的压缩包。
- 单独选一个 `PingFang.ttc` 时只能转换中文。iOS 不允许应用读取它旁边的数英文件，要一起转换请选压缩包或整个文件夹。
- iOS 版只在模拟器里测试过，还没有在真机上验证。

## 使用

1. 把旧版 RAR、ZIP、PingFang.ttc，或装着它们的文件夹拖进窗口。窗口用包里的字体显示样张，下面一排「永」是各个字重，点一下切换。一次拖入多套时，在左上角切换预览。
2. 选择「中文和数英」「仅中文」或「仅数英」。数英包括数字、英文字母和常用标点。默认一起转换，无需模板。
3. 在「存到」一栏确认保存位置，点「转换」。样张随进度从描边填成实心。中途可以取消，取消后不会留下未完成的文件。
4. 转换完成后，在右上角切换「原字体」和「转换结果」对比，或在访达中显示结果。

没有转换成功的字体包会连同原因列在窗口里，完整记录在「窗口 › 转换日志」。结果按字体包名称分目录保存，重名时自动编号。

## iOS 27 字体文件对照

在转换结果里找中文，看 `LanguageSupport/PingFangUI.ttc`。找日常界面里的英文字母和数字，看 `Core/SFUI.ttf`。以下路径都相对于单套字体的输出目录，实际生成的文件取决于转换模式和原包内容。

| 输出文件 | 主要用途 |
| --- | --- |
| `LanguageSupport/PingFangUI.ttc` | 中文字体集合，包含多个字重和地区条目 |
| `Core/SFUI.ttf` | 常规英文字母、数字和常用标点。等宽数字取决于原文件 |
| `Core/SFUIItalic.ttf` | 数英斜体 |
| `CoreUI/SFUISoft.ttc` | 部分数字、冒号等字形，具体使用场景取决于系统界面 |

**为什么有两份 SFUI？** 为兼容旧目录结构，永字会在 `CoreUI` 下生成 `SFUI.ttf` 和 `SFUIItalic.ttf` 的副本，内容与 `Core` 下的同名文件一致。

**锁屏大时钟也会变吗？** 目前没有验证。锁屏时钟可能使用独立的时间字体，永字目前不生成 `ADTTime.ttc`。模拟器中已验证常规数英和斜体的字形渲染，尚未验证真机系统替换效果。

## 字体来源和限制

永字只使用当前包里的字体，不需要另找模板，也不需要安装模拟器。选择「中文和数英」时，只有一种就只处理这一种。

- **中文**支持旧版 TrueType `PingFang.ttc`。程序重建 232 个地区、用途和字重条目，逐项核对原始轮廓、字宽和字符映射。源包没有对应字重或地区时，多个名称会指向原包中已有的同一子字体，不会合成新字重。
- **数英**支持旧版包内 `iOS14` 目录下的配套文件，也可直接选择解压后的 `iOS14` 文件夹。旧版 SFUI 常规体和斜体如果只有轴定义、没有轮廓变化数据，程序会按 iOS 27 的顺序整理命名实例，建立样式与变化表，并逐字节核对轮廓、字符映射和字宽。**只有一套轮廓时，调节字重不会使字形变粗或变细。** 已有可变数据的主字体和普通静态字体保留原文件。完整的 41 款 SFUISoft 圆体集合按字重重排索引，其他配套文件按原样迁移。
- **缺字原样保留**。某个字重缺少的字符不会从其他字重、其他字体包或系统字体中补入。系统或应用显示时可能自行选择回退字体。原字形存在的问题也会保留。
- 从 2.1 升级时，旧版保存的模板路径不再读取，命令行已移除 `--template` 和 `--check-template`。如果需要去除旧成品中的补字，请从原始包重新转换。
- 永字只转换文件，不写入设备。请只处理可信且有权使用的文件，真机兼容性需另行验证。

## 从源码构建

这是一个 Xcode 项目。界面用 Swift 和 AppKit 编写，转换引擎用 Python 和 fontTools 编写，构建时打包进应用，两者通过子进程通信。

| 位置 | 内容 |
| --- | --- |
| `Yongzi.xcodeproj` | Xcode 项目 |
| `Yongzi/` | 应用源码、图标和 Info.plist |
| `Engine/` | 转换引擎和它的测试 |
| `Scripts/` | 打包引擎、生成 DMG 和 IPA、绘制图标的脚本 |
| `iOS/` | iOS 版：Xcode 项目、界面源码和 Swift 写的转换引擎 |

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

引擎也可以单独在命令行运行。

```sh
.venv/bin/python Engine/engine.py --mode chinese --output ./out ./PingFang.ttc
.venv/bin/python Engine/engine.py --mode english --output ./out ./fonts.zip
```

iOS 版在 `iOS/` 目录，用 Xcode 打开 `iOS/Yongzi-iOS.xcodeproj` 就能在模拟器里运行，不依赖 Python。转换引擎是同一目录下的 Swift 包 `YongziCore`，应用通过本地包引用它。

```sh
bash Scripts/package-ios.sh
bash Scripts/check-ios-engine.sh
bash Scripts/ui-test-ios.sh <模拟器的设备标识>
```

第一个脚本生成未签名的 `dist/Yongzi-iOS.ipa`。第二个脚本现场生成一套合成字体包，分别以 ZIP、RAR 和文件夹的形式交给 Swift 引擎和 Python 引擎，核对三种转换模式的结果一致。第三个脚本在已经启动的模拟器里实际点一遍选文件、选文件夹和转换的流程，模拟器的系统语言要是英文，这一项不在自动检查里。

更新记录见 [CHANGELOG](CHANGELOG.md)，参与方式见 [CONTRIBUTING](CONTRIBUTING.md)。

## 隐私

永字不联网。它只读取你选择的文件，只写入你选择的保存位置。应用在本机记住保存位置，预览用的临时文件在退出时删除。日志里可能有本地文件名和路径，分享前请检查。

## 许可

© 2026 Max。项目原创代码采用 [MIT 许可](LICENSE)。字体、转换结果和第三方组件各自适用其权利人的授权条款，第三方许可可在应用的「帮助 › 开源许可」里查看。

本项目独立开发，与 Apple 和 lara-f2 没有隶属关系，不包含 lara-f2 的代码，也不包含字体、安装包、设备数据或个人证书。
