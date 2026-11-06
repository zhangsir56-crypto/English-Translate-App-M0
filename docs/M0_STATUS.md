# M0：开发准备与风险验证记录

日期：2026-11-04。状态：进行中，尚未达到 M0 完成条件；未进入 M1。

## 当前检查点（2026-11-05，优先于下方历史描述）

| 项目 | 当前证据 | 状态 |
| --- | --- | --- |
| 独立验证工程 | 本地源码、Xcode 工程、测试及说明存在 | 代码准备完成 |
| 项目静态检查 | XLSX实验后51对象、10源文件；引用/归属/依赖锁/许可证哈希通过 | 仅静态通过 |
| Swift/XCTest/iOS 编译 | 运行#9 Core5项/hosted10项、附件导出及XML逐格通过，整体success | 原生/自动文件校验通过，非UI验收 |
| iPhone/PDF/锁屏交互 | 真实MP3导入及暂停定位、PDF8页程序化选区通过；无MP4/触屏/真机记录 | 部分原生检查通过，非UI/听感/锁屏验收 |
| XLSX写入候选 | libxlsxwriter v1.2.4已固定并仅接入测试目标；运行#9生成/收集50,299字节表格，13,013文本单元格逐字匹配、0公式 | iOS/XML及用户WPS人工检查通过；Excel未单独测试 |
| 柯林斯 | 公开条款限制某些存储/缓存，英汉产品和导出许可未取得 | 需服务方明确许可 |
| 有道/转写及通知 | 未提供账户权限、真实响应或 APNs 证据 | 未验证 |

当前已按用户分别许可上传私有仓库并运行九次云验证；没有注册服务账号、联系服务方、付费开通或进入M1。下方旧状态是历史时点，不覆盖本检查点。

## 本轮范围及修改

已阅读 START_HERE.md、PRODUCT_SPEC.md、IMPLEMENTATION_PLAN.md、API_RESEARCH.md。只新增本记录并在执行计划中添加入口，不创建 App 工程、不安装依赖。以后继续 M0 时更新本记录中的证据与未完成项。

确认沿用当前仓库中的供应商组合：柯林斯负责词典查询/词典发音，有道负责句子翻译，转写独立选型；美式示范跟读及四种导出均保持。

## 已执行的仓库与环境检查

| 检查 | 方法及证据 | 结果 |
| --- | --- | --- |
| 项目目录 | 在 E:\document\Codex\English-Translate-App 执行 Get-Location | 路径匹配 |
| 文件现状 | rg --files 搜索 Markdown、Swift、Package.swift、xcodeproj | 返回四份现有 Markdown，无 Swift 源码或工程清单 |
| 现有改动 | git status --short | START_HERE.md 和 docs/ 均未跟踪；保留，不自动提交 |
| 项目约束 | 搜索项目 AGENTS.md；检查 E 盘父目录 AGENTS.md | 未检出本地文件；继续遵守本聊天提供的 AGENTS.md 指令 |
| 主机系统 | RuntimeInformation.OSDescription | Microsoft Windows 10.0.19045 |
| Apple 工具 | Get-Command xcodebuild,swift,xcrun | 当前命令环境未检出；不能在此验证 iOS 编译/模拟器 |
| Git | Get-Command git | Codex bundled runtime 内的 git.exe 可用 |
| 媒体工具 | Get-Command ffmpeg | 当前命令环境未检出；本轮不安装，不影响文档阶段 |
| 远程环境 | Get-Command ssh | 命中 .sbx-denybin 下的 ssh.bat，不视为可用远程 Mac 或连接成功证据 |
| 样本与接口 | 项目文件清单与接口调研中的验证状态 | 无 MP4/PDF 样本或真实接口响应；账户状态未知 |

上述工具查询是当前命令环境的结果，不能证明电脑所有磁盘均未安装相关软件，也不能证明用户没有另一台 Mac。没有探查私人目录、读取密钥或连接远程机器。

## 当前决定与暂缓决定

- 已确认采用原生 iOS 方向及现有供应商分工，不重新询问已确认的组合。
- 最低 iOS、SwiftData/Core Data、转写供应商、XLSX 写入库暂不锁定；先取得目标设备与构建环境，再用样本验证。没有为尚未明确的目标添加依赖。
- 数据边界沿用执行计划：原媒体毫秒时间轴、PDF 页码独立、收藏保留来源快照。未产生实体实现或迁移脚本。
- 当前无可运行工程，代码测试、真实 API、模拟器、真机均未执行；文件读取与文档检查不替代这些验证。

## 等待输入及下一项动作

| 所需输入 | 下一项动作 | 阻塞范围 |
| --- | --- | --- |
| iPhone 型号/iOS；是否有 Mac/Xcode | 核实匹配的 SDK、最低系统及设备端转写可用性 | M0 原生验证与 M1 工程配置 |
| 常见/最长 MP4 时长大小；PDF 是否可复制 | 制定实际长文件测试上限，判断 OCR 是否必要 | 转写选型和样本测试 |
| 月预算；柯林斯/有道账号与服务权限状态 | 核实账户可用产品和收费，取得正式接口/授权文档 | 真实查询与付费样本验证 |

只询问状态，不在聊天或 Markdown 接收密钥。拿到账号状态后再确定安全配置方式；尚未授权具体套餐时不代开收费服务。

## 取得条件后的验证步骤

1. 在 Mac 记录 xcodebuild -version、可用 SDK 和目标设备系统，确认个人签名安装路径；完成标准是实际构建并在目标设备运行验证页。
2. 用可复制文字 PDF、扫描 PDF 和短 MP4 验证同屏播放、选区菜单、中文/IPA 显示及 en-US 朗读。记录设备、文件类型、预期/实际；未实测保持未验证。
3. 用柯林斯正式文档及真实词条响应核实英汉内容、词性、IPA、美音标记；核实收藏、缓存、四种导出授权。用有道验证句子翻译。保存脱敏字段示例与授权依据，不能以产品宣传替代账户验证。
4. 先用可人工定位词起止的短音频确认转写单位/原点，再处理实际最长播客。在开头、中间、末尾比较人工标注，分别记录识别偏差、UI 延迟、耗时及费用；上传分片不等于音频分段。
5. 按已确认最低 iOS 评估一个 XLSX 写入方案，核实维护状态、许可和平台兼容性；用中文/IPA/多行/公式样式文本生成真实工作簿并打开检查，再确定依赖。

M0 完成条件仍以 IMPLEMENTATION_PLAN.md 为准：环境、样本规模、正式接口字段、时间戳契约、费用边界及原生验证均有证据。当前只有环境/仓库初查已完成，不将上述待执行步骤标记为通过。

## 最新确认及执行约束（2026-11-04，优先于前文旧的待确认状态）

- 已确认支持 iPhone 13 及以上，最低系统为 iOS 18；此项取代此前的“版本20及以上”待澄清描述。
- 无本地 Mac，未安装 Xcode；先完成需求，后续考虑云 Mac。使用前核算构建、签名及安装验证的可行性和费用，再提交用户确认；尚未授权租用或付费。
- MP4 每份在 15 分钟以内、15M 以下；真实样本尚未验证，大小单位在边界验证前明确。
- PDF 在百度网盘可复制文字，手机已装 WPS 可打开。先按文字型 PDF 规划，仍需验证 PDFKit 选区，不以 WPS 可打开代替原生验证。
- 免费优先；日常运行费每月不超过人民币 100 元。开发者年费、构建预付可另行提交审批；这不等于已批准支付。每天约新增 2 个 MP4，按每月 60 个、每个最长 15 分钟作预算基准。
- 柯林斯及有道均无账号/服务权限；已确认的供应商组合保持，真实调用和授权仍未验证。
- 先确认全部需求；任何应用代码、原型、接口验证脚本的编写/运行前，先说明具体范围并询问用户，取得明确同意后执行。本轮只更新 Markdown 及创建聊天分支。
- 聊天分支名称：前中期——mvp及基础功能。创建分支不构成编码授权。
- 已确认阅读与转写流程：接受 PDF 手动翻页，扫描件暂不 OCR；先完成所导入 MP4 的全部音频转写，再提供完整转写文本的同步高亮。按当前播放时间高亮当前句，不采用边播放边逐步生成文本的流程，也不对 PDF 自动同步高亮。转写进行中仍可独立播放 MP4、阅读 PDF。
- 已确认暂不需要完整备份恢复或换机迁移；保留全部四种学习记录导出。
- 已确认需要转写完成通知，锁屏后也希望继续处理。采用系统支持的后台上传与云端异步任务候选方案；强制退出、网络和通知权限等限制必须明确并验证。安装渠道、服务授权及最终费用仍待落实。

M0 保持进行中，未进入 M1，未执行应用代码、真实 API、模拟器或真机测试。



## 本轮前期补充（2026-11-04）

- 已继续官方费用调研，结果见 COST_ESTIMATE.md；需要同时阅读年费首次实付、按月摊销、构建最低预付及免费额度限制。
- PRODUCT_SPEC.md 已消除第9节旧的设备/文件规模待确认项，补充部署安装、用量与预算、转写等待、文件规模和数据留存行为；新增内容标为建议，尚未获用户逐项确认。
- 已询问月导入量、100元上限是否允许年费/预付单独审批、转写等待及通知预期；未回复时保持待确认，不默认批准。
- M0 未完成；未租服务器、注册账号、开通服务或编写应用代码。下一步先收口费用和行为需求，再单独申请具体编码范围。

本轮已确认：每天约2份、运行费月上限100元、年费/构建预付另行审批；需要锁屏处理及完成通知。重复MP4防重复计费规则已写为待确认建议。M0增加后台上传、APNs和服务端任务协调验证，仍未完成或编码。

## 需求基线v0.2整理（2026-11-04）

本轮将产品需求重组为单一基线，开发入口和计划改用指针，消除多份“最新确认”覆盖旧章节的维护方式。已纳入用户最新接受的重复文件复用/删除边界、锁屏播放/查词暂停、蜂窝直接上传；R1–R10与C1均有阶段覆盖。补齐输入、版本、任务、通知、离线、预算、删除、导出及可访问性边界。

用户尚未确认的新默认值集中为PRODUCT_SPEC.md第14节D1–D5；具体安装方式、账号/授权/价格及真机仍为技术验证缺口。本记录此前内容为历史事实，当前需求以PRODUCT_SPEC.md为准。

本轮仅改Markdown，没有创建或运行应用代码、测试脚本、真实API或开通资源；M0保持进行中。

## 本轮用户确认（2026-11-04）

D1–D4默认值已接受；D5修改为自有云结果在手机完整接收并成功保存、回执确认后立即清理，不保留7天结果副本。本地数据保留至用户删除，日常预算和临时音频清理规则按产品基线执行。已同步基线、入口和执行计划，并补充交付/回执/清理失败验证。

产品确认不等于编码许可；本轮仅编辑Markdown，M0技术验证仍未完成。长期未领取的临时结果期限与第三方删除机制需落实。

## 会员时点调整（2026-11-05）

用户要求本轮先改需求文档；Apple开发者会员留到后续真机推送、TestFlight及云端构建阶段按实际需要再办理，会员费明确不纳入每月100元日常运行硬上限。已同步产品基线v0.4、入口、执行计划和费用比较，去除含会员摊销导致运行额度不足的旧结论。构建预付仍单独审批；当前未付款、未注册、未编码，真实验证缺口继续保留。


## M0 独立验证工程代码交付（2026-11-05）

用户已明确批准本轮最小验证工程编码。只在 E 盘项目新增 M0Probe；未修改旧 C 盘项目，未开始 M1。

### 修改

- 原生 iOS 18 Xcode 工程及共享 Scheme，无第三方依赖或工程生成器；纯时间逻辑也有 Swift Package 入口。
- MP4/PDF 系统导入、临时副本、媒体/文件有效性与空间检查；同屏播放器和 PDF/测试字幕阅读。
- 播放暂停、进度、±15秒、五档速率、点句定位；查询暂停后手动继续；来电/耳机断开处理及基础后台音频配置。
- 原生选区、字幕查询菜单及公共选文按钮；明确的 API 占位卡；系统 en-US 朗读，与视频互斥。
- 测试字幕的句级高亮和三个 XCTest：半开时间边界/静音、跳转限界/无效时间、字幕有效范围。
- 构建命令、真机清单与限制见 [工程说明](../M0Probe/README.md)。不包含课程库、持久学习数据、真实转写、收藏导出或云端通知。

### 本轮验证证据

- Windows 实际执行 Python 静态检查：38 个唯一 PBX 对象引用完整，7 个 Swift 源文件与工程引用一致；iOS 18 目标、测试宿主路径及 ENABLE_TESTABILITY 配置存在。
- Info.plist 经 plistlib 解析、Scheme 经 XML 解析成功；包含 audio 后台模式，无麦克风/联网权限申请；所有源码 UTF-8 可读，未嵌入旧 C 盘路径。
- git diff --check 无报错。该仓库文件尚未跟踪，此命令不构成新文件代码正确性的证明；新文件另做引用/格式检查和人工审阅。
- 已做人工审阅：定位回调版本隔离、周期回调读取当前媒体时间、结束清除高亮、选区期间避免重绘、失败保留旧导入、临时文件清理。
- 当前 where.exe 未发现 Swift 或 xcodebuild；没有安装工具、开通账号、调用接口或租构建环境。上述静态检查不等于 Swift 语法/类型检查。

### 未完成与风险

XCTest 尚未运行；Xcode 编译、模拟器、真机、真实 API 均未验证。时间轴测试字幕与实际语音无关。文件使用会话临时副本，不保证重启恢复；PDF 跨行选区、点句/长按手势、大字号布局、声音互斥与锁屏都需要实机验证。后台音频配置不等于系统锁屏控制或云任务通知已实现。

M0 仍进行中。后续先在获准的 macOS/Xcode 环境构建/运行测试，再按 README 检查目标 iPhone；服务授权、真实转写时间戳和通知证据缺口仍保留。任何付费开通和进入 M1 继续单独确认。


## 继续 M0：交互修正与外部验证准备（2026-11-05）

- 用 AVPlayerLayer 视频画面替代另一套原生播放控件，统一由现有控件控制倍率、播放及朗读互斥。
- 转写/PDF 分别保留选文，避免切换页签后查询按钮与可见选区不一致；换视频时重建字幕视图。
- 媒体状态错误回调校验当前项目身份，忽略旧项目迟到错误；错误时暂停。
- 新增 M0Probe/verify_project.py 并实际运行通过；检查应用与测试源码分组，非 Swift 编译。现有三个 XCTest 仍未执行。
- 新增未启用的 M0Probe/BuildSupport/m0-macos.yml.example：手动触发、macOS 标准 runner、只读权限、20分钟超时，计划运行静态检查、Core XCTest、无签名模拟器构建。未推送或启用，未进行 YAML 平台解析；超时不保证免费，运行前另核额度与零超额策略。
- 只读确认 GitHub 连接可用，本地 git remote 为空；没有创建远程库或改变可见性。下一步需要用户选择/允许私有仓库及一次构建。
- 官方服务条款与申请路径见 [M0_SERVICE_READINESS.md](M0_SERVICE_READINESS.md)。柯林斯免费许可不能直接证明允许离线收藏和四种导出，需书面扩展许可；不自动更换供应商。

剩余验证依赖外部条件，不通过增加模拟内容消除。先处理真实 macOS 构建与 API 权限，再按原计划补真实样本、时间戳、设备与通知证据；账户/付费/上传行为未获明确授权前不执行。


## 私有仓库上传与账单检查（2026-11-05）

用户已明确允许创建私有仓库、仅上传验证工程，并在核实免费额度及禁止超额付费后启动一次构建。用户创建了仓库并提供地址，本轮不重复索取该许可。

- 仓库：https://github.com/zhangsir56-crypto/English-Translate-App-M0 ，连接器确认 visibility=private。
- 已将16份源码、测试、说明/配置及手动工作流上传到 main；保留用户原有根 README。提交：91d6fafd8ab21caae474e419fdbc71b3a70158ec。
- 上传范围仅 M0Probe 验证资料和 .github/workflows/m0-macos.yml；没有上传课程材料、凭据、需求历史或签名文件。逐一计算本地 Git blob SHA，与远端 tree 中16个文件均一致，main 指向上述提交。
- 浏览器实际读到账单：GitHub Free，2026年11月 Actions 计算 $0 used / $12 included，存储0 GB / 0.5 GB，当前用量0。
- 预算页导航及重新读取连续超时，尚未核实禁止超额付费配置。按既定条件未启动构建；连接器查询仓库 Actions run_count=0，无构建费用由本次操作产生。
- 下一步：用户在账单预算页确认 Actions 超额预算为0并启用达到预算后停止使用（或提供等效禁止付费证据）。确认后执行已授权的一次 workflow_dispatch，不重复询问建库/上传/构建许可。

仍未验证：Swift/XCTest/iOS构建、模拟器/真机/真实API。M0保持进行中。


## 首次真实云构建（2026-11-05）

用户确认已启用 Stop usage when budget limit is reached。本轮依据该确认继续，不把此配置记作助手实际读取或修改成功；账单免费额度的此前实际观察保持有效。

- 唯一运行：[M0 unsigned verification #1](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41966614640)，run_id=41966614640，job_id=127044999689，attempt=1。
- 输入提交：91d6fafd8ab21caae474e419fdbc71b3a70158ec；workflow_dispatch，未添加push自动触发，也未执行重跑。
- 环境：macos-15-arm64（macOS15.8.2），Xcode16.4（16F6），Apple Swift6.1.2，iPhoneSimulator18.5 SDK，deployment target iOS18。
- 工程引用检查通过。swift test 实际执行 TimelineTests 三项：半开时间边界与静音、跳转限界与无效输入、测试字幕范围；结果3 tests / 0 failures。
- App模拟器构建失败，退出码65。日志：ProbeView.swift:27:25，the compiler is unable to type-check this expression in reasonable time。不能将纯逻辑测试通过记作App构建通过。
- 审阅发现查询卡sheet闭包参数query遮蔽同名@State，关闭按钮query=nil指向了不可变参数；将卡片抽为queryCard(_ item:)，消除遮蔽并缩小视图表达式。
- 修正已同步本地及远端提交9557fe01129019e934469116ba20b721de015f84，ProbeView.swift Git blob SHA=c60bc2929edca6f784d2fb02618dcf15863aacdc，与本地核对一致；本地verify_project.py再次通过。
- 重要：修正尚未再次编译，不能宣称编译问题已解决；首次运行结果只证明旧提交失败。本轮仅消耗一条运行，第二次构建需按用户的一次范围另行确认。

M0仍未通过。除编译复验外，hosted XCTest、模拟器交互、真机、真实API、词典保存/导出授权及APNs依然未验证；未产生可直接装到iPhone的签名安装包。


## 第二次真实云构建通过（2026-11-05）

用户明确批准一次复验，本轮仅触发一次新的workflow_dispatch，没有重跑旧失败任务或创建第三次运行。

- 运行：[M0 unsigned verification #2](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41972659123)。run_id=41972659123，job_id=127064243242，attempt=1，conclusion=success。
- 经验证的代码提交：9557fe01129019e934469116ba20b721de015f84；Xcode16.4（16F6）、Apple Swift6.1.2；最低iOS18，编译使用iPhoneSimulator18.5 SDK。
- UTC运行开始05:13:40，更新至05:14:50；对应中国时间13:13:40至13:14:50。耗时约70秒，不将其当作固定构建时长保证。
- 工程引用检查通过；swift test实际执行3个时间轴测试，0失败；日志出现 BUILD SUCCEEDED，未签名模拟器目标App编译通过。上一轮ProbeView类型检查错误已消除。
- 唯一提示为未依赖AppIntents.framework，跳过App Intents元数据提取；不影响本轮编译，不为消除此提示增加无关框架。
- 没有运行xcodebuild test或启动模拟器，因此不能宣称hosted XCTest、UI操作、PDF选区、系统朗读、锁屏或真机通过。没有生成或分发可安装到iPhone的签名IPA。
- 工作流未上传App构建产物；当前证据是运行状态及构建日志，不承诺可从Actions下载App。本轮没有收费开通或改动账单设置，实际额度消耗以GitHub账单为准。

M0仍进行中，未进入M1。后续证据缺口：模拟器/真机的真实文件与交互、安装签名路径、柯林斯保存导出及英汉内容授权、有道与转写真实响应/时间戳、后端和APNs。无需为已通过的同一提交重复编译，除非代码改变或出现新的相关问题。


## 第三次：iOS 模拟器 hosted XCTest（2026-11-05）

用户要求继续M0，本轮推进已有测试的原生运行环境验证，不改应用功能、不进入M1。只更新手动工作流：先列出可用模拟器，再运行xcodebuild test；不设置push自动触发、并行模拟器或自动失败重试。

- 运行：[M0 unsigned verification #3](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41974107059)，run_id=41974107059，job_id=127068869388，attempt=1，conclusion=success。
- 输入提交4087991d14954c391d0fc969385425d968e72f55，仅工作流改变；应用源码沿用已通过编译的9557fe01版本。
- 环境：Xcode16.4、Swift6.1.2，iPhone16模拟器/iOS18.5。日志实际列出该runtime；不将此结果记为iPhone13或iOS18.0实测。
- macOS Swift Package中的3个时间轴测试通过；同一组测试又在App测试宿主的M0ProbeTests.xctest中实际运行：3 tests，0 failures，TEST SUCCEEDED。不是6个不同测试，也不是UI自动化。
- 运行UTC05:27:18–05:31:35，中国时间13:27:18–13:31:35，约4分17秒；仅记录实测耗时，不保证以后相同。
- 测试宿主启动期间有系统语音资源查询提示“FactoryInstall Unable to query results, error: 5”。测试通过但未执行朗读，不能据此宣称系统美式发音可用；留待真实材料及设备验证。XCTest签名系统库未strip/AppIntents元数据跳过属于非阻断提示，未为消警加入无关依赖。
- 没有UI点击/长按/文件导入测试，没有操作代表性MP4/PDF，没有上传学习材料或导出安装包。现有测试只验证时间逻辑及App测试宿主能启动。

已向用户询问代表性MP4及PDF的本机路径，仓库目前没有这些样本。下一步先在本地检查指定文件；材料上传云端、供应商账号申请/商务联系、付费或新功能代码仍按对应范围确认。账户权限、柯林斯保存导出授权、真实转写/通知及真机仍是M0缺口，M0保持进行中。

本轮另完成[XLSX候选方案](M0_XLSX_DECISION.md)的原始资料核实，选择libxlsxwriter固定v1.2.4作为后续接入优先候选；没有安装或加入工程，不算导出验证通过。


## 用户样本与MP3需求更新（2026-11-05）

收到本地test-data路径并获准检查。样本为8,058,317字节MP3（Windows元数据约16:25.13）及174,876字节/8页PDF，各页可提取文字；详见[M0_SAMPLE_CHECK.md](M0_SAMPLE_CHECK.md)。原文件未改、未上传，没有MP4样本。

用户要求完善需求，同时支持MP3和MP4。已更新产品基线v0.5、入口及执行计划，定义音频界面、格式保留、共用播放/时间轴、去重及超规模边界。当前应用源码、测试和工作流未改；MP3新增编码待具体范围确认，历史通过结果不覆盖此新增格式。


## MP3代码及第四次复验（2026-11-05）

用户已批准MP3入口、音频界面、必要测试及一次模拟器复验。本轮改动MediaFormat、ImportFile、ProbeView、测试与工程引用，复用播放器和时间轴，不进入M1。

- 提交f441b258826a80f8551ad7a38f3a1e34718aae79；[运行#4](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41977542346)，job127079814985，attempt1，success。
- Xcode16.4/Swift6.1.2，iPhone16/iOS18.5；5项Core测试、6项iOS测试均0失败，TEST SUCCEEDED。
- 新增格式识别、真实后缀保留、不支持格式拒绝；iOS额外验证文本改名MP3会被拒绝，原件不变、临时复制清理。该损坏文件由测试生成，不是用户音频。
- MP3/MP4选择器、按实际视频轨显示画面或音频标题已编译；用户的有效MP3仍未在本轮解析/播放，不以损坏输入测试替代有效文件验证。
- 本轮运行UTC06:00:25–06:03:38，中国时间14:00:25–14:03:38。系统语音资源查询提示仍存在，朗读未测试。

用户随后明确允许把test-data中指定MP3与PDF上传到zhangsir56-crypto/English-Translate-App-M0私有仓库，新增真实样本导入检查并运行一次模拟器测试；已说明样本会留在私有Git历史中。此许可仅覆盖这两个样本和上述测试，不覆盖真实翻译/转写服务或付费。本轮继续准备下一次真实样本验证，未宣布M0完成。


## 真实样本验证授权与准备（2026-11-05）

用户明确回复“允许私库样本验证”：仅上传englishpod_C0010pb.mp3（8,058,317字节）和010 - Driving Sales.pdf（174,876字节）至zhangsir56-crypto/English-Translate-App-M0私有仓库，新增真实样本导入检查并运行一次模拟器测试。已说明样本留在私有Git历史，不调用转写/翻译。

本地M0Probe/Fixtures保存原文件的逐字节副本，原始test-data不改动；两份文件仅加入XCTest资源。新增SampleImportTests，检查MP3真实格式、字节不变、超过15分钟不截断、915/15/0秒暂停定位，以及PDF8页逐页文字/程序化选区。未新增产品功能、依赖或进入M1。

上传页面尚未收到文件：Chrome扩展未开启Allow access to file URLs，setFiles明确失败，等待用户开启该权限。私库已创建Fixtures/README.md（提交9ef24570b89dde186d96741e01b9a32883933905），不等于二进制样本已上传。新一轮云验证尚未触发；现有成功证据仍为运行#4的5项Core/6项hosted。


### 上传会话中断（历史状态，已由用户手动上传解决）

用户已回复“已开启”Chrome文件网址权限；不再等待该权限确认。再次setFiles超时后，尝试computer-use技能的系统文件选择器路径，工具明确停止：无法足够可靠地识别当前Windows浏览器URL以执行策略。已停止UI操作，没有确认两份样本上传/提交成功，没有触发第5次云运行；不重复申请已有上传/测试授权。

本地静态检查通过：46个PBX对象、9个Swift源文件；源文件归属、仅XCTest夹具资源、iOS18/plist/Scheme/UTF-8检查均通过。新增两项Swift测试尚未编译/执行，本地修改尚未同步私库。后续先由用户手动将两份指定样本上传私库M0Probe/Fixtures，再核对远端字节哈希、同步测试配置并执行已获准的一次模拟器验证。


## 第五次：真实MP3和PDF样本检查通过（2026-11-05，当前结果）

- 用户手动上传的样本提交ebbec9f5393132c443d45067f16d328018dd8ae7；两份文件大小/Git blob哈希与本地一致，私库可见性保持private。详见[M0_SAMPLE_CHECK.md](M0_SAMPLE_CHECK.md)。没有重复上传二进制文件。
- 代码提交b9badfa4b4408bb30810ea8036db627bb274b369：仅新增SampleImportTests、测试资源/源码归属和静态检查，更新说明；App功能源码未改。4份同步文件的本地UTF-8 Git blob哈希与远端一致。
- [运行#5](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41986189937)，run_id=41986189937，job_id=127107359206，attempt=1，success。UTC07:17:29–07:20:10，中国时间15:17:29–15:20:10，约2分41秒。只触发本次已获准的一次运行，无自动重试、付费开通或真实服务调用。
- Xcode16.4/Swift6.1.2，iPhone16/iOS18.5模拟器。工程检查通过；5项Core和8项iOS hosted XCTest，0失败，TEST SUCCEEDED。Core5项在hosted中复用，不合计成13个不同测试。
- MP3实际导入成功，副本字节相同、扩展名mp3、无视频；原生时长985.1036734693878秒/8,058,317字节，超过15分钟未截断；915/15/0秒暂停定位通过，player.rate仍0。
- PDF实际导入成功且副本字节相同；PDFKit识别8页，逐页文字和程序化选区检查通过。测试不记录教材正文。
- 静态检查46个PBX对象、9个Swift源文件，确认两份样本只在XCTest资源中，App资源为空；本机仍无Swift/Xcode。没有新增依赖或修改工作流。
- 系统语音资源查询提示FactoryInstall/error5仍出现；未执行TTS。XCTest系统库strip与AppIntents元数据跳过提示不阻断测试，不为消警新增框架。

未解决：真实MP4；系统文件选择器/触屏长按/跨行选区、同屏布局、实际播放听感/五档速度/锁屏及中断；iPhone13/iOS18.0和较新系统真机；签名安装；柯林斯英汉及保存/导出许可；有道/转写真实响应、费用及时间戳；后端/APNs；XLSX候选尚未编译或生成文件。M0仍进行中，M1未开始；本轮真实文件自动化通过不代表真实API或真机通过。


## 继续M0：契约复核与XLSX实验准备（2026-11-05）

复核了代码/环境和第5次成功运行，未找到本地Swift/Xcode。更新M0_SERVICE_READINESS，删除已过时的“尚无私库/未跑构建”当前表述，直接复读柯林斯条款及Apple安装说明；英汉与收藏/导出许可仍未取得。新增M0_TRANSCRIPTION_GATE，官方Python示例仅打印原始结果，未定义时间戳单位/原点；未调用接口或执行SDK。

用户已明确批准XLSX兼容性实验及一次20分钟上限CI、1天自造表格产物留存。新增两项hosted XCTest、精确版本测试依赖/锁文件/许可证、Python标准库逐格XML检查和对应手动工作流步骤；不改变App功能、Core包或原始学习文件。本地51对象/10源文件静态检查及校验器自检通过；原生编译、实际XLSX生成和平台工作流结果待本次运行。新实验成功不能消除真机、真实API及授权缺口。


## 第六次：XLSX实验编译失败及最小修正（2026-11-05）

- 运行：[M0 unsigned verification #6](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41990564940)，run_id=41990564940，job_id=127121540616，attempt=1，failure；输入提交87ea1d5415ead7fa0a29a497f24c2e5c57c4ae69。UTC07:54:53–07:56:31，中国时间15:54:53–15:56:31，约98秒。本轮只触发一次，未自动重跑。
- Xcode16.4/Swift6.1.2；工程检查、XLSX校验器自检及5项Core测试均通过；依赖解析日志确认为libxlsxwriter 1.2.4。16份同步文件的本地UTF-8 Git blob与私库一致。
- 原生测试编译失败：XLSXProbeTests.swift:23:30，cannot assign value of type UnsafeMutablePointer<Int8> to type UnsafePointer<CChar>。错误来自本次新增测试把withCString的只读指针多转换为可变指针，不是词典/转写或用户文件错误。
- 修正仅删除该转换：options.tmpdir = temporaryPath。tmpdir使用仅在withCString闭包内借用的原指针，整个workbook创建/写入/关闭均在同一闭包内。现有调用经rg检查，只有此处。
- 修正后本地51对象/10源文件静态检查及校验器自检再次通过；没有本地Swift/Xcode，因此不能宣称该行修正已编译通过。现有第5次hosted成功证据只覆盖旧测试集合。
- 本轮没有运行hosted XCTest，未生成probe.xlsx，ZIP/XML逐格检查与产物步骤均skipped；Artifacts API返回空数组。不能声称1000行或公式/中文的实际文件已经通过，Excel/WPS也未打开。

已完成修正及记录，下一步仅申请一次同范围复验，不新增实验功能/学习数据上传或付费。M0保持进行中，真实API/第三方内容授权和真机缺口不变。


## 第七次：XLSX复验链接失败及Debug架构修正（2026-11-05）

用户明确允许对805156de再复验一次。只触发[M0 unsigned verification #7](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41996375869)，run_id=41996375869，job_id=127140447195，attempt=1，failure；输入提交805156de1c4f0c414be01f4fed0e39c4adfa3aa7。UTC08:41:07–08:42:58，中国时间16:41:07–16:42:58，约111秒。没有第8次自动重跑。

Xcode16.4/Swift6.1.2：工程检查、校验器自检、5项Core测试通过；依赖仍为1.2.4。先前tmpdir指针类型错误不再出现，Swift编译进入链接阶段。日志的明确根因是：ignoring file libxlsxwriter.o: found architecture arm64, required architecture x86_64。随后_workbook_new/_worksheet_write_string等C符号不可解析，并非没有配置测试目标的包产品链接。

检查项目确认Debug未设置ONLY_ACTIVE_ARCH；M0测试目标同时生成arm64和x86_64，而SwiftPM产品只生成当前arm64。两次Ld调用及单架构库对象均有日志证据。按[Apple架构配置说明](https://developer.apple.com/documentation/technotes/tn3117-resolving-build-errors-for-apple-silicon)，已在项目Debug配置添加ONLY_ACTIVE_ARCH=YES，使宿主/测试与当前destination一致；不硬编码CPU、不排除模拟器架构、不改Release或上游包，也不增加App运行依赖。

相应静态检查已加入现有verify_project.py；本地51对象/10源文件、依赖锁/许可证和校验器自检通过。这只能证明配置已写入，不能证明下一次链接或运行通过。Swift测试代码与第7次输入相同，XLSX原生写入仍未执行、文件未生成、XML校验/收集/上传步骤skipped，Artifacts为空。

本次获准复验已用完。已完成可审阅的配置修正，下一次仍须用户批准同范围云运行；M0保持进行中，UI/真机/真实API及内容授权缺口不变。


## 第八次：原生写入通过，产物收集失败（2026-11-05，当前状态）

- 用户单独允许对cf1b3fe2复验一次。[运行#8](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41998291947)，run_id=41998291947，job_id=127146840220，attempt=1；输入cf1b3fe2b3397a87ecbbab2b1a2723d915703175。UTC08:56:07–09:01:18，中国时间16:56:07–17:01:18，约5分11秒。整体failure，不标成工作流成功；未触发第9次。
- Xcode16.4/Swift6.1.2、iPhone16/iOS18.5。Debug活动架构配置有效：编译/链接和5项Core、10项hosted XCTest均通过，0失败，TEST SUCCEEDED。新增两项XLSX测试实际执行，并非只有校验器自检。
- testWritesThousandRowsAsText在模拟器中成功写出50,299字节probe.xlsx及expected.json，写入1000行/13列字符串、所有写入和关闭返回值成功，记录操作耗时0.036808秒；该数字不是完整导出UI或真机性能指标。无效父目录用例按预期拒绝保存。
- 真实MP3/PDF检查也通过（MP3时长985.1036734693878秒，PDF8页程序化选区）；系统语音提示仍存在，未执行TTS或触屏操作。
- Collect synthetic XLSX files步骤失败：simctl get_app_container报Unable to lookup in current state: Shutdown，SimError405、exit149。测试产物确实在测试宿主中生成，但原收集脚本依赖已关闭的模拟器状态，不能取得文件。后续XML逐格检查和上传均skipped，Artifacts为空；没有可下载或本地可打开的实际表格。

### 已准备的收集修正，尚未原生执行

仅调整测试证据交付：把自造probe.xlsx和expected.json作为命名XCTAttachment并设keepAlways；工作流指定build/M0Probe.xcresult，用xcresulttool export attachments导出。collect_xlsx.py从导出的manifest选取m0-probe-workbook与m0-probe-expected各一份，复制成固定文件名，再执行原有逐格校验。仅这两份及report.json留存1天，不上传完整xcresult、App或学习MP3/PDF。

依据：[Apple XCTAttachment](https://developer.apple.com/documentation/xctest/xctattachment)、[Xcode16.3 release notes中的export attachments命令](https://developer.apple.com/documentation/xcode-release-notes/xcode-16_3-release-notes)；manifest选择结构参考[Chromium官方集成源码](https://chromium.googlesource.com/chromium/src/+/593522265d07b3c658d0250306f2564b1d332a8b/ios/build/bots/scripts/xcode_log_parser.py)。这只是明确来源，不代表本项目的新收集步骤已经执行。

本地51对象/10源文件静态检查、原XML校验器自检和新附件选择/重复项/路径安全自检通过。自检夹具只是文本，不冒充真实XLSX；新附件代码、结果导出及manifest的实际配合尚未原生复验。App、包版本和表格内容保持；只修复当前实验收集故障，M0未完成，M1未开始。


## 第九次：XLSX完整自动化链路通过（2026-11-05，当前结果）

用户单独允许对01b4c973再复验一次。本轮只触发[运行#9](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/42001380616)：run_id=42001380616，job_id=127157182845，attempt=1，整体success；测试提交01b4c973bc3dd7044dc164dd69486725ec35054d。UTC09:19:08–09:25:01，中国时间17:19:08–17:25:01，约5分53秒。

- Xcode16.4/Swift6.1.2，iPhone16/iOS18.5；Core5项和hosted10项均0失败，TEST SUCCEEDED。同一组Core在两层复用，不合计成15种不同测试。
- libxlsxwriter精确1.2.4，仅测试目标链接；真实生成1000条/13列表格，50,299字节。无效目标路径按预期返回创建错误。原生测试记录本次写入/附件准备耗时0.074298秒，不作为完整UI或真机性能保证。
- keepAlways附件成功写入显式xcresult，导出及collect_xlsx.py实际选取两份自造文件通过；不再依赖模拟器运行状态。原来收集失败的修正已被本次实际执行验证。
- ZIP/OOXML检查通过：1000条数据加表头，13,013个文本单元格逐字匹配；中文/IPA/Emoji/换行/引号/首尾空格完整，无用户公式节点，公式样式文本仍是字符串；wrapText存在。报告viewer_opened=false，自动检查不等于实际查看器打开。
- Actions产物m0-xlsx-probe，artifact_id=13402174383，ZIP 25,677字节；API记录2026-11-06 17:24:54（中国时间）到期，留存1天。仅含probe.xlsx、expected.json、report.json，无App/完整xcresult/原始MP3或PDF。
- 通过GitHub连接器下载产物并在E盘核对ZIP摘要与API一致：sha256=7b4b2f925b2b010f78763f2811c34d80244976c863e89fbfeb01e0afc0325d46。实际probe.xlsx sha256=818b1d53fb3b109c59f66eca93d4bcb729e0a4e2378844d4e7d62c22b518ef31。文件位于M0Probe/build/run9，build已忽略，不把二进制追加到Git历史。

WPS手测仍未完成：尝试通过现有文件资源管理器打开表格，但本机界面工具出现焦点/元素缓存及FrameArrived截图超时；已停止输入，未进入WPS查看该文件，没有修改或重存表格。不能宣称无修复提示、中文/IPA/Emoji视觉显示或分页已经通过。可由用户打开实际本地probe.xlsx补充查看器证据。

M0仍缺真实MP4、触屏长按/同屏/听感/倍率/锁屏与真机、签名安装、词典英汉及保存/导出许可、有道/转写真实接口与时间戳、后端/APNs。XLSX自动化成功不消除这些缺口，也不意味着M4生词本/四种导出已实现；M1未开始。


## WPS人工检查反馈（2026-11-05，当前结果）

用户明确回复“正常打开，以上显示正常”，确认检查的文件为M0Probe/build/run9/probe.xlsx（运行#9产物）：无修复提示；C2中文/Emoji与E2音标显示正常；B2显示文本“=1+1”。此项证据来源是用户人工反馈，代理没有通过本机界面工具观察成功打开；WPS具体版本未记录。

本轮XLSX兼容性实验的固定版本编译/链接、原生写入、逐格XML与基础WPS打开证据已齐，可作为后续M4采用libxlsxwriter v1.2.4的依据。未单独测试Microsoft Excel，也未人工复核所有长文本行高、打印分页、字体环境或实际iPhone性能；M4产品导出与其异常矩阵仍按原计划验收。下载的report.json保留云端生成时viewer_opened=false，不用后来的人工反馈改写原自动化报告。

本轮仅同步文档，不修改应用代码、重跑CI或扩展到M1。剩余M0缺口仍为真实MP4与触屏/锁屏/真机、签名安装、词典英汉及保存/导出许可、真实翻译/转写字段/费用和后端/APNs。
