# M3 执行记录

当前已完成 M3-8.15 本地开发，M3-9 集中云验证已通过，M3-10（19）A～D 已通过，M3-10.1 后端已部署，M3-10.2 新转写真机验收已通过。M3-11.4 的 0.1（21）真机 G1～G6 已通过。云验证 #73 和内部上传 #23 已通过，0.1（22）真机 H1～H5 已通过。0.1（23）云验证 #74、内部上传 #24 和真机 I1～I4 全部通过。M1～M3 验收基线为 d8afb7e。M4 等待用户单独确认。最新数据和后续步骤见[深化进度](M3_AUDIO_PROGRESS.md)。以下保留需求与历史记录。


## 历史记录

2026-12-18 · 当时开发在 codex/m3-integrated。按[真人美式发音深化方案](M3_AUDIO_SPEC.md)和[执行顺序](IMPLEMENTATION_PLAN.md)推进，优先 M3-8.12.1。0.1（18）为首轮验收，后续 M3 尚未结项。旧记录与新方案冲突时按新方案执行。

## 既有基线与历史记录

2026-12-17 · M3 首轮按当时范围完成验收，M4 未启动。最终 iOS 基线为 codex/m3-query 的 4b3f435c7659957f81d80023c4d50373c6e4aac4，TestFlight 0.1（18）。

## 结项核对

- [真机记录](M3_7_DEVICE.md) 共 24 个主项。16 版 A1～A5、B1～B11，17 版 C1～C5，18 版 D1～D3 均由用户确认正常。页尾误选保护与主动连续拖选分别验收。未在 18 版重复全部早期操作。
- [云验证 #67](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49987238959) SwiftPM 31/31、iOS 托管 67/67、UI 3/3，Release 和 XLSX 回归通过。[内部上传 #18](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49990469325) 相对验证提交只修改构建号。本次本地工程及资源复核通过，Python 离线回归 71/71。M3 工作区与 M3-6 发布包中 19 个对应 Python 文件摘要一致，部分后端、测试和文档在验收时只保存在本地。本次 P0 归档补齐 15 个 Python 文件和 6 份项目文档，另更新测试素材说明。归档不改变原 iOS 提交或线上服务。
- 真实翻译以 Azure 六组样本及真机反馈为准。有道文本翻译为可选路径，M3 未在服务器启用实测。真人录音限 complimentary，其他词提示未收录。CMUdict 重音位置按规则估计。当前项目 TTS 最后确认的月上限为 113 字符，未查询实时余量，未改变额度。收藏与导出的来源授权按 M4 范围另核对。


## M3-0　独立开发基线

- 在 Windows 独立克隆完整仓库，从 `codex/m1-cloud` 的 [4e2a884](https://github.com/zhangsir56-crypto/English-Translate-App-M0/commit/4e2a8840048119e2d5e4d4c6500e92c8a197e27e) 创建本地 `codex/m3-query`。起点与 TestFlight 0.1（15）一致。核对 HEAD、远端跟踪分支、非浅克隆和 Git 对象完整性。
- 从同级原目录 `English-Translate-App` 同步 [产品需求](PRODUCT_SPEC.md)、[实施计划](IMPLEMENTATION_PLAN.md) 和 [开发入口](../START_HERE.md)，后者补充本阶段接手信息。原项目不作修改。M0/M2 最新记录、接口调研、费用核算、用户样本和未跟踪的验证材料仍以原目录为准。
- M2 回归依据为 [第 52 次云验证](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/48746596327)、[上传任务](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/48757895630) 和用户在 iPhone 14 Pro / iOS 26.6.2 的复查。这些结果仅适用于旧构建。
- Windows 自动换行使 libxlsxwriter 许可文件的工作区字节与 Git 对象不同。确认仅换行差异后恢复 HEAD 原始字节，校验通过。未改许可内容、工程校验脚本或全局 Git 配置。

## M3-1　选区与上下文

- [QuerySelection.swift](../M0Probe/Core/QuerySelection.swift) 保存原始选文、查询文本、位置、前后文和来源。范围单位为 UTF-16。空白、越界、空选区和不可转换的字符边界不创建查询。
- `CaptionText` 与现有 `CaptionReader` 保持相同排版。高亮范围含双语，查询只取与英文相交的部分。跨句保留完整英文目标，以首个实际选中的英文片段的起点和末段终点为时间锚点。版本号用于当前课程内存中的字幕快照，M4 持久化版本另行设计。
- 上下文取目标所在句的未选部分及前后各一句。字幕先限定到目标片段和相邻片段，再用 Foundation 分句。选区边缘只覆盖空白时不扩大语境。首尾允许单侧，无上下文时以 `hasContext` 判断提示。
- PDF 使用单页原文与页内范围。保留原始换行和页码（内部从 0 开始），查询时合并换行，保留可见连字符。阅读顺序不可靠时仅保留选区。手工输入无定位锚点。两者均不生成媒体时间。
- 新增 [QuerySelectionTests.swift](../M0Probe/Tests/QuerySelectionTests.swift) 并分别将源码、测试注册到 App 和宿主测试目标。Swift Package 按目录收录。未修改学习页、播放器、后端或工作流。

## 首轮云验证前的本地记录

| 层级 | 本轮检查与结果 |
| --- | --- |
| 工程静态检查 | Windows / Python 3.13，仓库根目录执行 `python -X utf8 -B M0Probe/verify_project.py`。基线通过，80 个 PBX 对象、18 个 Swift 引用。仅加入未注册测试时按预期拒绝。注册后通过，84 个对象、20 个 Swift 引用。 |
| 模拟数据与离线对照 | 使用 Windows 系统 ICU 和临时内存中的 Python 对照逻辑检查 11 组上下文。初版将目标开头空格算入前句，多取一句。忽略纯空白交集后 11/11 符合预期，已增加对应 XCTest。 |
| 选区边界对照 | 对三条含耳机 Emoji、组合重音、缩写和连字符的自写字幕，枚举英文及双语显示的全部非空字素区间。按 UTF-16 区间求交与按字素标注英文来源的结果一致。共 4,025 个区间，3,918 个含英文源行内容，107 个只含空白、分隔符或译文。该对照未执行 Swift，不能证明 Apple 分句行为。 |
| Swift / XCTest | 已编写 11 项，覆盖重复词、首尾、完整选区、跨句、双语、非法范围、Unicode、PDF 可靠及不可靠顺序、长文和手工输入。Windows 无可用 Swift 工具链。两次云端结果分别列在下方。 |
| 真实 API、模拟器、真机 | 均未执行。没有部署或 TestFlight 上传。 |

## 首次云验证（2026-12-14）

- 用户批准一次。仅推送 [8ead77c](https://github.com/zhangsir56-crypto/English-Translate-App-M0/commit/8ead77ca42943ec2d5b1a56f7daad1fcfd3f4082) 的两个 Swift 文件及工程注册到 codex/m3-query。未合并。手动运行 [m1-macos.yml 作业日志](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49246650846/job/151506157288)，检出提交正确，Xcode 16.4、Swift 6.1.2。工程检查和 XLSX 校验器自检通过。
- 核心模块编译成功。原有 10 项通过，新选区测试 10/11 通过。QuerySelectionTests.swift 第 89 行同一测试的两条断言失败。UTF-16 范围 {1, 1} 截开耳机 Emoji，{43, 1} 只取到 e 而漏掉组合重音。此前离线枚举仅覆盖完整字素区间，不能验证无效边界拒绝。
- 仅在本地为共享范围校验增加完整组合字符检查。若系统扩展到完整字符后范围发生变化，则拒绝查询。保留原断言，修改未推送，未再次运行。iOS 宿主、UI、无签名 Release 及 XLSX 产物校验均跳过。

## 第二次云验证通过（2026-12-14）

用户批准一次复验。仅推送 [bd3c65f](https://github.com/zhangsir56-crypto/English-Translate-App-M0/commit/bd3c65f0444efca1143abe88aa8ffabbf82b495f) 到 codex/m3-query，QuerySelection.swift 增加一行完整组合字符检查，测试断言保持不变。[GitHub Actions 作业](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49247305888/job/151508330578) 检出该提交，使用 Xcode 16.4 和 Apple Swift 6.1.2，全部步骤成功。

- 核心 XCTest 21/21、iOS 18.5 宿主 XCTest 41/41。11 项选区测试在两种环境下均通过，包括先前失败的 testUTF16PositionsAndInvalidRanges。
- 现有 UI 回归 3/3 通过，无签名 iPhone Release 构建、XLSX 校验器及产物 XML 和文本检查通过。
- 未合并到 codex/m1-cloud，未调用业务 API、部署或上传 TestFlight。上述 UI 测试不覆盖尚未接入的 M3 查询卡。

## M3-2　学习页选区与查询预览（2026-12-14）

用户批准本地开发。基于 codex/m3-query 的 bd3c65f，开始前核对远端六条 Antigravity 分支，均已包含在当前基线。工程文件已推送。首次云验证在排队时取消，尚未编译。

- [LearningView.swift](../M0Probe/App/LearningView.swift) 在阅读切换区增加查询按钮。打开时暂停播放，卡片显示期间防止重新起播，关闭时不自动播放。沿用原来的 PDFView 和页码恢复逻辑。
- [Readers.swift](../M0Probe/App/Readers.swift) 复用 CaptionText 排版和英文范围。字幕可从长按菜单或上方查询按钮打开预览。保留原有系统选区操作、点句定位、字幕高亮和盲听行为。忽略过期版本的长按菜单操作。
- [LessonQuery.swift](../M0Probe/App/LessonQuery.swift) 实现选区预览。显示选文、字幕段号或 PDF 页码、可用前后文，排版清理后可展开原始选文。无选区允许手工输入。手动调整后解除原定位和上下文。
- 文字 PDF 先长按选取，再点查询。只在同一文档、单页、文字范围可核对时绑定页码。按页面旋转和文本行的纵向顺序、横向重合判断能否取相邻句。遇到不可靠版式仅使用选区并提示。跨页或提取不一致时提供文字核对，不虚构位置。该判断是保守的启发式规则，不能保证识别所有多栏教材。
- 本阶段没有接入词典、翻译、发音、收藏或新后端。Antigravity 后续若打磨界面，先核对 LearningView 的阅读控件、Readers 的菜单和 LessonQueryCard，避免覆盖本轮交互。

### M3-2 验证记录

- Windows 静态检查通过。原 verify_project.py 核对 86 个 PBX 对象、21 个 Swift 引用及编译目标。独立核对工程仅增加 LessonQuery.swift 引用和编译成员，原测试方法全部保留，M0Probe 内仅六个路径改动。git diff --check 通过。
- [宿主测试](../M0Probe/Tests/TimelineTests.swift) 新增三项，覆盖双语映射与版本隔离、长按菜单、已有 PDF 样本页码与跨页降级、分栏和阅读顺序判断。[UI 回归](../M0Probe/UITests/LibraryUITests.swift) 增加播放中查询、关闭后手动继续，以及查询关闭后 PDF 页码保持断言。
- 未执行 Swift 编译、XCTest、模拟器、真实接口或真机验证。上方第二次云验证结果仅覆盖 M3-1。

### M3-2 首次云验证（2026-12-14）

仅推送六个工程文件至 codex/m3-query，[提交 b6f02fe](https://github.com/zhangsir56-crypto/English-Translate-App-M0/commit/b6f02fef892dda8b68e5e2347bb2ceddfca322c0)。[第 56 次运行](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49255505431/job/151536005543) 北京时间 17:33:52 发起，17:47:14 状态更新为 cancelled。GitHub 注释记录由 @zhangsir56-crypto 取消，另有 macOS arm64 容量紧张提示。未分配运行器，执行步骤为零。核心、宿主、UI 测试及 Release、XLSX 校验均未执行。不判定代码通过或失败。未重跑、未合并、未上传 TestFlight。

### M3-2 与 OPT-3 联合云验证（2026-12-15）

开发分支 codex/m3-query 在 b6f02fe 上仅提交 10 个 Swift 文件，远端与本地提交 [a51add0](https://github.com/zhangsir56-crypto/English-Translate-App-M0/commit/a51add0e4b2ce0c225f4b00d94fe8cf8dbeef4ea) 及文件树一致。未包含本地 OPT-0 至 OPT-2 后端变更。手动触发一次 M1 cloud verification，运行 #57 的 head_sha 已核对。

北京时间 10:19:46 至 10:34:49，共 15 分 03 秒。[作业 152206571964](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49445809214/job/152206571964) 为 cancelled，工作流为 failure。GitHub 注释显示 macOS arm64 容量紧张，多次尝试未分配到托管运行器。执行步骤为零，编译、核心与宿主 XCTest、UI、Release 及 XLSX 校验均未执行。不能据此判定代码结果。未再次触发、未部署、未上传 TestFlight。

### M3-2 与 OPT-3 云验证通过（2026-12-15）

[第 57 次运行第 2 次尝试](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49445809214/attempts/2) 复用 a51add0。北京时间 11:00:44 至 11:21:25，耗时 20 分 41 秒。[作业日志](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49445809214/job/152225822269) 显示 17 步成功，核心 XCTest 22 项、iOS 18.5 宿主 48 项、UI 3 项，均零失败。无签名 iPhone Release 构建和合成 XLSX 校验通过。不同套件包含重复覆盖。未部署后端、未调用真实转写服务、未上传 TestFlight，仍待真机验证。

## M3-3 上下文翻译（2026-12-15，本地开发）

基线 a51add0。复核 M0_SERVICE_READINESS 中 Azure HTML、普通有道和多句实测记录。Azure 保留目标标签的历史样本包含上下文版漏译“大声”的情况。既往标记成功不保证当前接口的语义质量。有道普通文本用于手动对照，其在新模板下的标签保留仍需实测。

- 查询卡按用户点选才调用 POST /v1/selection-translations，沿用设备绑定。默认 Azure，可手动选有道。沿用 M3-1 的 before、text、after。字幕按当前与相邻字幕片段中的句子取上下文，PDF 限可靠的同页阅读顺序，手动输入和不可靠排版只用选文。关闭或编辑后忽略旧响应，已经发送的请求仍可能消耗额度。
- 代理转义原文并用唯一 b 标签圈定选文。有道无上下文用纯文本。缺失、多个、空标签、有上下文却把全部译文包入标签或未识别到汉字时拒绝返回。该保护可能拒绝纯数字或专有名称，无法发现全部错译。无自动回退、分拆或重试。产品保护上限按包装后 4096 个 UTF-16 单元计算，超过时提示缩短，非供应商官方上限。
- App 按绑定凭据摘要、来源、选文及前后文合并在途请求。Azure 仅在进程内复用 5 分钟，最多 32 条，未持久化。有道不缓存已完成结果。服务端每进程最多 2 个选区请求，不提供跨设备幂等保证。
- Azure 使用现有 --translation-quota-chars 预占及响应计量。手动有道默认关闭，需独立配置 --youdao-text-quota-chars、YOUDAO_TEXT_APP_ID 和 YOUDAO_TEXT_SECRET，按中国自然月单独预占字符，失败不自动返还。字符上限无法单独保证所有服务合计不超过 100 元，真实调用前另核定预算。
- 服务器发布必须包含 selection_translation.py 与配套 transcription_http.py、transcription_jobs.py，注意这两个文件同样含尚未部署的 OPT-1/2 本地修改。旧后端不支持新路径。未发布、未推送、未调用真实服务。

### 验证

Windows 本地 python -X utf8 -B -m unittest discover -q 通过 50/50，包含 6 项新增模拟及回环 HTTP 测试。覆盖目标提取、单侧和跨句、转义、畸形标记、来源隔离、有道签名、鉴权、超长、并发限制及独立额度。Python 3.11 语法解析与 verify_project.py 通过。新增两个宿主 XCTest 覆盖在途合并、不同语境、缓存及错误来源，本地阶段未运行，后续结果见第 58 次。第 57 次云验证只覆盖 M3-2 和 OPT-3。

### M3-3 第一次云验证通过（2026-12-15）

[第 58 次运行](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49457062447) 验证 codex/m3-query 的 [edca09b](https://github.com/zhangsir56-crypto/English-Translate-App-M0/commit/edca09b783a79de27064685abf7d424aee017fdf)，仅提交三个 Swift 文件。北京时间 11:41:49 至 12:12:15，含排队共 30 分 26 秒。17 步成功。[作业日志](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49457062447/job/152244624185) 确认核心 XCTest 22 项、iOS 18.5 宿主 50 项、UI 3 项均零失败。两项新增宿主测试分别验证同请求合并与不同语境隔离、错误来源拒绝与不自动重试。无签名 iPhone Release 构建和 XLSX 校验通过。使用模拟翻译响应，未验证真实供应商质量或后端部署，未上传 TestFlight。

### M3-3 杭州发布准备（2026-12-15）

已获准部署及在确认 Azure 免费余额后真实调用最多 6 次、共不超过 1500 UTF-16 单元，不提高项目上限，不启用有道。SSH 主机已响应，本机免交互认证未通过。用户选择在 PowerShell 本地登录执行。发布包位于原项目 M0Probe/build/m33-release，原计划使用独立远端暂存目录，未上传。校验 8 个既有模块基线后切换 azure_audio.py、transcription_jobs.py、transcription_http.py 并新增 selection_translation.py。包含 OPT-1/2。保留原服务参数。仅重启 english-m2-backend.service，失败恢复代码。回滚保留新增数据库索引、表和用量记录。

本地发布包自检及 50 项离线测试通过。模拟 6 项依次为 bank 银行与河岸、控制成本、大声说出、跨句错过火车与叫车、无上下文请求帮助。按 HTML 长度预占 80、77、77、77、91、39，共 441 单元。复核模拟额度不足中止、测试身份清理和文件恢复，未实际重启 Linux 服务。待取得部署回执和真实译文后逐项判定，尚未完成真实验证。

### M3-3 杭州部署通过，选区翻译质量未通过（2026-12-15）

用户 PowerShell 回执确认 STAGE_VERIFIED、50 项服务器隔离测试通过（4.202 秒）、M33_DEPLOYED、PUBLIC_TLS_AUTH_OK。部署前两次检查均无活动任务。公网验证覆盖 TLS 和匿名拒绝，六次真实 Azure 请求通过杭州回环接口执行，均 HTTP 200。未验证真机端到端链路，有道未启用。

| 选区和语境 | 实际译文 | 本轮人工判断 |
|---|---|---|
| bank，存支票、关门前走进银行 | 了那里 | 失败，应为“银行” |
| bank，河水上涨、坐在岸边 | 岸 | 可接受，“河岸”更明确 |
| keep our costs down | 控制开支 | 可接受 |
| So, you say it out loud. | 所以，你大声说出来。 | 通过，本次保留音量含义 |
| I missed my train. I had to call a taxi. | 我错过了火车。我不得不叫出租车。 | 通过 |
| Could you give me a hand? | 你能帮我一把吗？ | 通过，无上下文 |

2026-12 预占 9545 → 9986，计量 4096 → 4537，均增加 441。未计量响应为 0。项目上限 10000，余 14，与 Azure 账户实际免费余额分开。预占与计量历史差额 5449，原因未核实，不回拨。六次授权已用完，无额外请求。

离线核对第 1 条原始输入为 I had a check to deposit. I walked into the <b>bank</b> before it closed.。构造仅有一个目标标签且内容为“了那里”的模拟响应，现有提取函数照常返回错误片段。证明结构校验不足。未获取原始 Azure HTML，无法确定实际发生了代词替换、标签错位或其他问题。单词语境验收仍未通过。

### M3-3.1 本地选区对齐与额度审计（2026-12-15）

最近确认的杭州读数是上一节六个真实请求完成后的回执。当前 SSH 非交互认证未通过，未取得更晚的账本快照。项目将 Azure 字幕翻译、补译和选区翻译合并预占，北京时间自然月上限 10000，预占 9986，可用 14。计量 4537，未计量响应 0，预占差额 5449。此差额在本轮真实样本之前便存在，9545 − 4096 与 9986 − 4537 相等。与 Azure 账户免费余额分开。

原项目 docs/M2_STATUS.md 第 193、213–215、234 行记录了计量上线前预占 771、上线后计量从 0 到 2472 再到 4096 的过程。历史仅有月汇总，无法证明 5449 的逐笔归属。整集翻译预先保留所有批次，网络失败及未发送批次也可能造成差异。未回拨、未提额。新版 translation-meter 在传入 --translation-quota-chars 时以只读快照额外输出项目上限、预占、可用及差额。上限应取运行进程的参数，不从计量反推。

有上下文且不含句末标点的 Azure 选区改用单次纯文本 includeAlignment 请求。[微软词对齐说明](https://learn.microsoft.com/en-us/azure/ai-services/translator/word-alignment) 指出映射可能缺失或不连续。按选区偏移定位，拒绝映射缺失、越界、混入其他词、覆盖不全、目标不连续及部分孤立助词和指代碎片。非 BMP 字符的对齐偏移未验证，保守拒绝。对齐正确仍可能译错词义，未加入固定 bank 词义替换。整句、跨句及 M2 字幕继续走 HTML，无追加请求。

本地 55/55 离线测试通过。新增 5 项覆盖存支票语境、重复词、短语乱序、错误映射拒绝、路由与只读账本。Python 3.11 语法解析通过。6 个旧样本离线组包预计 66、63、63、77、91、39，共 399 单元，未调用供应商。旧发布包不含 M3-3.1。

## 下一步

已授权先实时复查，再部署 M3-3.1、将内部月限额从 10000 调到 100000、复测原六组 Azure 样本。本地包位于原项目 M0Probe/build/m331-release。已检查旧发布包基线、55 项离线测试、399 单元模拟请求、拦截 422 后继续其他样本、文件恢复及独立 systemd 配置回滚模拟。未在 Linux 实际重启。首次交互执行已回传结果。

### M3-3.1 第一次部署回滚（2026-12-15）

杭州实时账本确认限额 10000，预占 9986，可用 14，计量 4537，差额 5449，活动任务和无回执数均为 0。服务器 55 项离线测试通过，耗时 4.219 秒。重启后 POSTCHECK_FAILED 前没有第四条 LEDGER，按脚本短路逻辑可定位至运行参数不匹配，不能确认具体哪一项。M331_ROLLED_BACK 表明旧版文件摘要、服务健康和原限额 10000 已核对。未触发六组真实翻译。

R2 修正版在原项目 M0Probe/build/m331-r2。后端及样本与首包一致。按已有配置顺序选择新文件名，替换代码前检查 systemd 生效限额，运行后分别核对参数、数据库及额度。Windows 55 项离线测试、模拟加载顺序、错误限额拦截、运行参数差异诊断及回滚演练通过。后续执行结果如下。

### M3-3.1 R2 已部署，语义验收未全部通过（2026-12-15）

用户回执确认 55 项隔离测试通过，服务进程与 systemd 上限均为 100000，数据库和启动参数匹配，公网 TLS 鉴权检查通过。6 个 Azure 样本中，银行语境 bank 和 keep our costs down 返回 422，均未重试。河岸语境、音量、跨句、无上下文 4 项译文可接受。银行语境没有展示错误译文，仍未给出正确词义。短语较上次退化，待查原始对齐信息。

北京时间 12 月项目预占从 9986 增至 10385，项目可用 89615。M2 回执累计 2472 + 1624 + 441 + 399 = 4936，未计量响应数为 0，差额仍为 5449。按 F0 200 万字符估算剩余 1995064，仅覆盖计量启用后经本后端记录的用量，未取得 Azure 全资源统计。


### M3-3.2 两项 422 的本地排查（2026-12-15）

上次回执没有 Azure 原始对齐数据，不能据 HTTP 422 推断实际失败原因。已在本机模拟两种拒绝路径，分别为前置 the 和目标名词共用映射、短语内部物主限定词无独立映射。候选改动仅限 selection_translation.py 和 test_selection_translation.py。保留对跨界、邻词共用、漏否定、漏末尾词、非连续和“了那里”等的拒绝。Windows 首轮无效鉴权回环连接中断，改为仅发请求头验证 401，复测 57/57 通过，Python 3.11 语法解析通过。尚未部署或验证真实问题是否解决。

已获准用原来两个固定样本进行一次批量诊断。原项目 M0Probe/build/m331-r2/diagnose332.py 在本机交互登录，只比较完整上下文、目标所在句、独立选区。模拟 1 批 6 项共 232 个 UTF-16 单元，确认阻止二次执行。2026-12 用户回执显示 ALREADY_ATTEMPTED，本次在预占前停止。与上次六样本完成后相比，项目预占 10,617、已计量 5,168，均增加 232，与一次诊断相符。项目剩余 89,383，预占与计量差额仍为 5,449。随后找回首次输出，含 6 条结果和 PROBE_DONE。保留防重复标记，无额外调用。

### M3-3.2 真实对齐离线重放（2026-12-15）

首次诊断确认 bank 在完整上下文中同时对齐“银行”和“了那里”，所在句中对齐“银行”和“了银行”，并非与 the 共用映射。keep our costs down 的 our 和 down 都没有独立映射。旧提取器拒绝不连续区间和覆盖不全的短语。

本地修复仅对单词的两个独占片段允许后段为“了那里”“了这里”或“了”加前段重复，保留前段。keep … down 仅当 keep 对齐“控制”“降低”或“压低”、中间有映射且其余覆盖检查通过时允许 down 完全无映射。仍拒绝冲突、跨界、漏否定和部分覆盖。规则有局限，未验证其他语境的准确率。

四组上下文映射在前一版本本地候选代码均失败，修复后完整上下文分别得到“银行”“控制开支”，所在句分别得到“银行”“控制成本”。独立选区“银行”“降低成本”仅作对照。离线 59/59 通过，Python 3.11 语法解析通过。未部署，未追加真实调用，线上仍为 M3-3.1。

后续真机检查字幕点按与长按、拖柄跨句、PDF 缩放与跨行、扫描件和多栏降级、查询卡下滑关闭、手动继续、旧课程及 Release 诊断菜单隐藏。

### M3-3.2 部署包准备（2026-12-15）

已获准部署并验证 6 组 Azure 样本。原项目 M0Probe/build/m332-release/run.py 使用 M2 登录环境，包标识 58f0fd9063ab。生产目录仅替换 selection_translation.py，保留限额和服务配置。包内离线 59/59 通过。临时目录模拟重启失败回滚、重复验证拦截、额度不足停止、六项预占合计 399 和临时设备清理均通过。待本机交互登录、服务器部署与真实回执，模拟数据不计入线上额度。

### M3-3.2 杭州部署与真实样本复核（2026-12-15）

用户终端回执确认服务器隔离测试 59/59 通过，M332_DEPLOYED、PUBLIC_TLS_AUTH_OK，数据库路径及启动参数一致，内部限额仍为 100,000。已对照原项目 M0Probe/build/m332-release/receipt.txt。六次 Azure 请求均返回 HTTP 200，仅展示选区译文。

| 样本 | 真实译文 | 复核 |
| --- | --- | --- |
| bank（存支票） | 银行 | 原 422 已解决 |
| bank（河边） | 岸 | 词义正确 |
| keep our costs down | 控制开支 | 原 422 已解决 |
| So, you say it out loud. | 所以，你大声说出来。 | 语义可接受 |
| I missed my train. I had to call a taxi. | 我错过了火车。我不得不叫出租车。 | 两句完整 |
| Could you give me a hand? | 你能帮我一把吗？ | 习语正确 |

12 月项目预占 10,617 → 11,016，计量 5,168 → 5,567，各增加 399，剩余 88,984，差额维持 5,449，未计量响应 0。按项目记录估算 F0 剩余 1,994,433，未独立核对 Azure 全资源账单。仅确认这六组后端样本通过，未覆盖其他语境或 iPhone 端到端验收。

### M3-4 双来源词典首版（2026-12-15）

- 复核原项目 M0_SERVICE_READINESS.md 和 verify_azure_dictionary.py。M0 词典实测是既有证据，本次没有新增真实调用。仅沿用已验证的英中查词、规范化词形和译义对。参考 [Azure 请求长度限制](https://learn.microsoft.com/en-us/azure/ai-services/translator/service-limits)，本地按 UTF-16 保守限制查词 100，例句两字段各 100，不截断。
- 字幕、PDF、手动输入使用同一查询卡。点按查词后按选文独立显示 Wiktionary 离线结果和 Azure 在线状态。登录失效、服务异常、限流、未收录分开处理。查例句仅限用户点选可能有例句的义项，每次最多显示三对。保留原有上下文翻译，不自动请求。
- Core/Wiktionary.json 是 9 条真实词条节选，含逐条 oldid，按 https://en.wiktionary.org/w/index.php?oldid= 加版本号追溯 Wiktionary 贡献者。中文节译、义项筛选和 IPA 摘录按 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) 标注。整条匹配，不推断未标注的美音。M0 八项中本地命中 go with、complimentary、come down with、confirmation、concierge，另含 bank、record、schedule、runny nose。a runny nose 不去冠词。词包覆盖有限，后续需扩充。未增加音频、CMUdict、收藏或导出。
- 杭州后端新增 POST /v1/dictionary，复用鉴权、并发闸门、翻译预占与响应计量。部署时需同步 dictionary_lookup.py、azure_translation.py、transcription_http.py 并核对反代路径。当前线上仍为 M3-3.2。
- 本地 Python 离线 65/65 通过，含模拟 Azure 和回环 HTTP。工程静态检查通过。新增 Swift 核心与 hosted 测试尚待云端执行。待验证离线命中、单方失败、双缺词手动翻译、例句错误后保留词义、切换选区防迟到响应、实际 Azure 计量、真机显示。云验证、部署和真实调用另行确认。

### M3-4 第一次云验证通过（2026-12-15）

[GitHub Actions #59](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49493947987/job/152367154157) 在 codex/m3-query 上手动触发一次，attempt 1 成功。提交 [74d1c42](https://github.com/zhangsir56-crypto/English-Translate-App-M0/commit/74d1c42da687cd67f1cf8de5a4d128a7bd0363ff) 仅包含 10 个客户端、词包、工程和测试文件。Xcode 16.4、Swift 6.1.2。SwiftPM 24/24、iOS 18.5 宿主测试 54/54、课程库 UI 回归 3/3，通过未签名 iPhone Release 构建及 XLSX 校验。各套件存在重复用例，不累加为独立测试数。

日志确认词包加载及整条匹配、响应类型及缺字段、只发送选文与手动例句请求、超长及额度不足保护四项均通过。在线响应使用模拟数据。未验证词典真机交互、杭州新接口或真实 Azure 请求，未上传 TestFlight。线上仍为 M3-3.2。

### M3-4 杭州部署准备（2026-12-15）

已获准部署和真实词典验证。原项目 M0Probe/build/m34-release/run.py 使用 M2 本地登录环境。包标识 2ae9f92530e8，基线 M3-3.2。生产目录只新增 dictionary_lookup.py，更新 azure_translation.py 和 transcription_http.py。保持限额 100,000。部署前读取账本，校验服务及文件，安装后检查本机和公网鉴权。限 8 次固定查词（109 个 UTF-16 单元）及至多一次 complimentary 例句，输入合计上限 150，不重试。

包内离线 65/65 通过。临时目录和模拟响应验证重启异常回滚、手动回滚、防重复、额度不足、429 停止、临时设备清理。离线词包匹配 5/8。模拟 124 单元不计入真实用量。等待用户交互登录，未取得部署或真实 API 回执，iPhone 展示另验。

### M3-4 部署成功，首次真实词典验证中断（2026-12-15）

本地 receipt.txt 确认 M34_DEPLOYED LIMIT=100000。go with 返回 HTTP 200，Azure 整条无候选，本地词包命中。complimentary 返回后端 HTTP 502，脚本按约定停止，未发起第 3–8 项或例句。CalledProcessError 来自子进程主动停止。未重新部署，保留 sample.started。

项目预占 11,016 → 11,036，计量 5,567 → 5,574，未计量响应计数 0，剩余 88,964，差额 5,462。新增差额 13，不能据此认定 Azure 实际扣量。离线模拟超时、上游无计量 HTTP 503 均可重现该账本。现有回执不足以确认原因。独立 diagnose341.py 已离线验证超时、上游状态、字段异常及成功路径。待用户另行决定是否单次诊断 complimentary，13 个 UTF-16 单元，未实际调用。

### M3-4 单次 complimentary 诊断通过（2026-12-15）

核对 m34-release/diagnostic-receipt.txt，UPSTREAM_HTTP_200，PARSE_OK SENSES 6 WITH_EXAMPLES 5，耗时 1,379 毫秒，PROBE_DONE。本次通过服务器上的词典函数调用 Azure Lookup，6 个义项中 5 个带例句查询条件。未请求 Examples，未经过 /v1/dictionary HTTP 路由。上次 502 原因未确定，仍需验证该路由及后续样本。

12 月项目计量 5,574 → 5,587，预占 11,036 → 11,049，均增加 13。内部限额 100,000，剩余 88,951，差额 5,462 不变，未计量响应 0。项目记录估算 F0 剩余 1,994,413，未核对 Azure 全资源账单。未追加请求。

### M3-4 剩余样本续测准备（2026-12-15）

已获准从第 2 项 complimentary 开始，通过线上 /v1/dictionary 续测 7 个词条及最多 1 次例句，输入合计最多 143 个 UTF-16 单元。原项目 M0Probe/build/m34-release/resume34.py resume 保留原标记，使用独立防重复标记。离线验证 7 次 102 单元、8 次 117 和 143 单元、502 停止、额度不足、临时设备清理和重复执行拦截。待本机登录，真实结果以 remaining-receipt.txt 为准。

### M3-4 线上查词与例句续测完成（2026-12-15）

对照 m34-release 下 receipt.txt、remaining-receipt.txt 与 Wiktionary.json。续测 7 次 Lookup 和 1 次 Examples 均返回 HTTP 200。首轮第 2 项的 502 本次未复现，原因未确认。下表按每个选区最终成功的响应统计，Wiktionary 按随包 9 条词条整条匹配，不代表在线全站。

| 选区 | Azure 候选数 | 离线词包 |
| --- | ---: | --- |
| go with | 0 | 命中 |
| complimentary | 6 | 命中 |
| come down with | 0 | 命中 |
| a runny nose | 0 | 未命中，包内有 runny nose |
| confirmation | 5 | 命中 |
| concierge | 3 | 命中 |
| keep our costs down | 0 | 未命中 |
| weight off my shoulders | 0 | 未命中 |

Azure 命中 3/8，离线 5/8，合计去重 5/8。两项仅本地命中，三项需手动翻译。续测 7 项查词服务端耗时 208–771 ms，中位数 334 ms。例句 245 ms，返回 3 对，仅回显首对。首例免费赠送的语义正确，中文措辞略生硬。complimentary 候选“自助”“互补”有误导风险，不能作为当前语境的推荐义。未验证后两对例句、真机显示和双缺词的实际手动翻译操作。

续测输入 102 + 18 = 120 个 UTF-16 单元，预占与计量各增加 120。12 月项目预占 11,169 / 100,000，剩余 88,831，累计计量 5,707，未计量响应 0，差额 5,462 不变。按项目记录估算 F0 剩余 1,994,293，未独立查 Azure 账单。未追加请求。建议后续保留原选文并明确标注可选的去冠词本地匹配，区分词典候选与上下文译文。

### M3-4.1 离线词典扩充与相关词条（2026-12-15）

本地实现，尚未云构建或上机。查询卡保留原文、上下文和原有手动翻译入口。仅点按查词时后台打开只读 SQLite，先按原拼写，再按小写查完整词条，对未知的短全大写缩写限制降为小写。完整结果优先，未命中才尝试唯一词形、有限的冠词省略和明确列出的短语结构。不进行编辑距离猜测、任意删词或连锁改写。原文仍发给 Azure，相关词头不会触发额外请求。保留原始词典 IPA 并标明是词头读音。

学习体验：按原文长按可以减少手动重选，并看出表面词形与词典词头的关系。冠词、否定、时态或宾语可能改变含义，近形词也可能完全不同。相关结果显示“相关词条”、实际词头和匹配理由，不替代选区译文。a few / few、a little / little、complimentary / complementary 各自独立。saw 可能是 see 的过去式，界面另提示独立词义。保守规则会漏掉未收录的变体。先保留不确定性，后续按真实误匹配补充词条和测试。

原 8 项的本地数据核对：5 项整条命中。另有 a runny nose → runny nose（冠词），weight off my shoulders → weight off someone's shoulders（物主代词），keep our costs down → keep down（仅相关动词，不包含成本宾语）。后两种按特定模板支持，不能据此推断整体准确率。Windows 上用 Python 检查了词头和参考词条，实际 Swift 匹配、UI 和真机均待验证。

词包 Core/English.sqlite 为 6,594,560 字节，72,988 个独立词头（其中 15,813 个含空格），另有 19,389 个唯一原形索引。4,258 个词头有美式 IPA，35,861 个词头至少一项缺少可识别的词性。未经逐条人工校对，粗略释义和少见义可能排在前面。Core/Wiktionary.json 是 60 个带固定英文版修订号的优先词条的构建输入，不再单独打包。原始全量下载和中间文件保留在本机 build/m341，不随 App 或 Git 发布。

来源：[中文维基词典贡献者](https://zh.wiktionary.org/) 经 Kaikki / Wiktextract 提取的 [英語分包](https://kaikki.org/zhwiktionary/%E8%8B%B1%E8%AA%9E/index.html) 和 [英语分包](https://kaikki.org/zhwiktionary/%E8%8B%B1%E8%AF%AD/index.html)，2026-12-01 快照，2026-12-13 提取。原数据按词条链接，英文精选按 oldid 链接。中文释义筛选、简化、节译、词形整理，词典改编内容按 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) 标注。M4 的保存和导出另验。下载页已标注分包将来会停用，刷新版本时要重新核对数据源、哈希与结构。

在 M0Probe 下以 Windows Python 运行 `python -X utf8 -B build_wiktionary.py build/m341/snapshot build/m341/rebuilt.sqlite`，输入为两分包页面的 JSONL（依次存为 en1.jsonl、en2.jsonl），输出须为新路径。输入 SHA-256 固化在脚本。当前包 SHA-256 为 6d29f89a5a0fb7423eefe78947cbe7ab352eb4b58b073f7991d155ecc958cc38。

验证：两分包共 97,428 条 JSON 记录解析成功。SQLite integrity_check、词形指向、释义 JSON、工程资源归属及静态检查通过。Windows Python 热缓存下循环 1,000 次打开只读连接、按 8 组选区及预设候选查索引、解码释义及关闭连接，中位 0.25 ms、P95 0.48 ms。未计入 Swift 匹配、界面渲染或网络。新增 XCTest 尚未执行。未调用真实 Azure、未改服务器、未上传 TestFlight。

### M3-4.1 云验证与拖动测试修复（2026-12-16）

[#60](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49514360730/job/152437035320) 的核心和宿主测试通过。LibraryUITests.swift:104 等待拖动后高亮超时。日志显示旧读数 cue-104-drawn-104-previewed 被重复定位，期望索引 105 时后续读取已到 107。多次跨进程读取可能错过 5 秒窗口，未发现词包导致失败的证据。

[c05141e](https://github.com/zhangsir56-crypto/English-Translate-App-M0/commit/c05141e47c2b86b1beb51775ecef9e35d20ea885) 仅修改 UI 测试。从同一快照核对播放秒数、诊断标签与实际着色，保留拖动预览和连续两句断言，每句仍限 9 秒。诊断控件可点击性改在两句验证后单独检查。

[#61](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49691868075/job/153067342564) 一次通过。SwiftPM 27/27，iOS 18.5 宿主 57/57，UI 3/3，拖动用例 39.127 秒。词包 72,988 个词头、19,389 条词形索引，哈希与本地一致。完整匹配、词形、相关短语保留原文、防误匹配、缺字段测试通过。未签名 Release 构建及 XLSX 校验通过。未上传 TestFlight，真机体验待验。

### M3-5 CMUdict 本地美式音标（2026-12-16）

基于 #61 的 c05141e，在独立工作副本实现。数据来自原项目 M0Probe/build/cmudict 下的 cmudict.dict 和 LICENSE。两份输入的 SHA-256 固定在 build_cmudict.py。原项目与 M3 副本同级时，在 M3 的 M0Probe 下运行 `python -X utf8 -B build_cmudict.py "..\..\English-Translate-App\M0Probe\build\cmudict" build/cmudict-rebuilt.sqlite`，输出需为新文件。索引保留原音素及变体顺序、源文件摘要和完整版权、许可与免责文本。Core/CMUdict.sqlite 随 Xcode 与 SwiftPM 分发，6,406,144 字节，SHA-256 a84602b50833a141e41040e53298d830ee0e62d9ae0e6720f66bbe27035c1084。

单词点按查词后，后台独立按选词查询，不依赖 Azure 或释义是否返回。只归一化大小写、首尾空白及部分撇号和连字符。词典原音标继续归属原词条，本地换算结果另标「本地音标 · CMUdict」。children 保留自身读音。短语不拼音，不借用相关词头。重复读音合并，多个候选不推断词性。大小写同形词、缩写和特殊名字可能需要人工判断。M0 两个手工断音节的样本扩展为全库规则换算，按常见英语音节起始辅音组合放置重音标记，保留重音数量。音节边界属于估计，未逐词听审。

Windows 本地验证：126,052 个词头，135,166 条原始发音全量回读一致，8,445 个词头有多个不同读音。11 组正反例通过，含 complimentary、record、read、children、弱读及缺词。现有词库按不含空格的 57,175 个词头小写匹配，原有 4,057 个美式 IPA，另补 13,246 个，合计 17,303 个。Windows Python 1,000 次只读打开、查询、解码、关闭，中位 1.22 ms，P95 2.55 ms。无真机性能结论。

工程静态检查通过。已添加 4 个 XCTest，待云端编译和运行。真机待查多读音可读性、断网、切换选区、来源与许可展开。未部署、未调用真实 API、未上传 TestFlight。

## M3-5 第一次云验证 · 2026-12-16

[Actions #62](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49703183373) · codex/m3-query · 2028a338eab8a9d0d0770d1cfcab0f07512a7a83 · attempt 1

- 工程、两库 SHA-256 和 XLSX 校验器自检通过。CMUdict 126052 词头、135166 条读音、8445 个多读音词头。模拟器 Debug 包已复制 CMUdict.sqlite。
- SwiftPM 31/31、iOS 18.5 托管 61/61，新增 4 项音标用例在两套环境均通过。UI 3/3，含 testPlayingSliderDragContinuesHighlighting。
- GitHub 注释确认作业超过 30 分钟上限。UI 步骤约 21 分钟，未签名 iPhone Release 构建被取消，后续 XLSX 产物校验跳过。整体未通过。建议单独把作业上限调至 45 分钟再验证。
- 未复跑、未部署、未调用真实服务、未上传 TestFlight。真机显示待复核。

## M3-5 第二次云验证 · 2026-12-16

[Actions #63](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49708667515) · codex/m3-query · 6e71048cf38e5f8a68022cb027ad44ed48147c35 · attempt 1

- 相对 #62 仅将 verify 作业上限从 30 调到 45 分钟，保留全部测试。工程检查、词库哈希、XLSX 校验器自检及 SwiftPM 31/31 通过。4 个音标用例在两套环境均通过。
- iOS 18.5 托管测试 60/61，退出码 65。SampleImportTests.swift:128 的 testGeneratedMP4ImportsVideoAndSeeksWhilePaused 在就绪断言失败。MP4 导入记录为 986.2 秒、8524386 字节，后续定位及暂停断言未报错。现有日志无法区分 .unknown 和 .failed。建议补充状态与错误诊断，保留就绪及定位断言。
- UI、Release 和 XLSX 产物校验跳过。未触发第三次验证，未部署或上传 TestFlight。

## M3-5 第三次云验证 · 2026-12-16

[Actions #64](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49711628255) · codex/m3-query · 087c316722718eb58ade587d225971357bbda5b6 · attempt 1 · success

- 仅改 SampleImportTests.swift。使用单调时钟设置就绪期限，MP4 上限 30 秒，MP3 保持 10 秒。记录状态、等待时长和错误，检查播放项身份，保留定位精度、暂停及倍速断言。正式播放器未改。
- 本地 UTF-8 工程及差异检查通过。云端 SwiftPM 31/31、iOS 18.5 托管 61/61、UI 3/3，两套音标测试及拖动高亮回归通过。未签名 iPhone Release 构建和合成 XLSX XML、文本校验通过。
- MP4 就绪 0.939 秒，error=nil，导入及暂停定位用例 1.619 秒通过。两次 MP3 就绪分别 0.104、0.101 秒。未复现 #63，未覆盖超过 10 秒的慢加载，无法据此确定上次失败原因。
- 未调用真实 API、部署或上传 TestFlight。真机音标显示及离线体验待复核。

## M3-6 美式发音 · 2026-12-16

基于 codex/m3-query 的 087c316。字幕、PDF、手动选文共用查询卡。打开和关闭沿用课程暂停逻辑，不自动续播。无录音及麦克风权限。

### 来源和行为

- 真人入口精确匹配选文，忽略大小写和首尾空白，不沿用词典候选词形。M0 八项中目前仅 complimentary 有已核对原件并随包提供的美音，其余七项提示未收录。点按播放本地 WAV，只有主动打开署名链接才访问 Commons。
- [Wiktionary](https://en.wiktionary.org/w/index.php?title=complimentary&oldid=93685851) · [Commons 原件](https://commons.wikimedia.org/wiki/File:En-us-complimentary.ogg) · DroEsperanto。文件页写明美国英语母语者及作者公有领域声明，保留原件内 CC BY（未注明版本）及格式转换说明。M0 OGG SHA-256 为 5153a4d80a81e0b681797bc11455e5a5a97a7ea4ef974481d3b7093745914c5e。M0 已转码的 WAV 为 44.1 kHz、16 位、单声道、1.5 秒，SHA-256 为 b8c0515b248311fb86dde1bb6df20e9a5dff4b7610e670ae0024f66edaed387c。此处不扩展至收藏或导出授权。
- Azure 仅主动点选时发送英文选文本身，最多 100 字符，支持常用标点。沿用 M0 的 en-US-JennyNeural 和 [Speech REST](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/rest-text-to-speech) 24 kHz 单声道 16 位 PCM WAV。成功时仅保留在本次查询内存，编辑和关闭清除。请求发出后取消仍可能计量。长句或多词另提供系统 en-US 默认语速。
- 真人和 Azure 共用独立于课程的五档发音速度，默认 1×。切换来源停止上一段，取消后丢弃迟到的响应。关闭、编辑、音频中断、离开前台及耳机拔出时停止。

### 后端及费用边界

POST /v1/pronunciation 沿用设备 Bearer 鉴权，单独限制 1 个在途合成请求。未配置 --tts-quota-chars 时默认关闭。启用需要已有 Speech 凭据和独立正整数上限，按北京时间自然月在 tts_usage 预占输入字符，失败保留预占，不重试，不扣 Translator 或转写额度。预占仅供项目限流，实际额度以 Azure 资源计量为准。响应 no-store，不落盘。部署前核对线上 transcription_http.py 与本地既有差异、pronunciation.py、反代路径及额度，避免覆盖其他项目。

### 验证边界

- 本地检查通过。两库、录音摘要和帧数、104 个 PBX 对象和 27 个 Swift 文件引用、git diff --check。
- Python 离线回归 71/71，含新增 6 项模拟或回环测试，覆盖未绑定、语音禁用、限流、额度隔离、跨月、输入校验、截断 WAV 和上游异常。未使用真实凭据和服务。
- 新增 3 项 iOS 托管测试已在 #65 通过。首轮云验证仅提交 iOS、资源和工程检查，执行原 45 分钟工作流。后端部署、真实 Azure 及 TestFlight 单独确认。
- 真机待验。断网播放 complimentary，核对其他七项缺录音及离线提示。联网同词合成，记录首次起播、五档时长与音高、重复播放不重复合成、切源及取消、系统句子朗读、耳机和锁屏、字幕/PDF 关闭后保持暂停。

## M3-6 第一次云验证 · 2026-12-16

[Actions #65](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49727538130) · codex/m3-query · 162601873b065eee6a91c649da620ad0dbf36e78 · attempt 1 · success

- SwiftPM 31/31，iOS 18.5 托管 64/64（含 3 个新增测试），UI 3/3。MP4 就绪 0.534 秒，暂停定位及拖动高亮回归通过。未签名 iPhone Release 构建和 XLSX 产物校验通过。
- complimentary 真人录音 44.1 kHz 单声道、1.5 秒，Debug 模拟器和 Release-iphoneos 资源复制记录均已核对。新增测试覆盖随包读取、精确匹配及五档速率配置、输入边界及停止状态、模拟接口只发送选文和响应校验。
- 未部署后端、未调用真实 Azure、未上传 TestFlight。模拟器出现 FactoryInstall error 5 提示，系统语音可用性、真人与合成实播、五档音高及切源等仍待真机验证。

## M3-6 部署准备与单次试听 · 2026-12-16

- 原项目 M0Probe/build/m36-release/run.py，沿用 build/m2-sftp-venv。部署前本机 TLS 空请求确认 /v1/dictionary 返回 401，/v1/pronunciation 返回 404。未登录服务器，尚无部署或真实合成回执。
- 授权范围为 Speech 独立月预占上限 13 字符，仅 en-US-JennyNeural 合成 complimentary 一次。先确认 Speech F0 及余额，输入 F0 后本机登录。部署按 M3-4 运行文件摘要校验，替换 transcription_http.py，增加 pronunciation.py 和单服务启动参数，原 Translator 上限 100000 不变。仅在公网鉴权成功及输入 TTS13 后向本机回环服务发一次真实合成。服务端 sample.started 防重，失败不自动重试。R 仅从内存重播，退出后不保留合成音频。
- 本机隔离测试 71/71。模拟成功与上游 429、预占和临时设备删除、拒绝重复请求、配置变更、主动回滚及重启失败回滚、内存复听和回执过滤均通过。Windows 模拟未实际运行 Linux systemd。真实结果待检查 receipt.txt 及用户听感。

## M3-6 部署实测及词首缺失排查 · 2026-12-16

- 依据原项目 build/m36-release/receipt.txt，M36_DEPLOYED，DB_MATCH 与 ARGV_MATCH 均为 True，临时设备已清理。Translator 预占 11169、计量 5707 不变。项目 TTS 预占从 0 增至 13，上限 13，12 月项目剩余 0。该数字不代表 Azure 资源总额度。
- 本机回环接口 HTTP 200，用时 1050 毫秒，JennyNeural WAV 为 91244 字节、1.9 秒，SHA-256 为 1f0a5d0ed7c3969989b42104325143f3db0829af045266bd0fdd2ab4fd8e759d。用户反馈真人清楚自然，合成只听到 mentary。真人桌面试听通过，合成首次听感未通过。长度与历史两份 M0 WAV 相同，摘要不同。原始合成音频仅在试听进程内存保留。
- 新增 build/m36-release/compare_offline.py 仅使用 M0 既有家宽 WAV，比较分开播放、固定 24 kHz 合并播放、单独加静音播放。模拟校验每段 Azure 的 45600 个采样点相同，不证明本次合成内容完整。对照结果见下文。未增加限额、重发请求或改动线上服务。

### 蓝牙重听复核

用户使用蓝牙设备，在原窗口按 R 后 Azure 完整。原脚本重复使用同一内存 WAV，说明合成与传输保留了词首。首次截音更可能与本机播放链路有关，不能区分 Windows 音频切换与蓝牙设备起播延迟。
本机 run.py 已改用单次 24 kHz 播放，前置 1 秒静音、真人后间隔 1 秒，原样播放同一合成 PCM 两次。模拟验证一次请求、两轮重听的 PCM 完整一致。未改动运行中的原窗口、后端或 iOS 代码。

用户确认 M0 历史录音的离线对照 A（原方式）、B（统一采样率连续播放）、C（单独加静音）三组播放均完整。原方式也未复现截音，无法确认根因或缓冲的改善幅度。暂不调整 iOS 播放逻辑，真机需复核蓝牙空闲后首次起播、切源和五档倍速。此次无新增合成请求。

## M3-7 真机集成验收 · 2026-12-16

- [内部上传 #16](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49736792943) 一次成功。codex/m3-query 的 29a182d9ad2edb12d987a5dcfb1462f3273f253a 与 #65 仅差 CFBundleVersion 16 和手动上传的分支条件。codex/m1-cloud 仍为 4e2a884。归档版本 0.1（16），内部测试限定，日志显示 Upload succeeded，Apple 处理和实际安装单独确认。App Store Connect 警告本次使用 iOS 26.5 SDK，2027 年 4 月起上传需要 Xcode 27 和 iOS 27 SDK 或更高版本。
- 原项目 M0Probe/build/m37-release/quota.py 支持 check、audit、enable、restore。模拟验证改额、幂等、恢复、配置漂移拒绝及重启失败回滚。receipt.txt 实际回执 M37_LIMIT_OK 113，DB_MATCH、ARGV_MATCH 均 True，活动任务 0，TTS 已预占 13，启用时剩余 100；Translator 上限 100000、预占 11169、计量 5707 未变。项目限额不代表 Azure 资源账单。脚本不发合成请求，验收后需复核长期限额。
- [真机验收单](M3_7_DEVICE.md) 和原项目 test-data/M3-7 下的 PDF 样本。8 页英文 PDF 已提取文本逐页比对，前六组与 M3-3.2 样本一致。另验证双栏、图片页、锁定和损坏输入结构。未代替 PDFKit 真机体验或真机合成验证。

第一轮 A1～A5 用户真机反馈均正常，已通过。A3 在 PDF 内长按选中单词后点课程右上角「查询」，字幕另支持长按菜单「查询选文」。第二轮 B1～B6 用户真机反馈翻译结果均正常，六组翻译通过。B6 系统 en-US 朗读真机通过，B7～B11 用户反馈均正常，第二轮通过。

C1 页尾选区问题（0.1 构建 16）。用户报告长按复制 PDF 页尾文字，最后一个句点、逗号、问号或字母难以单独选全，继续拖动会带入下一页开头。独立于 B11 字幕验收，需分别复核选区高亮、复制粘贴和查询预览。

### C1 页尾选区修复及云验证

用户确认拖动选区即出现漏字或越界。采用起始页优先、可恢复跨页。选区稳定约 450 毫秒后检查，复制或查询时也会检查。连续选文仅缺页尾一个标点或相邻字母时补全，单词默认保留原范围。连续两页从下一页开头接入时可点「保留跨页」恢复，再点「选至页尾」切回。跨页查询先手动核对，不推断上下文。页脚、多栏、非连续选区或缺多个字符不保证自动补全。
[云验证 #66](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49768972658) · 95d665c5136686eade3bb1c40b8ede2190260dfc · attempt 1 成功。SwiftPM 31/31、iOS 18.5 托管 66/66、UI 3/3，未签名 Release 与 XLSX 校验通过。两项新增页尾测试和既有 PDF 页码、跨页降级、多栏判断均通过。未上传新 TestFlight，未调用真实 API。0.1（16）不含本次修改。原项目 test-data/M3-7/M3-7-PageEnd.pdf 共 5 页，末尾文字已逐页核对。待新版本执行 M3_7_DEVICE.md 的 C1a～C1e，验证拖动、高亮和系统剪贴板。

### M3-7 内部上传 0.1（17） · 2026-12-17

[内部上传 #17](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49960461840/attempts/2) · codex/m3-query · c5ab5f8add4e7452390a48da3f4bb523203181bd。相对 #66 的 95d665c 仅修改 CFBundleVersion。第一次因 GitHub 未分配 macOS 运行器取消，无执行步骤。第二次调度于北京时间 10:55:49 收到 Upload succeeded，实际仅上传一次。归档 0.1（17），Apple 处理中，尚未核实安装。SDK 26.5 的后续升级警告未阻断。未部署或调整线上额度。
A、B 保留 16 版结果。C1～C5 待 17 版真机验收，重点是页尾字母、标点、保留跨页和剪贴板。原项目 test-data/M3-7/M3-7-C1-C3-17.zip 内含 PageEnd、Layout、Locked、Broken 四份样本，已校验压缩包及原文件一致性。

## PDF 向下拖选专项复测 · 2026-12-17

用户确认 0.1（17）C1～C5 均正常。新增需求为长按后拖动选区末端，靠近阅读区下沿时滚动并继续选字，不必预先把目标句子全放进屏幕。保留普通误跨页保护，主动滚动跨页默认保留原选区。修改 LearningView、LessonQuery、TimelineTests。D1～D3 见 M3_7_DEVICE.md。[云验证 #67](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49987238959) 一次通过，提交 f213a164879597774b24157e07ddd1095baabb0b。SwiftPM 31/31、iOS 18.5 托管 67/67、UI 3/3，未签名 Release 和 XLSX 校验通过。新增滚动条件测试及主动跨页保留、页尾补全回归通过。模拟器仍有 FactoryInstall 提示。云验证后本地仅将 App 构建号从 17 调至 18，未上传 TestFlight。持续按压、拖动手柄和手势冲突需真机复测。

### M3-7 内部上传 0.1（18） · 2026-12-17

[上传 #18](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/49990469325) 一次成功。codex/m3-query 提交 4b3f435c7659957f81d80023c4d50373c6e4aac4 相对 #67 只改构建号。归档 0.1（18），北京时间 14:18:37 收到 Upload succeeded，Apple 处理中。iOS 26.5 SDK 警告涉及 2027 年 4 月起的新要求，本次未被阻止。可安装状态与 D1～D3 手势复测待确认。
