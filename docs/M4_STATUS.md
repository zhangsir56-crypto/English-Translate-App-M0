# M4 开发与验收记录

当前阶段 **M4-8 已启动，TestFlight 0.1（24）本地准备完成**。接手先读 [独立会话交接第九节](M4_SESSION_HANDOFF.md#九m4-分阶段开发计划固定执行顺序)。下一步见 [M4-8 真机验收单](M4_8_DEVICE.md)。M4-5、M4-6 的真机清单仍保留。

## 2026-12-30 · M4-8 本地准备

以 #85 的 6136af4 为应用基线，M0Probe 仅调整构建号。上次成功上传为 [0.1（23）](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51524817840)。候选号 24 尚待 App Store Connect 核实。内部上传工作流改为仅允许手动从 M4 分支运行，增加生产 APNs 权限和归档版本一致性检查。GitHub 查询七项签名配置名称返回 403，配置是否齐全和有效仍待验证。

本地工作流静态检查、工程检查（146 个 PBX 对象、46 个 Swift 引用）、107 项离线测试及两组 XLSX 自检通过。本轮未推送、未运行 Xcode 或云验证、未签名上传、未真机验收。后续结果按[验收单](M4_8_DEVICE.md)分项记录。

## 2026-12-30 · M4-7 Antigravity 整合版云验证通过

[整合版云验证 #85](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52663390416) 对应 6136af44614132a090850a1c013cc63eeffb28b3，包含合并提交 63b7190，App 源码与 1f28740 一致。首次因 GitHub macOS ARM64 运行器容量不足未获调度。同一运行[第二次尝试](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52663390416/job/162984922670)的 17 个步骤均成功。

核心 49 项、iOS 18.5 宿主 119 项、UI 3 项零失败。宿主含 6 项 ima 模拟测试，与核心有重复用例。UI 日志确认收藏保存、编辑、删除取消、ima 页开关以及 Markdown、Excel、PDF 切换。无签名 iPhone Release 构建成功。独立合成 XLSX 1000 行，含表头 13013 个文本单元格逐格匹配、零公式。LessonTests.swift 619、620 行仍有原有并发警告。

模拟器 60 课、1000 条收藏测试耗时 2.959 秒。列表读取 152 毫秒，搜索及相关断言 4.54 毫秒，快照与导出行准备 211 毫秒。CSV 19.79 毫秒（207798 字节），Markdown 45.59 毫秒（459516 字节），XLSX 62.15 毫秒（57603 字节），PDF 2.103 秒（1429278 字节）。单次测量不用于判定 UI 改动带来的性能变化。

仍待真机核对视觉布局、来源跳转、深浅主题、大字号、VoiceOver、实际文件打开和分享、ima 编辑与恢复、媒体容量、内存及电量。保留既有许可限制。本轮未调用真实 ima，未启动 M4-8、上传 TestFlight 或合并 main。

## 2026-12-29 · M4-7 Antigravity UI 本地整合

本地合并提交 63b7190 保留父提交 b062f2e 与 [1f28740](https://github.com/zhangsir56-crypto/English-Translate-App-M0/commit/1f2874038c303a1baa8698ed50234ac70efd721f)。双方基于 81e38f9，前者补充 #83 验收文档，后者修改 AppTheme、LearningView、Readers、VocabularyCapture、VocabularyView、VocabularyExportSheet、IMAView。合并无冲突，M0Probe 与 .github 和来源提交完全一致。

本地核对 7 个文件的语法及原有无障碍标识，工程静态检查、107 项 Python 回归、两项 XLSX 自检和 git diff --check 通过。#83 仅覆盖整合前版本。待授权推送及整合版云验证，重点检查 SwiftUI 编译、收藏保存及编辑、删除取消、导出格式切换、ima 页面开关和容量回归。真机另验来源提示、深浅主题、系统字号、VoiceOver 和分享。仍处于 M4-7。

## 2026-12-28 · M4-7 云验证通过

[云验证 #83](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52251268472) 已核对提交 81e38f9f8092ef2736253952724a7fb343a99860。首次调度因 GitHub 托管 macOS ARM64 运行器容量不足取消，未执行步骤。同一运行[第 2 次尝试](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52251268472/job/161591178803)全部 17 步通过，无源码变更。未部署、调用真实业务 API、合并 main 或上传 TestFlight。

Xcode 16.4、Swift 6.1.2 下核心 49 项、iOS 18.5 模拟器宿主 119 项、UI 3 项零失败，核心和宿主有重叠。无签名 iPhone Release 构建成功。另一个合成 Excel 样本 1000 行、13013 个文本单元格逐格匹配、零公式。LessonTests.swift 619、620 行仍有既有并发警告。

testSixtyLessonsAndThousandFavoritesAcrossExports 用时 3.590 秒。临时数据库 60 课、1000 条自写收藏，单课 17 条检查、全量顺序、原文和译文筛选及离线 ima 预览通过。列表读取约 229 毫秒，搜索与相关断言约 5.54 毫秒，读取两种范围快照及准备导出行约 280 毫秒。

| 格式 | 生成毫秒 | 字节 |
|---|---:|---:|
| CSV | 20.37 | 207798 |
| Markdown | 69.43 | 459516 |
| XLSX | 88.56 | 57603 |
| PDF | 2485.99 | 1429278 |

以上为模拟器单次合成测试，未测真实媒体、文件打开、系统分享、峰值内存、电量及冷启动。云验证已完成，仍需核对 Antigravity UI 交付、许可和真机清单。M4-8 未启动。

## 2026-12-28 · M4-7 本地性能与回归

- 基于 bbf6a2f。VocabularyReader 在非主线程的异步读取中创建独立 SwiftData 上下文，返回轻量列表或已冻结的导出快照。退出页面取消读取。辅助功能字号下四格式选择改用菜单。保留原有写入串行化、导出和 ima 入口。
- 新增 testSixtyLessonsAndThousandFavoritesAcrossExports，使用临时磁盘数据库、60 条课程和 1000 条自写收藏，验证列表、原文和译文搜索、单课 17 条与全量排序、四格式生成及离线 ima 预览。记录 M47 耗时与输出字节数。未生成真实媒体，不能代替约 900 MB 媒体的设备测试。
- 工程检查通过，146 个对象、46 个 Swift 引用。5 个 Swift 文件语法解析通过。首次 Python 回归 test_authenticated_wav 在本机环回连接发生 WinError 10053，未改测试，单项复测和完整 107 项回归均通过。两项 XLSX 自检通过。
- 许可规则复核见 M4_CONTENT_LICENSES.md。GitHub 搜索 m4 和 antigravity 分支未找到 M4 UI 交付，未混入旧 UI 分支。整合前复核 VocabularyView、VocabularyExportSheet 和入口标识。若 UI 单独交付，以实际分支或补丁为准。
- 待单独授权 M4-7 云验证，查看 M47 指标和 M1～M3 回归。iPhone 13 / iOS 18 待验冷启动、搜索及导出时播放响应、峰值内存、电量、临时空间回收、存储占用与手动删除、深浅主题、大字号、VoiceOver、通知跳转、旧课升级及 ima 编辑和中断恢复。未关闭交付阻塞，未进入 M4-8。

## 2026-12-28 · M4-6 修复版通过

[云验证 #82](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52243382857) 对应 bbf6a2f80e0b53bdf9dd8391e6cda7d4043764dc，已核对 M0Probe 和 .github 与 e49f611 一致。首次调度因 macOS ARM64 容量不足，未获运行器，未执行测试。同一运行[第 2 次尝试](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52243382857/job/161565200338)全部 17 步成功。

核心 49 项、iOS 18.5 宿主 118 项、UI 3 项均零失败，核心与宿主部分重叠。6 项 ima 用例含 testSingleLineReadbackRequiresExactContentAndOldPrefix 均通过。无签名 iPhone Release 构建成功。千行 XLSX 13013 个文本单元格完全一致、零公式。LessonTests.swift 619、620 行原有并发警告仍在。未访问真实 ima 或发布。#82 不覆盖后续 M4-7 改动。

## 2026-12-25 · M4-6 真实个人测试库续办通过

本机 Windows 验收工具于 16:59:52 写入 passed 回执。沿用首次创建的自写样本笔记，核对库内同名条目唯一且媒体关联原笔记，向同一笔记追加第二条。membership、old_preserved、one_append 均为 true。首次回读标题、批次标记及实测格式正文重算的 SHA-256 与追加前保存的摘要一致。追加后回读验证旧正文摘要未变，新增批次标记只出现一次，第二条正文匹配。无需重跑或重建。回执与凭据不纳入 Git。

本次为独立 Windows 工具的真实接口验证。#81 验证的是 5b4a5c0，未覆盖 e49f611。下一步待授权推送修复并运行一次云验证。仍需在 ima 客户端核实排版和可编辑性，在 iPhone 验证授权、选库、取消、追加及中断恢复。未进入 M4-7。

## 2026-12-25 · M4-6 首次真实回读与本地兼容修复

Windows 个人测试库验收已创建自写测试笔记。首次回执停在 created，尚未入库或追加。只读核对确认批次标记一次、标题一致，正文 81 字符回读为 73 字符。差异仅为开头的 `1. ` 和 5 个换行被省略。

- 本机验收工具只对该旧样本接受实测的精确形式，保留原笔记和回执继续，不再新建。新样本和 App 改用“第 1 条”编号。App 对预期正文额外计算仅移除换行的摘要，回读仍逐摘要核对，不对旧正文放宽要求。
- 离线复现已通过，连续两次模拟续办仅入库及追加各一次，5 项异常文本均拒绝。Swift 语法解析通过。#81 未覆盖该修复，新增 Swift 测试待原生运行。下一步核对真实续办回执、客户端排版与可编辑性。不要重置回执。

## 2026-12-25 · M4-6 云验证通过

已按授权推送 5b4a5c052ef201546e750a4494a59dcb3a7ef1d4 至 codex/m4-vocabulary，手动触发一次[云验证 #81](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51750412164)。[任务日志](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51750412164/job/159981789209)已核对完整提交号，17 步成功，无重跑。未合并 main、上传 TestFlight 或启动 M4-7。

- 核心 49 项、iOS 18.5 宿主 117 项、UI 3 项均零失败，核心与宿主含重复用例。5 项 IMAIntegrationTests 全部成功。UI 确认进入和关闭 ima 页。无签名 iPhone Release 构建成功。千行 XLSX 13013 个文本单元格逐格一致、零公式。LessonTests.swift 619 和 620 行原有并发警告仍在。
- 已按用户要求安排个人库验收。独立 Windows 接口验收入口位于本机 M0Probe/build/ima-m46/Start-M46.cmd，不随 Git 发布。仅用自写样本创建一篇新的测试笔记并追加一次。凭据仅由本人在本机终端输入，不记录、不回传。离线模拟取消、正常写入及三种回包丢失均通过。不要删除本机回执或重跑旧脚本。
- 本次 CI 未使用真实 ima。真实 API 回执、客户端可编辑性和 iPhone 端到端仍须分别核对，不能以 Windows 工具代替 iOS 验收。

## 2026-12-25 · M4-6 ima 本地开发

基线 669fc31，独立分支 codex/m4-vocabulary。未推送、未触发云验证、未读取用户凭据或访问真实个人库。#80 只覆盖 M4-5。

- VocabularyExportSheet 与 IMAView 共用同一批收藏快照。选范围后可以直接写入 ima，也可以先导出 PDF。上传另行逐课确认，预览范围、被排除的字段、来源、目标和正文，取消不发送写请求。关联短句仅用已有的选区上下文。许可边界见 [字段记录](M4_CONTENT_LICENSES.md)。
- IMAClient 按[腾讯 v1.1.9 公开参考包](https://app-dl.ima.qq.com/skills/ima-skills-1.1.9.zip)的 notes 和 knowledge-base 接口实现。只向 ima.qq.com 发 HTTPS 请求，禁止重定向。Client ID 与 API Key 由本人在手机输入。钥匙串按 Client ID 隔离，仅本机解锁可用。断开删除该密钥，保留最近账号提示及回执用于恢复。可添加列表不证明私有性，用户需确认目标是私人库。当前版本兼容性、账号限额和费用仍须实测前核实。
- IMAWriter 在每个写操作前持久化批次、目标、摘要和阶段，不保存正文。新建后按笔记 ID 入库，追加前核对所选媒体对应的笔记并读取旧正文。回读检查库内目标、批次标记只出现一次、前文和新正文摘要。回读规范化换行与首尾空白。用户并发编辑、Markdown 转换或同步延迟都可能使结果未明。
- 每个账号保留最近一份回执。未知结果只回读，创建回包丢失时搜索批次标记，唯一匹配并校验后须由用户确认继续入库。已明确拒绝入库可只补该步骤。无法消除歧义时阻止该账号再次写入，需人工核实。重新打开导出会产生新快照，已成功的历史导出不会永久去重。
- 本机工程静态检查通过（146 个对象、46 个 Swift 文件），8 个变更 Swift 文件通过 Tree-sitter 语法解析，107 项既有 Python 回归和 2 项 XLSX 自检通过。没有 Swift 编译器或 Xcode，以上不证明新增功能运行成功。
- 已添加 IMAIntegrationTests 5 项纯模拟用例，覆盖鉴权、分页、子文件夹、超限、回执失败、重复提交、分步重试、三种写入回包丢失、旧文变更和重复正文。扩展 VocabularyExportTests 与 UI 开关页面路径。均待授权云验证，测试不应连接真实账号。
- 真实验收须另获授权。用自写样本选择私人测试库，覆盖新建可编辑笔记、同名目标、已有与缺失关联短句、追加保留旧文且不另建、取消、无权限、空库、断网与强退恢复。核对实际标题、纯文本换行、批次一次和无额外笔记。不得直接运行历史写入脚本。

## 2026-12-25 · M4-5 云验证通过

按授权推送 e059c1698fb82ab3213c15fca44938ddf9d4fcce 至 codex/m4-vocabulary，手动触发一次[云验证 #80](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51743100838)。核对[任务日志](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51743100838/job/159958423344)的完整提交号和 17 个成功步骤，无重跑。本次授权已执行完毕，结果仅在本地补记。未合并 main、上传 TestFlight 或启动 M4-6。

- 核心 49 项、iOS 18.5 宿主 112 项、UI 3 项全部零失败，核心与宿主有重复用例。无签名 iPhone Release 构建成功。LessonTests.swift 第 619、620 行仍有原有并发警告。
- XLSXProbeTests 5 项通过，覆盖无效路径、PDFKit 跨页重开和 300 处标记计数、四格式分享文件隔离与释放清理、超限拒绝、千行文本写入。正式写入代码生成的合成 XLSX 共 1000 行、13 列，含表头 13013 个文本单元格，逐格一致，零公式。
- 云端没有用 Excel 打开工作簿。PDF 字形、换行和视觉布局仍须查看。系统分享面板、实际存储、取消与失败重试仍按下方真机清单验收。

## 2026-12-25 · M4-5 本地开发

从 f296272 恢复，沿用 M4-4 的范围、时间顺序、13 字段快照和逐课许可。四种格式均支持存储到文件和系统分享。每次分享使用独立临时文件，正常释放时删除。取消或失败可保留选项重试。强退时临时文件可能留至系统回收。

- Excel 使用固定版本 libxlsxwriter，逐格写文本，超过 32767 个 UTF-16 单元时整批提示改用其他格式。原千行附件改由正式写入代码生成。
- PDF 使用 Core Text 实际可见范围续页，重复页码和续条提示。增加 PDFKit 重开与跨页计数、超长单元格拒绝、四格式分享临时文件隔离和清理测试，扩展 UI 格式选择路径。
- Windows 已通过工程静态检查（138 个对象、42 个 Swift 引用）、107 项 Python 回归、XLSX 解析和附件提取自检。自检未生成本版 App 的文件。
- 待授权推送与一次云验证。检查原生编译、宿主和 UI 测试、Release 构建、千行 XLSX 的 13013 个单元格与零公式。未调用业务 API、部署或进入 ima 阶段。
- 真机逐项核对全部及当前课程四种文件的条数、排序、字段与必要归属，Excel 无修复提示，中文、IPA、Emoji、换行和长文分页无缺字覆盖。验证分享成功、取消、失败重试、同名目标保护和低空间错误。

## 2026-12-25 · M4-4 云验证通过

按本次授权推送 4d3f51d694bb251e2758234e35a62a6fa96de702 至 codex/m4-vocabulary，手动触发一次[云验证 #79](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51714499734)。已核对[任务日志](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51714499734/job/159866177843)中的完整提交号，17 个步骤成功，未重跑。未部署、调用业务接口、上传 TestFlight 或合并 main。验收记录只在本地补充。

| 项目 | 核对结果 |
|---|---|
| Xcode 16.4、Swift 6.1.2 | 核心 49 项和 iOS 18.5 模拟器宿主 109 项均为零失败，两组含重复用例 |
| VocabularyExportTests | 9 个新增用例逐项通过。核心 5 项覆盖 13 列、CSV 转义及公式防护、敏感内容、Markdown 长文和千条顺序。宿主重复运行这 5 项，另验课程范围与快照隔离、词典署名、PDF 权限及页码、字幕时间与上下文 |
| UI 回归 | 3 项通过。日志确认导出入口、Markdown 切换、关闭面板，课程学习路径中检查原收藏保留。PDF 关联、播放拖动高亮通过 |
| 构建和历史样本 | 无签名 iPhone Release 构建成功。合成 XLSX 13,013 个文本单元格、0 公式，未验收 M4-5 产品导出 |

LessonTests.swift 第 619、620 行仍有既有并发警告。UI 自动化未在文件选择器实际存储和重开文件。下方实机清单继续保留。本次授权已执行完毕，M4-5 等待用户确认。

## 2026-12-25 · M4-4 统一导出快照、CSV 和 Markdown（云验证前）

用户要求按阶段继续。本地基线 d70c677，分支 codex/m4-vocabulary。未推送、未触发云验证、未部署或调用业务 API。#78 只覆盖 M4-3 修复版。M4-5 的 XLSX、PDF、系统分享和 M4-6 的 ima 留在原阶段。

### 使用与整合

- 在生词本点“导出收藏”，选全部课程。若已按课程筛选，也可选择当前课程的全部收藏。搜索词不缩小导出范围。空列表显示空状态，无可导出记录时不生成文件。
- [存储层](../M0Probe/App/VocabularyStore.swift)打开导出页时一次读取已提交值，按收藏时间倒序，时间相同按去重键稳定排序。课程按 UUID 区分，标题采用收藏时快照。取消、切换格式和重试均保留这批记录，关闭后重新打开可刷新。
- [导出页面](../M0Probe/App/VocabularyExportSheet.swift)按[许可记录](M4_CONTENT_LICENSES.md)进行课程确认和逐字段检查。材料署名仅本次有效。未确认、元数据缺失或受限时阻止整批生成，不跳过条目。用 FileDocument 存储到文件，默认名带随机后缀，不直接写入固定路径。仅在文件面板返回成功后提示成功。
- [统一 13 列](../M0Probe/Core/VocabularyExport.swift)使用时区明确的 ISO 8601 时间、三位小数秒和从 1 开始的页码。缺项为空。CSV 含 UTF-8 BOM、CRLF、全字段双引号及公式前缀保护，必要时在文本最前加单引号。Markdown 按条目分段，字段值采用缩进代码块。文件不序列化数据库、媒体、指纹或内部 ID。常见敏感路径和签名参数会触发拦截，用户输入仍需自行核对。
- Antigravity 整合点为 [VocabularyView](../M0Probe/App/VocabularyView.swift) 左上工具栏的 VocabularyExportButton。保留课程筛选、可访问性标识与现有详情入口。

### 实测及待验

- [x] Windows verify_project.py 通过，130 个工程对象、39 项 Swift 引用及目标归属、媒体与词库校验通过。既有 Python 回归 107 项、两项历史 XLSX 自检通过，均未执行新增 Swift 代码。
- [x] Python 标准 CSV 解析器读取 Swift 测试中的预期样本，核对 13 列顺序、双引号、逗号和单元格内 CRLF。只读确认 CMUdict 声明可用。此项不代表 App 实际导出已通过。
- [x] [新增 9 项 Swift 测试](../M0Probe/Tests/VocabularyExportTests.swift)已通过 #79，含 5 项核心用例与 4 项宿主专用用例，覆盖千条、长文、公式、敏感内容、同名课程、增删改隔离、时区、署名、字幕和跨页 PDF。[UI 回归](../M0Probe/UITests/LibraryUITests.swift)增加打开、切换 Markdown、关闭后收藏保留的路径。
- [ ] 模拟器或真机实际存储并重开 CSV、Markdown，核对特殊字符、公式、权限提示、取消、目标冲突、写入失败和重试。M4-7 复核大批量读取耗时和内存。

## 2026-12-25 · M4-3 修复版云验证通过

按本次授权推送 ae438560ee44a826696a28e4fdba26dcc4bdde03 至 codex/m4-vocabulary，手动触发一次[云验证 #78](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51706916706)。已核对[任务日志](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51706916706/job/159841449426)中的完整提交号，17 个步骤均成功，未重跑 #77。未调用业务接口、部署、上传 TestFlight 或合并 main。

| 检查 | 结果 |
|---|---|
| Xcode 16.4、Swift 6.1.2 | 核心 44 项、iOS 18.5 模拟器宿主 100 项均为零失败，两组有重复用例 |
| M4-3 新增 6 项 | 已逐项确认通过。#77 失败的 testStoredRangeRejectsInvalidUnicodeAndOverflow 在核心和宿主环境均通过。重复词、回听范围、改名和来源替换、双语标记及跨页 PDF 用例通过 |
| 既有 UI 回归 | 课程学习、PDF 关联、播放拖动高亮 3 项通过 |
| 构建及导出样本 | 无签名 iPhone Release 构建成功，合成 XLSX 13,013 个文本单元格、0 公式。产品导出仍待后续阶段 |

LessonTests.swift 第 619、620 行仍有既有并发警告。现有 UI 测试未完整演练从收藏详情进入课程并返回，实际听感和中断互斥保留真机验收。Antigravity 可从 ae43856 建立 feature/antigravity-m4-ui 独立分支。本次授权已执行完毕，结果仅在本地补记。

## 2026-12-25 · M4-3 云验证及本地修复（#77 历史记录）

已按授权推送 e32f9339f94b7954d35e726b8b2daf37798a5dfe，手动触发一次[云验证 #77](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51705420355)。[任务日志](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51705420355/job/159836562698)确认提交一致，Xcode 16.4、Swift 6.1.2。工程引用和 XLSX 自检通过。核心 XCTest 共 44 项，43 项通过，1 项失败。新增的重复词定位、原声范围检查通过。iOS 宿主、UI、无签名 Release 和合成 XLSX 文件核验均跳过。

- 唯一失败为 VocabularySourceTests.swift 第 103 行 testStoredRangeRejectsInvalidUnicodeAndOverflow。对选文开头的 emoji，从 UTF-16 偏移 1 取 1 个单元，原逻辑错误返回了有效范围。
- 本地修复让 VocabularySpan 与 QuerySelection 共用 checkedBounds，校验完整组合字符和范围。保留失败断言，增加另一半及完整 emoji、组合重音字符断言。verify_project.py 和 git diff --check 通过，Windows 未执行修复后的 Swift 代码。
- 该问题后续已获授权在修复提交上另行验证，见上方 #78 记录。

## 2026-12-25 · M4-3 收藏来源与原声回听（云验证前）

用户要求继续推进，按第九节执行 M4-3 本地开发。起点 3559e77，工作树 English-Translate-App-M4，分支 codex/m4-vocabulary。#76 只覆盖到 f405cfc。未推送、触发云验证、调用业务接口、部署、上传或合并。

### 使用与失效规则

- 在[生词本详情](../M0Probe/App/VocabularyView.swift)的来源区进入[课程阅读器](../M0Probe/App/LearningView.swift)，返回后保留编辑草稿。只按课程 UUID 匹配，名称变化不影响关联。删课保留快照，手动输入不提供定位和原声。
- 详情按需在后台核对对应文件的实际指纹。字幕另查任务标识、英文时间轴和[原选区](../M0Probe/Core/VocabularySource.swift)。[字幕阅读器](../M0Probe/App/Readers.swift)按句内 UTF-16 位置标记英文并滚动到首处，不搜索同名词，不移动播放进度。仅补译中文不改变锚点。
- 已重转写时停用旧句定位。若媒体仍一致且原时间窗有效，明确提示仅可回听收藏时原声。媒体指纹冲突时两项均停用。文件缺失但字幕版本和文字仍可核实时只提供字幕。复用 [PodcastClip](../M0Probe/Core/QuerySelection.swift) 和[查询卡音频控件](../M0Probe/App/LessonQuery.swift)，使用收藏时的词级或字幕段时间及独立五档倍速，跳转前、离开、后台、音频中断及耳机断开时停止。
- PDF 指纹一致时定位首个选中页，核对复制权限、范围和文字后标记各页。无法核对文字时只定位可靠页并提示，PDF 更换或不可读时不跳转。PDF 不提供原声。

### 验证与未完成项

- [x] Windows 本地 verify_project.py 通过，124 个 PBX 对象、36 项 Swift 引用、资源及工程配置通过。既有 107 项 Python 回归与两项 XLSX 自检通过。上述检查没有运行 Swift。
- [x] 新增 6 项 Swift 测试均已在 #78 通过。[核心 3 项](../M0Probe/Tests/VocabularySourceTests.swift)覆盖重复词、双语偏移、任务变化、词级及字幕段、无效范围。[宿主来源测试](../M0Probe/Tests/VocabularyCaptureTests.swift)用自造字节核对改名、重转写、内容替换和进度。[阅读器 2 项](../M0Probe/Tests/TimelineTests.swift)覆盖英文标记和跨页 PDF 标记及失效。
- [ ] 模拟器或真机另验从详情实际跳转和返回、重复词与长字幕首屏定位、跨页滚动、草稿保留、五档原声和中断互斥、播放进度、改名删课及重新转写。大文件校验耗时与千条收藏场景在 M4-7 复核。

## 2026-12-25 · M4-2 云验证复核通过

已按授权推送 codex/m4-vocabulary 并手动触发一次 [云验证 #76](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51558092372)。GitHub 最终记录为第 2 次尝试成功。[成功任务日志](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51558092372/job/159356152998) 确认检出 f405cfcddb922539b13115afaf60ff79498e1474。Codex 未执行重跑。当次仅在本地补记结果，M4-3 当时尚未启动。

| 项目 | 核对结果 |
|---|---|
| Xcode 16.4、Swift 6.1.2 | 核心 XCTest 41 项通过，iOS 18.5 宿主测试 94 项通过，两组有重复用例 |
| VocabularyCaptureTests | 5 项全部通过，含仅原文、选义与音标、旧响应隔离、列表读回与筛选、跨页调整 |
| iPhone 16 模拟器 | 3 项 UI 测试通过，已核对重启后编辑和取消删除的活动记录，PDF 关联与播放拖动高亮通过 |
| 构建及回归 | 无签名 iPhone Release 构建通过。合成 XLSX 样本 13,013 个文本单元格、0 公式，产品导出仍待后续阶段 |

LessonTests.swift 第 619、620 行仍有既有并发警告。此轮未验收真机、低空间、实际断网或真实供应商接口。第三方保存限制和后续专项验收继续保留。再次推送、云验证和发布仍需另行确认。

## 2026-12-24 · M4-2 查询卡收藏与生词本（云验证前）

用户授权本地开发。基线 ca39578，工作树 English-Translate-App-M4，分支 codex/m4-vocabulary。本地开发完成时尚未推送或触发云验证，未调用业务 API、部署、上传或合并。#75 的通过结论只适用于 M4-1。

### 已实现

- [查询卡](../M0Probe/App/LessonQuery.swift)与[收藏选项](../M0Probe/App/VocabularyCapture.swift)主动显示保存和暂不保存。默认只保存原文，可改建议类型，可选一条离线释义及相应词性、可用美式 IPA，也可只带音标。相关词条显示词头和匹配提示，不借用原形 IPA。选项明确提示[授权限制](M4_CONTENT_LICENSES.md)。
- [词典](../M0Probe/App/DictionarySections.swift)和收藏共用本次选区的后台离线读取，选文改变后忽略迟到结果。在线查询仍需用户点按，收藏不发请求。[学习页](../M0Probe/App/LearningView.swift)在解码字幕时同时计算版本，查询时固定快照。手动调整转为手动来源，未改动的跨页预览保留 PDF 位置。
- [生词本](../M0Probe/App/VocabularyView.swift)替换 [M0ProbeApp](../M0Probe/App/M0ProbeApp.swift) 占位页。[存储](../M0Probe/App/VocabularyStore.swift)按收藏时间倒序读取列表字段，详情单独读取。按 UUID 筛选课程，搜索原文、规范化选文及译文。显示原课程名、来源已删除、字幕时间或 PDF 页码、上下文和归属。支持补译、编辑备注、放弃修改和删除确认。写入成功才关闭详情或反馈成功，失败保留输入，重复收藏不覆盖。
- [模型](../M0Probe/App/VocabularyEntry.swift)只增加类型枚举遍历能力，持久化字段不变。已更新 [Xcode 工程](../M0Probe/M0Probe.xcodeproj/project.pbxproj)。本阶段只展示来源快照，回到课程、校验最新媒体版本和回放交给 M4-3。

### 本地证据与剩余验收

| 检查 | 结果与边界 |
|---|---|
| verify_project.py | 124 个 PBX 对象、36 项 Swift 文件引用、目标归属、iOS 18 配置和资源校验通过。3,865 个录音和 264 份补充资源记录通过。未验证 Swift 类型和语法 |
| 既有离线回归 | 107 项 Python 测试通过，两个 XLSX 自检脚本通过。未执行 Swift 收藏逻辑，也未验收产品导出 |
| 只读样本核对 | English.sqlite 的 go 有 3 义及美式 IPA，running 关联 run，CMUdict.sqlite 有 running 自身读音 |
| [新增 5 项宿主测试](../M0Probe/Tests/VocabularyCaptureTests.swift) | 已在 #76 通过。覆盖类型、仅原文、选义/音标归属、旧选区隔离、列表排序与筛选、改名与删除、跨页调整 |
| [课程 UI 回归](../M0Probe/UITests/LibraryUITests.swift) | 已在 #76 通过。覆盖空列表、暂不保存再主动收藏、强退重启、备注重开、取消删除及确认删除 |

- [x] 已核对 #76 的核心、宿主、UI 测试和无签名 Release。键盘、半屏查询卡及选项菜单仍需真机复查。
- [ ] 原生复查多义词与仅原文、断网重启、不同语境、保存失败保留输入、改名和删课、跨页选文。失败注入沿用 [M4-1 存储测试](../M0Probe/Tests/VocabularyStoreTests.swift)，实际低空间和真机尚未验收。
- [ ] Azure 和有道仍待许可核实。60 课、1000 收藏的性能与辅助功能按 M4-7 验收，覆盖安装留在 M4-8。M4-3 进展见本文顶部。

## 2026-12-24 · M4-1 云验证通过

用户批准将 [bd7ce74](https://github.com/zhangsir56-crypto/English-Translate-App-M0/commit/bd7ce74d23cd970fa721aa81f8564f8b37146450) 推送到 codex/m4-vocabulary 并手动运行一次 m1-macos.yml。[GitHub Actions #75](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51544912310) 成功，已核对检出的完整 SHA 和[逐项日志](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51544912310/job/159302566750)。无重跑。main 仍为 c776920，未部署、调用业务 API、签名上传或合并。此验收记录仅在本地补充。

| 检查 | 结果 |
|---|---|
| Xcode 16.4、Swift 6.1.2 | Swift 核心测试 41 项通过，含 5 项 VocabularySourceTests |
| iPhone 16 模拟器，iOS 18.5 | 宿主测试 89 项通过。5 项来源测试在此重复执行，4 项 VocabularyStoreTests 也全部通过。两组数量不相加计算独立用例数 |
| 来源、旧库与保存 | 9 个新增用例均在日志中确认。旧 Lesson 单实体测试库升级、改名、删课后重开、写入失败隔离、去重、补译及署名保留通过。原有重复词和跨页 PDF 增强断言通过 |
| UI 回归 | 课程学习、PDF 关联、播放拖动后继续高亮 3 项均通过。生词本仍为占位页 |
| 构建和历史导出样本 | 无签名 iPhone Release 构建成功。XLSX 自造数据 1000 行 × 13 列，含表头 13,013 格逐字一致、0 公式。未用 Excel 打开，也未验收 M4 产品导出 |

现有 LessonTests.swift 第 619、620 行在 async let 中访问 mainContext 有两条 Swift 6 语言模式并发警告。该文件与 main 相同，本轮未修改，当前构建通过。模拟器的系统语音资源查询及音频负载日志不作为真机听感证据。

该次验证结束时 M4-2 尚未启动。M4-8 真机仍需用 0.1（23）覆盖安装复查真实课程数据。本次使用构造的旧库和模拟磁盘错误。第三方字段许可仍按[许可矩阵](M4_CONTENT_LICENSES.md)逐项跟进。

## 2026-12-24 · M4-1 本地收藏基础（云验证前）

基线为 main 的 c776920，工作树 English-Translate-App-M4，分支 codex/m4-vocabulary。用户已确认本阶段本地实现和检查。未获准公开推送、云验证、真实调用、服务器部署、内测上传或合并。无需修改后端和发布配置。

### 改动范围

- [VocabularyEntry.swift](../M0Probe/App/VocabularyEntry.swift) 新增独立 SwiftData 实体、草稿和字段归属。原文、规范化文本、中文、词性、美式 IPA、前后文、标题、备注、创建/修改时间保留在本机。位置与署名编码成独立数据，读取失败抛错。未增加媒体、整份字幕、录音、凭据或内部路径。
- [M0ProbeApp.swift](../M0Probe/App/M0ProbeApp.swift) 在原容器增添实体。Lesson 结构保持不变，依靠 SwiftData 的增量迁移，失败沿用打开错误界面，不删库重建。课程仅以 UUID 标识，无级联删除。
- [VocabularyStore.swift](../M0Probe/App/VocabularyStore.swift) 主线程串行发起独立上下文写入，关闭自动保存，显式提交。重复返回已有 ID，不改写编辑内容。编辑和删除按收藏 ID 定位，失败只回滚本次收藏写入。翻译为空时允许之后人工补译。调用方仍需在 M4-2 做删除确认和错误提示。
- [VocabularySource.swift](../M0Probe/Core/VocabularySource.swift) 对课程 UUID、来源位置/版本、规范化选文做稳定摘要，区分大小写。手动输入以课程和规范化文本去重，不造位置。字幕版本由实际任务标识、英文内容和毫秒时间轴确定，只有中文补译或显示版本改变时复用。没有任务 ID 的旧本地字幕若英文和时间轴完全相同，按同版处理。原声时间优先词级，缺失退回字幕段，播放留白不进入去重键。
- [QuerySelection.swift](../M0Probe/Core/QuerySelection.swift) 保留英文段内 UTF-16 偏移及 PDF 页内范围。[LessonQuery.swift](../M0Probe/App/LessonQuery.swift) 保留跨页预览前的原生范围，选文未变可显示页区间，修改后按手动输入处理。继续遵守 PDF 复制限制。M4-3 再接入页面跳转、文件存在性及选区复核。
- Xcode 工程增加 3 个应用源文件、2 个测试文件。查询卡收藏按钮、生词本界面、导出和 ima 均未接入，原有占位 Tab 保留。现有 App 功能尚未经过本轮原生回归。

### 验证证据

| 类别 | 本轮结果 | 局限 |
|---|---|---|
| 项目静态 | verify_project.py 通过，118 个 PBX 对象、33 个 Swift 引用，App/测试目标、iOS 18、Scheme、资源检查通过 | 不验证 Swift 编译 |
| 资源 | 3,865 份 M4A、1 份 WAV、264 条补充审计、126,052 个 CMUdict 词头、72,988 个离线词条通过现有检查 | 不等于新增授权或逐条听感通过 |
| 既有 Python 离线回归 | 使用既有 Python 3.13 环境和 cryptography 51.0.0，107 项通过，0 跳过 | 覆盖已有后端、资源等，未执行收藏 Swift 代码 |
| XLSX 自检 | verify_xlsx.py 和 collect_xlsx.py 的 --self-test 均通过 | 仅有历史样本和校验器，未生成 M4 文件 |
| 新增 Swift 测试 | 5 项核心用例、4 项 SwiftData 宿主用例已编写，另增强原测试 2 项 | Windows 未安装 Swift/Xcode，未编译或执行 |
| 远端、真机 | 未执行 | 无真实 API、云构建、上传、部署或真机结果 |

本地复验在 M0Probe 下执行。Python 禁用字节码写入，离线测试使用含 cryptography 的既有 m2-sftp-venv。首次运行受沙箱临时数据库权限限制，重跑通过并清理了 53 个空临时目录。Windows 自动转 CRLF 曾影响许可证字节检查，已仅在 M4 工作树恢复 Git 原有 LF 字节，Git 内容无变化。新检出时如再遇此问题，应核对原始 Git 对象 50010a345abea9e3082f3c7fd89cf7bcf5f9c1ef，不能放宽校验或改动许可证文本。

### M4-1 验收清单（已按 #75 更新）

- [x] 在获准的 macOS 环境运行 swift test 和 iOS 18 模拟器宿主 XCTest。确认 [来源用例](../M0Probe/Tests/VocabularySourceTests.swift) 的双语偏移、同句重复词、不同课程、任务版本、时间戳、手动输入和 PDF 替换。
- [x] 运行 [存储用例](../M0Probe/Tests/VocabularyStoreTests.swift)，验证旧 Lesson 单实体磁盘库升级、关闭重开、课程改名/删除后保留、补译、去重、许可拦截、失败注入和回滚隔离。模拟磁盘不足不等于真机低空间验证。
- [x] 回归 QuerySelectionTests、TimelineTests 的跨行、跨页、选文修改及原有播放行为。检查无签名 Release、现有 UI 测试。
- [ ] M4-8 正式内测时从 0.1（23）覆盖安装，复查旧课程、字幕、进度、通知和已签收状态。
- [x] 记录本次获准的提交、运行编号和结论。后续推送、云验证或上传需另行确认。
- [ ] 按 [许可矩阵](M4_CONTENT_LICENSES.md) 补齐待核字段。M4-2 接入查询卡时按当前选区构建草稿，避免串用旧响应。字幕版本按加载快照在播放路径外计算并复用，不在每次高亮中重新散列。
