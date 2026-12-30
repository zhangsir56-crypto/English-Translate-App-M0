# 个人iOS英语学习App：开发入口

codex/m4-vocabulary 的 M4-1 已通过[云验证 #75](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51544912310)。M4-2 已通过[云验证 #76](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51558092372)，M4-3 修复版 ae43856 已通过[云验证 #78](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51706916706)。M4-4 快照、CSV 和 Markdown 已通过[云验证 #79](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51714499734)，M4-5 Excel、PDF 和四格式系统分享已通过[云验证 #80](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51743100838)，待真机存储、重开与分享验收。M4-6 ima 已通过[云验证 #81](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/51750412164)，Windows 真实个人库接口验收已通过。修复版 e49f611 已随 bbf6a2f 通过[云验证 #82](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52243382857)，仍待真机验收。M4-7 已通过[云验证 #83](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52251268472)，模拟器容量测试通过。Antigravity UI 已随 6136af4 通过[整合版云验证 #85](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/52663390416)，待真机验收。M4-8 已启动，见 [M4-8 真机验收单](docs/M4_8_DEVICE.md)。每次接手先读[独立交接第九节的八阶段计划](docs/M4_SESSION_HANDOFF.md#九m4-分阶段开发计划固定执行顺序)、[当前阶段与验证记录](docs/M4_STATUS.md)和[来源许可](docs/M4_CONTENT_LICENSES.md)。按计划依次推进，以下 M3 内容为历史记录。

## M3 交接基线（历史）

[M3 深化进度](docs/M3_AUDIO_PROGRESS.md)和[开发方案](docs/M3_AUDIO_SPEC.md)记录了 codex/m3-integrated 的工作，已完成 M3-8.15 本地开发，M3-9 集中云验证已通过，M3-10（19）A～D 已通过，M3-10.1 后端已部署，M3-10.2 新转写真机验收已通过。M3-11.4 的 0.1（21）真机 G1～G6 已通过。云验证 #73 和内部上传 #23 已通过，0.1（22）真机 H1～H5 已通过。0.1（23）云验证 #74、内部上传 #24 和真机 I1～I4 全部通过。M1～M3 验收基线为 d8afb7e。


## 历史记录

2026-12-18 · 当时开发在 codex/m3-integrated。按[真人美式发音深化方案](docs/M3_AUDIO_SPEC.md)和[执行顺序](docs/IMPLEMENTATION_PLAN.md)推进，优先 M3-8.12.1。0.1（18）为首轮验收，后续 M3 尚未结项。旧记录与新方案冲突时按新方案执行。

## 既有基线与历史记录

2026-12-17 · TestFlight 0.1（18）为 M3 验收基线。A～D 四轮均通过。M4 等待用户确认。详见 [M3 首轮记录](docs/M3_STATUS.md) 和 [真机验收单](docs/M3_7_DEVICE.md)。

## 首轮归档交接（历史）

- M2 回归基线包括课程库搜索与 Tab、通知跳转、设置存储统计、重新绑定、旧课程、字幕跟随及 Release 隐藏诊断入口。[云验证](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/48746596327) · [上传记录](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/48757895630)
- 本地分支 codex/m3-query 基于 codex/m1-cloud 的 4e2a8840048119e2d5e4d4c6500e92c8a197e27e。两个目录的源码已核对，后续开发使用本副本。原目录保留历史验证材料和已有本地改动，不能整目录覆盖。
- 先读产品需求第 7、8 节和 M3 计划。大陆版保留 Wiktionary 与 Azure Translator 的独立结果，区分词典原 IPA 与 CMUdict 本地音标。真人美音与 Azure 美式合成各有独立入口。选区翻译使用可用上下文，只交付目标选区译文。
- 先核对 [M3 执行记录](docs/M3_STATUS.md) 和[实施计划](docs/IMPLEMENTATION_PLAN.md)。M3 已完成首轮验收，本归档分支补齐后端、离线测试和验收材料，未合入 main。后续前端改动需在整合版本复验，真实请求、推送和云构建需另行确认。模拟数据、离线验证、真实接口、构建和真机分开记录。

## 阅读顺序

1. [产品需求基线](docs/PRODUCT_SPEC.md)：已确认R1–R10、费用约束、功能行为、验收，以及已确认的D1–D5默认值。实现前必读，产品行为以此为准。
2. [开发执行计划](docs/IMPLEMENTATION_PLAN.md)：阶段、数据约定和检查范围；只执行获准的阶段。
3. 原目录 docs/API_RESEARCH.md 和 docs/M0_SERVICE_READINESS.md 保留接口调研与真实验证证据，历史候选以最新确认内容为准。
4. 原目录 docs/COST_ESTIMATE.md 保留早期估算，付费决定前复核实际用量与价格。
5. 最新 M0、M2 历史记录请读原目录 docs/M0_STATUS.md 和 docs/M2_STATUS.md。本副本中对应的 GitHub 文件较早。
6. [XLSX候选方案](docs/M0_XLSX_DECISION.md)：准备导出接入时阅读；M0原生/XML实验与用户WPS检查已通过，产品四种导出仍待对应阶段实现。
7. 准备真实转写接入前阅读 [M0_TRANSCRIPTION_GATE.md](docs/M0_TRANSCRIPTION_GATE.md)：时间戳契约、计费及第三方留存的准入证据。

## 已确认摘要

- iPhone 13及以上、iOS 18及以上；导入MP3、MP4及PDF，每天约2份媒体，通常每份15分钟以内/15M以下。
- 先完整转写，再在播放时高亮当前句；PDF手动翻页，暂不OCR或自动对齐。
- 播放包含拖动、前后15秒和五档倍速；锁屏继续听，点句定位；长按查词暂停，关闭查询卡后手动继续。
- 大陆版 M0 先用 complimentary 验证随包 Wiktionary 词条、Commons 真人美音与在线 Azure，按[当前执行顺序](docs/IMPLEMENTATION_PLAN.md#大陆版单词小样)推进。
- 主动询问收藏；四种导出全部需要；删除课程保留收藏。同字节MP3/MP4改名导入复用任务/结果；删除结果或卸载后不保证复用。
- 转写支持锁屏场景与完成通知；Wi-Fi和蜂窝均可上传，不逐次确认网络类型。系统后台限制、权限及强制退出行为须单独验证。
- 日常运行费每月不超过100元；Apple开发者会员费明确不计入此上限，等后续真机推送、TestFlight及云端构建阶段再核实需要并办理。构建预付单独审批。本地没有 Mac 或 Xcode，已通过 GitHub Actions 签名并用 TestFlight 完成首次 iPhone 安装。
- 暂不完整备份恢复或换机迁移；普通学习记录导出不等于完整备份。

- 已确认中文界面、课程管理、超规模提示、播放恢复、转写文字修订和系统美式句子朗读等默认值。云端结果在手机确认完整接收并保存后立即清理；不保留7天结果副本。第三方留存单独核实。

## 编码前约束

先确认全部需求，再向用户说明具体编码范围、验证方式和未解决项，取得明确同意后才编写/运行应用代码、原型或接口验证脚本。创建聊天分支不构成授权。

后续阶段先确认范围。每阶段报告修改、证据和未解决项，仅询问影响下一步的问题。

当前工程为 M3 开发副本。原目录另存早期验证材料。仓库现为公开，项目所有者已确认三份测试素材均可公开再分发，详见 [测试素材说明](M0Probe/Fixtures/README.md)。



## 已授权的 M0 验证代码（2026-11-05）

本聊天已取得独立 M0 最小 iOS 18 验证工程的编码许可，代码见 [M0Probe](M0Probe/README.md)。该许可仅覆盖本地导入、原生播放/PDF、选区查询占位、系统美式朗读、测试字幕高亮及必要测试；不覆盖付费服务、账号注册、部署、推送仓库或自动进入 M1。其他新增编码范围仍按编码前约束确认。

## MP3需求与样本（2026-11-05）

产品基线已更新为v0.5，新增MP3；MP3入口、音频界面已获准实现，并在运行#4通过5项Core/6项iOS测试；真实样本导入/暂停定位及PDF程序化选区已在运行#5通过，未做触屏交互或听感验收。用户样本位于本地test-data，检查见[样本记录](docs/M0_SAMPLE_CHECK.md)；样本最初仅本地检查；用户后续已明确允许将指定的两份文件上传当时的私有仓库用于一次真实样本模拟器验证，文件会留在Git历史中。
