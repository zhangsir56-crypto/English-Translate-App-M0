# M4 独立会话交接与分阶段执行单

2026-12-24 建立。适用于新会话和上下文压缩后的恢复。M4-1 已按授权推送 bd7ce74 并通过一次[云验证 #75](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51544912310)。该次授权已执行完毕。M4-2 已推送 f405cfc 并通过[云验证 #76](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51558092372)（第 2 次尝试）。该次授权已执行完毕。M4-3 修复版 ae43856 已通过[云验证 #78](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51706916706)。M4-4 快照、CSV 和 Markdown 已通过[云验证 #79](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51714499734)，实际存储与重开仍待验收。

## M4-8 当前进度

0.1（24）已完成本地准备。下一步核实构建号，获授权后推送并执行一次内部上传。按 [M4-8 真机验收单](M4_8_DEVICE.md) 从 0.1（23）覆盖更新。尚未签名上传或验收。

## M4-7 历史进度

2026-12-28 修复版 bbf6a2f 已通过[云验证 #82](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52243382857)，随后开始 M4-7 本地性能、许可与回归工作。81e38f9 已通过[云验证 #83](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52251268472)，60 课和 1000 条收藏模拟器容量用例通过，2026-12-29 已本地合入 Antigravity 1f28740，合并提交 63b7190 已随 6136af4 通过[整合版云验证 #85](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52663390416)，真机清单及未决许可见 [当前状态](M4_STATUS.md)。未获授权不启动下一次云验证或发布。

## M4-6 本地进展

2026-12-25 从 669fc31 开始，已接入 ima 个人凭据、可写库选择、预览、新建与追加、回读及中断恢复。先读 [M4 状态](M4_STATUS.md) 的待验项。5b4a5c0 已推送并通过一次[云验证 #81](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51750412164)。真实个人库 API 续办已通过，旧正文保留、仅追加一次。e49f611 已随 bbf6a2f 通过 #82，客户端编辑和真机流程待验。

## M4-5 恢复记录

2026-12-25 按用户要求从暂停点 f296272 恢复。本地已接入 XLSX、PDF、四格式系统分享并补充测试。e059c16 已推送并通过一次[云验证 #80](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51743100838)，授权已执行完毕。四种文件实际打开和系统分享仍待真机验收。详见 [M4 状态](M4_STATUS.md)。未进入 M4-6。

## 一、每次接手先做什么

1. 先读本文第九节和 [M4 状态](M4_STATUS.md)，以最新用户确认及状态中的未完成项为准。读 [产品规格第 9、10 节](PRODUCT_SPEC.md#9-收藏编辑和来源回溯r8)、[实施计划](IMPLEMENTATION_PLAN.md) 和 [字段许可记录](M4_CONTENT_LICENSES.md)。如有新 AGENTS.md，先遵守其适用指令。
2. 在 E 盘 English-Translate-App-M4 确认 git status、分支、HEAD、工作树、共享文件的提交史和未提交修改。保留用户和 Antigravity 的改动。若当前聊天目录仍在旧项目 docs，不在那里开发。
3. 按第九节依次推进。先说明当前阶段、范围和验收标准。每次结束更新 M4_STATUS.md 的当前阶段、文件、实测证据、未验证项、风险、下一步和授权边界。未验收项不得写成通过，阶段改变时同步更新本文和 START_HERE.md。计划有变先取得用户确认。
4. 新会话不要求用户重新提供本次交接。没有未决的实质性问题时继续已授权阶段。不要仅凭早期文档里的授权运行真实接口或发布。

## 二、版本和目录

仓库为 [English-Translate-App-M0](https://github.com/zhangsir56-crypto/English-Translate-App-M0)，当前公开。根目录 E:\document\Codex，以下各项目互相区分。

| 目录 | 用途与保护要求 |
|---|---|
| English-Translate-App | 原始项目，独立 master 未提交，无远端。保留需求、测试数据、部署工具、M0/M2 长版验证证据。该目录中许多源码已过时。 |
| English-Translate-App-M3 | 旧 M3 仓库，codex/m3-query 在 4b3f435，整理时有 8 个修改、13 个未跟踪文件。保留原样及所有历史分支。 |
| English-Translate-App-Main | 正式仓库，main 跟踪 origin/main。克隆后已解除对旧 M3 的依赖，完整性检查通过。 |
| English-Translate-App-M4 | 从新 Main 创建的独立工作树，codex/m4-vocabulary，与 Main 共享 Git 对象。开发只在这里进行。 |

- 交接时远端 main、本地 Main 和 M4 起点均为 c776920d78ba28a720c6f4902ec35495beebff6a。此为快照，恢复时先核对当前 HEAD，不强行重置。
- [PR #2](https://github.com/zhangsir56-crypto/English-Translate-App-M0/pull/2) 合并 M1～M3。main 与 cf239ef 树相同，和 v0.1.23 仅差 7 份文档。稳定标签指向真机提交 d8afb7ebc193760435fdb9462f8406e38b0489bb。
- 保留 codex/m1-cloud、codex/m3-query、codex/m3-integrated 等历史分支及 v0.1.15、18、19、20、21、22、23。禁止强推、删历史分支、覆盖标签或清空旧目录。
- 原始 E 盘目录与正式版对比的 119 份文本中，28 份相同、32 份不同、59 份仅正式版存在。切换开发副本后未双向同步，禁止整目录覆盖。
- C 盘 m3-audio、m3-p0 旧工作树已移除，分支仍保留。未跟踪的 M3 音频、原件、许可、工具、试听与验证材料归档在旧 M3 的 M0Probe/build/m38-archive.zip，16,396 份文件逐个校验通过，压缩包 SHA-256 为 E2933672DAAB2DF41F3C918BD69CDB1B6D7A0FA6E28CF5CD4ED0729F07753258。旧路径已失效。清理了 862 份可再生成的 Python 缓存和 1 份重复临时 CSV，C 盘整理后约剩 4.70 GiB，后续大文件优先放 E 盘。不要提交本地归档。

## 三、已有产品、环境和证据

- 个人原生 iOS App，Swift / SwiftUI / SwiftData，最低 iOS 18，目标 iPhone 13 及以上。Windows 本地无 Mac、Xcode。已有 GitHub Actions、Apple Developer、签名、APNs 和 TestFlight 内测链路。
- M1 已验收 MP3、MP4、PDF、课程管理与搜索、PDF 阅读及跨页拖选、播放拖动、前后 15 秒、五档倍速、盲听、锁屏与进度恢复。
- M2 已验收 Azure Speech、有道长音频备用、双语字幕及补译、高亮定位、断网强退恢复、锁屏通知、离线字幕、签收清理、计量与手动重转。
- M3 已验收字幕/PDF 选区查询，Azure 上下文翻译及一次直译降级，有道选区直译，Azure Lookup/Examples、Wiktionary、CMUdict 美式 IPA、3,865 份内置 M4A、独立 WAV、真人对比、Azure TTS、系统朗读、词级原声、五档倍速、签名扩展包及去重、深浅主题和悬浮导航。保持播放互斥、关闭查询后手动续播。
- 历史基线为 107 项离线测试、[云验证 #74](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51521942342)、[上传 #24](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51524817840)、TestFlight 0.1（23）在 iPhone 14 Pro / iOS 26.6.2 真机 I1～I4 通过。不能把历史通过计作 M4 证据。
- 杭州 Alibaba Cloud Linux 3，4 核 32 GB，Python 3.11 独立环境、FFmpeg/ffprobe、HTTPS 8443。后端按部署回执对应 94b4d434785ca9fd8470858d7e8eea4bb116b2aa，交接时未登录服务器。其他服务共用服务器，禁止影响。App 和后端独立记录及回退。
- 月内部限额为 Azure 翻译 200 万字符、有道文本 10 万字符、Azure 实时转写 5 小时、Azure 合成 50 万字符。供应商实际余量需另核。新增日常运行费用每月最高人民币 100 元，现有服务器和 Apple 会员费用单列，不自动充值或升级。

## 四、M4 产品约定

- R8 查询卡主动展示“加入生词本？”和保存/暂不保存，不自动收录。支持单词、短语、句子，翻译失败能仅存原文后补。可改备注与译文，删除确认，真正落盘后才提示成功。全部/课程筛选，原文和中文搜索，最近收藏优先，离线可用。
- 同课同版本同位置同选文去重，不同语境独立。保留原文、目标选区简中、可用词性及美式 IPA、前后文、来源和必要署名。课程改名按 UUID 回溯，删课保留快照并显示“来源已删除”。替换媒体、PDF 或重转后只提供仍有效的入口。PDF 不虚构时间。
- R9 全部或当前课程，按收藏时间降序生成不可变快照。空列表提示。Excel 原生 .xlsx、CSV、PDF、Markdown 全做，支持系统分享、取消和重试。缺失值空，不包含源媒体、源 PDF、数据库、内部路径、密钥、临时签名 URL。
- 统一 13 列依次为类型、原文、中文、词性、美式音标、课程标题、上下文、开始秒、结束秒、PDF 页码、备注、收藏时间（含时区）、内容提供商/必要归属。页码内部从 0 开始，界面和导出从 1 开始。时间轴内部按毫秒处理。
- “写入 ima 知识库”独立于文件导出，允许和 PDF 复用同一快照。授权后选可写个人库，新建可编辑笔记或追加到指定笔记。预览目标、范围、字段排除，取消不发请求。单词带原词、释义、音标、词性及已有的关联短句，缺少短句则省略。

## 五、M0 证据和导出方案

原始目录 docs/M0_STATUS.md、M0_SERVICE_READINESS.md、M0_XLSX_DECISION.md 及 M0Probe/build 下保留实物。
- [运行 #9](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/42001380616) 的 run9/probe.xlsx 为 50,299 字节，1000 × 13，含表头 13,013 格，与 expected.json 逐格复核无差异，0 公式。历史 WPS 打开正常，Microsoft Excel 未验。libxlsxwriter 1.2.4 目前仅链接测试目标，正式接入需同步处理工程、verify_project.py 和许可声明。显式写字符串，超长单元格不静默截断。
- ima-export-probe/selected-notes.pdf 为 Windows ReportLab A4 一页、51,378 字节，本次检查两条自写样本中英和 IPA。iOS 拟用原生文本测量分页，多行长句、Emoji、跨页和 1000 条仍待验。
- CSV 采用 UTF-8 BOM，验证逗号、引号、换行和公式样式文本。Markdown 分段及特殊字符转义。未发现两者作为独立产品导出文件通过的证据。验收要实际打开四种文件，检查分享取消、失败重试及临时文件清理。

## 六、ima 证据与风险

- M0 在个人测试库（库名与本地回执见原项目 docs/M0_SERVICE_READINESS.md 第 292～296 行）对两条自写记录已验证鉴权、新建、入库、正文回读和条目可见。回执仅落到 added，回读依据为历史实测反馈。脚本和回执仅留原项目，不公开。不能直接重跑旧写入脚本。
- [腾讯 v1.1.9 文档包](https://app-dl.ima.qq.com/skills/ima-skills-1.1.9.zip) 描述了 get_addable_knowledge_base_list、import_doc、add_knowledge、get_knowledge_list、get_doc_content、append_doc。库媒体 ID 与笔记 ID 分开，按媒体详情取 notebook_ext_info.notebook_id。写入 UTF-8 Markdown，回读纯文本。需另核当前接口、权限、限额及计费。
- iPhone 个人凭据按账号存 Keychain，不复用后端设备令牌。提交前落批次 ID、目标、内容摘要、状态。部分成功时只续未完成步骤，结果未知先回读，无法判断禁止盲重试。追加核对旧文保留且本批一次，不另建。真实追加、可编辑性、同名笔记、无权/无笔记、大小上限、失败和强退恢复均待验。

## 七、源码复用与实现边界

- Lesson / LessonFiles 已有 UUID、文件指纹、字幕数据和任务 ID。收藏独立实体引用 UUID，保存课程标题快照，避免级联删除和重复保存大文件。旧库先试增量迁移，失败不得删库重建。
- QuerySelection、CaptionText、SavedTranscript、PodcastClip 已有选区、上下文、词级原声和整句回退。captionVersion 仅内存有效。长期定位用英文句内偏移与稳定版本，补译中文不改变位置。跨页 PDF 在 LessonQuery 中会变成手动草稿，要保留可核实的页范围，用户改写后不冒充原位置。
- M4-2 的 LessonQuery 与 DictionarySections 共用当前选区的离线结果，在线结果隔离，禁止因收藏再次触发计费。生词本已替换占位页并扩展 LibraryUITests。后续继续复用 DictionaryLookup、LocalPronunciation 和 QueryAudio 现有来源、签名资源与互斥播放。
- 60 课、1000 收藏验证启动、搜索、内存、电量、临时空间和导出。列表按需加载，不在启动时遍历媒体或全量算指纹，避免阻塞播放与主线程。检查系统字号、VoiceOver、深浅主题、通知跳转和旧课升级。

## 八、来源许可

逐字段、逐用途判定本地持久化、四种导出和第三方上传，记录提供者、原词条、版本、许可和改动。详见 [许可矩阵](M4_CONTENT_LICENSES.md)。Azure Translator、Azure Dictionary、有道不默认放行。许可未清先报告，保留需求和验收缺口，不擅自删减。使用自写样本及许可明确内容先行验证。禁止在聊天、日志、源码、公开仓库记录凭据。

## 九、M4 分阶段开发计划（固定执行顺序）

| 顺序 | 阶段与交付内容 | 完成标准 |
|---|---|---|
| M4-1 | 收藏模型、持久化、去重、来源版本 | 保存和重启正确，重复保存安全，补译、重转、删课及旧库兼容有证据 |
| M4-2 | 查询卡收藏、生词本列表、详情、编辑删除 | 主动收藏、原文保存、搜索筛选、编辑失败与删除取消、重启恢复 |
| M4-3 | 来源回溯、原声复用、失效处理 | 改名、删课、重转写、替换媒体、跨页 PDF 和词级/整句回退正确 |
| M4-4 | 统一导出快照、CSV、Markdown | 13 字段、顺序、范围、快照隔离、特殊字符及公式防护正确 |
| M4-5 | XLSX、PDF、系统分享 | 四种实际文件打开通过，长文排版、失败及取消重试通过 |
| M4-6 | ima 授权、新建、追加、回读、防重 | 自写样本在真实个人测试库通过，旧正文保留且无重复 |
| M4-7 | 性能、许可、回归、Antigravity 整合 | M1～M3 无回归，容量达标，所有交付阻塞项关闭 |
| M4-8 | 云验证、TestFlight、真机、PR、预合并 | 复核完整工程，获用户批准后合并 main，创建可恢复新标签 |

M4-1 已通过核心、模拟器宿主、UI 和无签名 Release 检查，实际覆盖安装仍在 M4-8 复验。M4-2 已通过 #76 云验证，5 项新增宿主测试和 3 项 UI 回归通过。M4-3 修复版已通过 #78，含 6 项新增测试及 #77 失败的 Unicode 边界用例。详情跳转、五档原声和中断互斥仍需真机复查。M4-4 的 4d3f51d 已通过 #79，9 项新增 Swift 测试和扩展 UI 路径均通过。实际存储、重开和失败重试仍待验收。M4-5 已通过 #80，待真机验收。M4-6 原版已通过 #81。真实验收发现回读省略列表编号及换行，Windows 工具已完成入库和追加回读，修复版已通过 #82，待真机验收。M4-7 基线已通过 #83，UI 整合版已通过 #85，待真机验收。M4-8 已启动，见 [TestFlight 准备与真机验收单](M4_8_DEVICE.md)。阶段进度与复验情况以 M4_STATUS.md 为准。每一步分别记录模拟/离线、本地静态、原生编译与测试、真实 API、真机验收。未获相应授权不得执行外部步骤。

## 十、职责和版本纪律

Codex 负责模型、存储、来源、功能逻辑、导出、ima、安全、测试、工程与验收记录。Antigravity 在独立分支优化视觉及交互，建议 feature/antigravity-m4-ui。共享 M0ProbeApp、LessonQuery、LearningView、LibraryView、SettingsView、DictionarySections 和新增页面修改前先核对分支、提交和范围。明确整合点并回归。

Antigravity 可从[已通过 #78 的 ae43856](https://github.com/zhangsir56-crypto/English-Translate-App-M0/tree/ae438560ee44a826696a28e4fdba26dcc4bdde03)建立独立 UI 分支，优先处理收藏、详情和来源回溯界面。M4-4 在 VocabularyView 左上工具栏接入 VocabularyExportButton，合并时保留此入口。后续系统分享和 ima 的入口需协调，M4-7 再集中整合。

每阶段从最新稳定 main 建立大版本开发分支，M4 的八个子阶段沿用 codex/m4-vocabulary。前后端、测试及文档同步纳管，先本地验证，云验证和 TestFlight 真机后再开 PR、复核预合并完整工程。公开推送、真实调用、部署、云验证、内测上传、合并及标签按用户授权范围执行。M4 本地签名工作流已限定 codex/m4-vocabulary 手动触发，尚未推送。用户需手动运行的 PowerShell 采用本机可见输入，敏感信息不记录、不回传。M4 完成后询问是否开启 M5。

## 十一、复核入口

按需追溯 [M3 状态](M3_STATUS.md)、[音频进度](M3_AUDIO_PROGRESS.md)、[音频方案](M3_AUDIO_SPEC.md)、[真机记录](M3_10_DEVICE.md)、[XLSX 技术记录](M0_XLSX_DECISION.md)。原始项目 docs 另有较完整的 M0_STATUS.md、M2_STATUS.md、M0_SERVICE_READINESS.md、API_RESEARCH.md、COST_ESTIMATE.md。过期候选、预算估算和历史授权不能覆盖最新用户决定。
