# M4 开发与验收记录

当前阶段 **M4-1 云验证通过，M4-2 等待确认**。接手先读 [独立会话交接第九节](M4_SESSION_HANDOFF.md#九m4-分阶段开发计划固定执行顺序)。M4-2～M4-8 未开始。后续按该表逐项推进，保留全部未通过项。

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

下一阶段为 M4-2，等待用户确认。M4-8 真机仍需用 0.1（23）覆盖安装复查真实课程数据。本次使用构造的旧库和模拟磁盘错误。第三方字段许可仍按[许可矩阵](M4_CONTENT_LICENSES.md)逐项跟进。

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
