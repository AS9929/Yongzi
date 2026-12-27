# 苹方字体转换器 · PingFangConverter

Max 开发的 macOS 离线字体转换工具。可从旧版字体包提取中文和配套英文，生成按目录整理的 iOS 27 字体文件。支持批量处理、重名自动编号和本地字形检查。

## 使用

1. 拖入旧版 RAR、ZIP、PingFang.ttc 或包含这些文件的目录。
2. 选择中英一起、仅中文或仅英文。第一次处理中文时选择自备的中文模板。
3. 确认保存位置，点击「开始转换」。点击「查看日志」检查每套字体的校验结果。

| 模式 | 必需材料 |
| --- | --- |
| 中文 | 包含 TrueType PingFangSC 的旧版集合，以及有权使用的 CFF PingFangUI.ttc 模板 |
| 英文 | 原包中 iOS14 目录下的配套英文字体，以及本机已挂载的 iOS 27 模拟器运行时 |
| 中英一起 | 同上。包中没有英文套件时仅转换中文 |

中文模板目前仅支持 232 个条目、1000 UPM、单一 CFF 字体字典、共用轮廓和字符映射的集合。缺字可能沿用模板字形。旧版英文固定轮廓不会自动获得连续可变字重。请只处理可信且有权使用的文件。

## 本地构建

使用 macOS、Xcode、Python 3.13 和系统自带的 bsdtar。安装依赖后执行以下命令。

```sh
python3.13 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python -m unittest discover -s tests
bash package.sh
```

生成的应用位于 `dist/苹方字体转换器.app`。构建脚本使用本地临时签名，不包含开发者证书或 Apple 公证。第三方许可随应用提供，可在「关于」里查看。

命令行也可直接运行。

```sh
python engine.py --mode chinese --template ./PingFangUI.ttc --output ./out ./PingFang.ttc
python engine.py --mode english --output ./out ./fonts.zip
```

## 使用范围

本项目独立开发，只转换文件，不包含 lara-f2 代码，也不执行设备写入。字体文件能被解析不代表系统替换已经通过真机验证。项目不包含字体、安装包、设备数据或个人证书。应用在本机记住选定的中文模板位置，日志可能显示本地文件名和路径，分享前请检查。

## 许可

© 2026 Max。项目原创代码采用 [MIT 许可](LICENSE)。字体、模板、转换结果和第三方组件各自适用其权利人的授权条款。
