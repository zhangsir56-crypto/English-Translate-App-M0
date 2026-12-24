# iOS 学习工程

2026-11-23 已开始 M1。默认启动课程库，使用 SwiftData 和 Application Support/Lessons 持久化课程及文件，支持本地播放和 PDF 阅读。M1 云端编译和自动化测试已通过，触屏及真机验收待完成，详见 [执行记录](../docs/M1_STATUS.md)。Xcode 的 Arguments Passed On Launch 加入 `--m0-probe` 可进入原 M0 验证界面。

以下保留 M0 验证入口的原说明。共享播放器现已接入锁屏元数据、远程控制及音频中断处理，对应新增行为仍待原生验收。

仅用于已批准的 M0；最低 iOS 18，面向 iPhone。无第三方依赖、账号、网络调用或收费接口，不是 M1 完整 App。

## 内容与运行边界

- 系统文件选择器导入 MP3/MP4/PDF，复制到 App 临时目录；检查格式、空文件、空间、MP3/MP4 可播放性/有效时长/音轨、PDF 可打开/未加密。失败保留已有文件，替换成功清理旧副本，不更改外部源文件。
- 一次保留一个MP3/MP4媒体和一个 PDF 的当前会话，不保存课程、播放位置或收藏；退出后没有重开资料保证。临时副本可能被系统回收。完整持久化留待 M1，不把此限制推广到产品需求。
- MP4视频画面使用 AVPlayerLayer；MP3显示文件名与音频控件。视频画面使用 AVPlayerLayer，仅保留一组播放控件以避免状态竞争；视频和阅读同屏；五档倍速、进度、±15秒、点句定位；暂停时定位不自动播放。音频会话及 audio 后台模式已配置，锁屏实际表现未验证，未加入锁屏元数据/远程按钮。
- PDF 用原生长按选区，再点下方查询按钮；转写测试区长按后可用系统菜单中的查询项。也可用公共查询按钮。阅读页签保留各自视图；暂无 PDF/字幕自动滚动和 OCR。
- 查询卡暂停视频，关闭后手动继续。仅显示所选原文和明确的 API 占位说明。系统 en-US 朗读不等于词典音频，不产生译文/IPA/评分；语音资源可用性需实机检查。
- 测试字幕始终明确标记，不随导入音频生成、也不与其语音匹配。0–3秒为第一句，3–4秒静音，4–8秒第二句，8–12秒第三句，12秒后无高亮。适合至少15秒的测试媒体；较短文件只验证其时长内部分。
- 不含转写任务、云端上传/推送、收藏、四种导出、费用控制、课程库；这些均未声称完成。

## 在可用 Mac 上构建

需要支持 iOS 18 SDK 的 Xcode（16或以上，并以实际工具兼容表为准），不在 Windows 上安装 Xcode。无需 XcodeGen、CocoaPods 或其他工程生成器。

1. 打开 M0Probe.xcodeproj，选 M0Probe Scheme。模拟器运行无需购买会员；真实设备在 Signing & Capabilities 中由用户选择自己的 Team，并按需要更改 Bundle Identifier。
2. 先运行构建/单元测试，再在目标 iPhone 上验证交互。以下命令在 M0Probe 目录执行；SIMULATOR_UDID 需替换为 xcrun simctl list devices available 中实际设备 ID。

```sh
xcodebuild -version
xcodebuild -list -project M0Probe.xcodeproj
xcodebuild -project M0Probe.xcodeproj -scheme M0Probe -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project M0Probe.xcodeproj -scheme M0Probe -destination 'platform=iOS Simulator,id=SIMULATOR_UDID' CODE_SIGNING_ALLOWED=NO test
```

时间轴逻辑还可以在具备 Swift 5.9 以上工具链的环境中单独运行：

```sh
swift test
```

该命令只测试 Core 中的时间轴和格式判断，不编译 SwiftUI/PDFKit/AVPlayer 页面。不要把纯逻辑测试通过记为 iOS App 编译通过。Xcode 测试目标复用相同 XCTest 文件。

## 真机检查清单（当前全部未验证）

记录设备/系统、Xcode、输入文件大小/时长、实际结果和证据；不要只勾选“设计支持”。

| 检查 | 预期 |
| --- | --- |
| 正常 MP3/MP4、无音轨、损坏或伪装的媒体 | 正常可播；无效输入报错且旧内容保留 |
| 文字 PDF、扫描/加密/损坏 PDF | 文字可选；扫描可读但无选文；无效输入报错 |
| 前后15秒，0/末尾限界 | 不越界，暂停时不开始播放 |
| 五档倍速、快速反复拖动 | 位置/高亮使用媒体时间，旧 seek 不覆盖新位置 |
| 测试句边界、静音、播放结束 | 首句开始前预亮首句，停顿及尾部保留当前句，下句开始时切换，拖动后重算 |
| 点句、长按、跨句选文 | 点句定位，长按选区，查询原文完整；操作冲突单独记录 |
| PDF 缩放、选词、切页签/关闭卡 | 页码/缩放保留，选区可用；查询后手动恢复播放 |
| 系统美式朗读、播放互斥、缺语音资源 | 明确 en-US 来源；不与视频叠音；不可用给出错误 |
| 锁屏、来电、耳机拔出、旋转、大字号/VoiceOver | 验证实际中断与后台行为、按钮可访问性和布局；不以配置值代替结果 |
| 文件取消、空间不足、替换期间失败 | 不删除外部原件，不清空已有有效内容 |

原生菜单与 PDF 选区依据：[UITextView 编辑菜单](https://developer.apple.com/documentation/uikit/uitextviewdelegate/textview(_:editmenufortextin:suggestedactions:))、[PDF 选区通知](https://developer.apple.com/documentation/foundation/nsnotification/name-swift.struct/pdfviewselectionchanged)。

## 本轮证据（2026-11-05）

Windows 中已生成源码、原生工程/共享 Scheme、Info.plist、Swift Package 和 XCTest。已做工程静态引用与配置检查（具体结果见 docs/M0_STATUS.md）。没有 Swift/Xcode，因此 XCTest、原生编译、模拟器、真机和真实 API 均未运行。M0 尚未通过。

## 继续 M0：可重复静态检查与远程构建草案

在项目根目录运行 `python M0Probe/verify_project.py`，或在本目录运行 `python verify_project.py`。只使用 Python 标准库；断言检查 PBX 引用、源文件归属、Scheme、plist 与目标配置，不检查 Swift 语法、类型或实际运行结果。

阅读页签分别保存各自选文，查询按钮随当前页签使用正确的原文；重新导入视频时重新建立测试字幕选区。媒体错误回调校验当前媒体身份，旧文件的迟到错误不应覆盖新文件。

下一步 macOS 编译的本地审阅草案见 [BuildSupport](BuildSupport/README.md)。草案未放入工作流目录、未启用、未推送，也未运行。当前没有 YAML 解析器，因此没有声称完成其远程平台语法验证。实际操作前需指定私有仓库、取得推送与运行许可并核实免费额度及禁止超额收费设置。


## 首次云构建实测（2026-11-05，取代上方未运行的历史状态）

[运行 #1](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41966614640)在 Xcode16.4/Swift6.1.2 上完成静态检查及3个Core XCTest（0失败）；App模拟器构建在 ProbeView.swift 的视图表达式类型检查处失败（exit65）。已消除查询卡参数遮蔽状态问题并抽出queryCard子视图，提交9557fe01；修正尚未再次编译。没有运行hosted XCTest、模拟器交互或真机。当前仍不代表M0通过，见项目docs/M0_STATUS.md中的运行证据。


## 第二次云构建通过（2026-11-05，当前结果）

[运行 #2](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41972659123)验证代码提交9557fe01129019e934469116ba20b721de015f84：Xcode16.4/Swift6.1.2，3个Core XCTest全部通过，未签名iOS模拟器目标App编译成功（BUILD SUCCEEDED）。上一节记录的是旧提交首次失败，本次已验证修正有效。

范围仅为Core单元测试与App编译；未执行hosted XCTest、启动模拟器、验证真实文件操作或运行真机/真实API。工作流不上传App产物，没有可直接安装到iPhone的签名IPA。M0仍未完成，原生交互与服务授权需后续补齐。除新改动或新问题外，不重复执行已通过的检查。


## iOS 模拟器测试实测（2026-11-05，当前结果）

[运行 #3](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41974107059)在iPhone16/iOS18.5模拟器的App测试宿主中运行现有3个TimelineTests，0失败，TEST SUCCEEDED。macOS纯逻辑测试也通过；两次执行的是同一组测试，不记为6个不同测试。

当前手动工作流已改为 `xcodebuild test -destination 'platform=iOS Simulator,name=iPhone 16,OS=18.5' -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO`，启动原生测试宿主，不再仅做generic build。依赖云镜像中存在该runtime；环境改变后须先看实际可用模拟器，不默默改用其他系统。应用功能源码未改变。

这证明编译与测试宿主启动，未证明播放、PDF长按、朗读或锁屏交互。日志出现系统语音资源查询提示，朗读仍未测试。真机和真实API仍未验证，没有可装到iPhone的签名IPA。


## MP3增补（2026-11-05）

本轮用户已批准新增MP3入口、音频界面、必要测试和一次模拟器复验。MP3与MP4共用播放控制与时间轴；MP3保留.mp3扩展名，不改名为.mp4；两种媒体均检查AVFoundation可播放性、有效时长及音轨。有视频轨的MP4显示画面，无视频时显示音频标题，不增加波形或封面编辑。

新增MediaFormatTests：支持格式与扩展名保留、不支持格式拒绝；仅在iOS测试宿主中运行的损坏MP3检查，验证文本改后缀不会成功导入、原文件不变、复制失败后临时文件清理。Core可运行5项测试，iOS测试宿主共6项；通过情况以本轮实际运行日志为准。

个人test-data仅本地检查，未作为测试资源打包或上传。损坏MP3由测试自身写入临时目录，明确不是用户音频；这些测试不代表用户MP3的有效音频已解码、播放、拖动或听感验证。旧的3项通过结果不覆盖本次新增实现。


## MP3复验及私有真实样本（2026-11-05，当前检查点）

[运行#4](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41977542346)验证提交f441b258826a80f8551ad7a38f3a1e34718aae79：Xcode16.4/Swift6.1.2，5项Core和6项iOS hosted XCTest全部通过。此前MP3增补的待验证描述以本检查点为准；有效真实音频尚未在该轮测试。

用户另行批准两份指定学习样本进入私库Git历史，放在Fixtures，只加入XCTest资源，不加入App资源。SampleImportTests在iOS宿主中检查真实MP3导入副本、完整时长和暂停定位，以及真实PDF的8页文本和程序化选区；Swift Package不运行这两项原生测试。两项测试已准备，下一轮预期为5项Core/8项hosted，实际通过结果须以运行日志为准。

当前本地静态检查不代表新增Swift已编译。用户已手动上传两份样本。远端提交ebbec9f5393132c443d45067f16d328018dd8ae7中的文件字节数与Git blob哈希均与本地一致；下一步运行本次已授权的一次模拟器测试。没有测试触屏长按、耳机听感、锁屏、真机或真实API。


## 真实样本通过（2026-11-05，当前结果）

[运行#5](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41986189937)验证提交b9badfa4b4408bb30810ea8036db627bb274b369，在Xcode16.4/Swift6.1.2、iPhone16/iOS18.5上通过5项Core/8项hosted XCTest，0失败、TEST SUCCEEDED。两项SampleImportTests均实际通过：MP3副本一致，时长985.1036734693878秒，915/15/0秒暂停定位通过；PDF副本一致，PDFKit识别8页并逐页取得程序化文字选区。上方“尚未执行”描述是历史状态。

没有验证系统文件选择器UI、长按手势、同屏布局、听感、五档实际播放速度、锁屏、真机或真实API。样本只加入测试资源，不打包进App；没有可直接安装到iPhone的签名IPA。M0未完成，M1未开始。


## XLSX独立兼容性实验（2026-11-05，已获准，待执行）

仅hosted XCTest接入libxlsxwriter v1.2.4；App功能源码/运行依赖与Core包不变。锁文件位于Xcode工程共享SwiftPM目录，许可证在ThirdPartyNotices。原生新增2项测试，预期共10项hosted；Core仍5项。真实通过情况以本次云运行日志为准。

XLSXProbeTests用自造1000行/13列写probe.xlsx及expected.json；工作流只收集它们和verify_xlsx.py报告，产物m0-xlsx-probe保留1天，不包含音频/PDF或App。校验器自检命令：python verify_xlsx.py --self-test。实际表格检查命令：python verify_xlsx.py build/xlsx-probe/probe.xlsx build/xlsx-probe/expected.json。

XML逐格一致和无公式不等于Excel/WPS已打开、字体显示或分页通过；本实验不实现生词本、分享或其他三种导出。


## XLSX运行#6未通过（2026-11-05，当前状态）

[运行#6](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41990564940)在Swift测试编译处失败：tmpdir需要UnsafePointer<CChar>，本次测试却多做了UnsafeMutablePointer转换。已删除转换，直接赋temporaryPath，修正尚未再次编译。Core5项、工程检查及校验器自检通过，但没有执行hosted XCTest或生成XLSX，产物列表为空。

本轮只运行一次，不自动重试。下一次复验须单独确认；工作流与实验范围保持上述约束。不能把Python校验器自检或旧hosted结果当作新XLSX通过。


## XLSX运行#7链接失败（2026-11-05，当前状态）

[运行#7](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41996375869)已越过tmpdir指针编译错误，但测试目标额外链接x86_64，SwiftPM的libxlsxwriter.o仅含arm64，链接器忽略该对象后报C符号缺失。Core5项及校验器自检通过；hosted未运行、XLSX未生成、无产物。

已在项目Debug补齐ONLY_ACTIVE_ARCH=YES，使用当前目标架构；Release及Swift源码/固定依赖/工作流不变。该修正的静态检查通过，尚未再次原生验证。本次获准的一次复验已用完，不自动重跑。


## XLSX运行#8原生通过，收集未通过（2026-11-05，当前状态）

[运行#8](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41998291947)实际通过Core5项/hosted10项，写出50,299字节XLSX并验证无效目标保存错误；编译/链接问题已消除。整体工作流因模拟器已关闭、simctl容器查询失败，XML与上传skipped，产物为空。文件内容及Excel/WPS打开仍未验收。

已准备使用命名keepAlways XCTest附件与build/M0Probe.xcresult，xcresulttool导出后用collect_xlsx.py选择两份自造文件，再交给原XML校验器。collect_xlsx.py --self-test只验证附件选择/重复/路径检查，不生成真实表格。只上传probe.xlsx/expected.json/report.json一天，完整结果包不上传。新收集流程待单独获准的云复验，不自动重试。


## XLSX运行#9整体通过（2026-11-05，当前状态）

[运行#9](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/42001380616)验证01b4c973，Xcode16.4/Swift6.1.2、iPhone16/iOS18.5：5项Core/10项hosted均通过；keepAlways附件、xcresult导出、两文件收集、XML逐格检查及一天产物上传成功。实际XLSX 50,299字节，1000条/13列、13,013个文本单元格逐字一致、0公式。

本地下载副本位于build/run9/probe.xlsx，ZIP摘要已匹配GitHub产物API；构建输出已被Git忽略。WPS/Excel未打开：本机UI焦点/缓存与截图错误阻断查看，报告viewer_opened=false保持原样。不将自动化成功当成字体/修复提示/分页或真机通过，不进入M1/M4。


## 用户WPS检查通过（2026-11-05）

用户反馈build/run9/probe.xlsx正常打开、无修复提示，C2中文/Emoji与E2音标正常，B2显示文本“=1+1”。这是用户人工验收，代理的界面工具未完成代检；Excel未单独测试。原生/XML与基础WPS兼容性实验已通过，云端原始report.json仍保留生成时viewer_opened=false。未因此实现M4产品导出或完成M0全部缺口。
