# M4 内容来源及许可记录

2026-12-25 · M4-5 四种文件格式共用下表中的内容许可限制。Excel 使用未修改的 libxlsxwriter 1.2.4，App 随附上游许可，在导出页选 Excel 可查看许可及对应源码。[组件与版本记录](../M0Probe/ThirdPartyNotices/README.md)。系统分享仅由用户选择目标，不自动写入 ima。

2026-12-24 · 对应 R8 / R9。下表记录当前工程决策与待核条件，不能替代个人账户实际协议。每次更新写明依据、日期、适用字段和具体用途。接口调用成功、免费额度或 M3 已展示均不能单独证明后续用途已获授权。

| 来源与字段 | 本地收藏 | XLSX / CSV / PDF / Markdown | 私人 ima | 必要处理 |
|---|---|---|---|---|
| 用户自写译文、短句、备注 | 可 | 可 | 用户选择后可 | 标注用户自写，修改第三方释义保留原归属 |
| 课程选文、字幕、PDF 及上下文 | 限有权使用范围 | 逐材料确认 | 云端单独确认 | 保留课程标题、来源及必要作者信息，不绕过 PDF 禁止复制；手动输入不能证明权属 |
| Azure Translator 目标译文 | 待核，暂阻止 | 待核 | 待核 | 核对订阅对用户选区译文的留存、离线、分享和上传规定及署名样式 |
| Azure Dictionary Lookup 释义、词性及 Examples 例句 | 待核，暂阻止 | 待核 | 待核 | 词典和例句分别取证，不套用普通机器翻译结论 |
| 有道文本翻译 | 存在缓存限制，暂阻止 | 待明确许可 | 待明确许可 | 核对第 9.2 条和账户特别约定，必要时取得书面许可 |
| Wiktionary 释义、词性、美式 IPA | 按条目许可 | 按许可并随附归属 | 需兼容平台条款 | 贡献者、实际词条或修订 URL、CC BY-SA 4.0、修改说明，按适用范围同许可；无修订号保留数据来源和日期 |
| CMUdict 本地换算 IPA | 按许可 | 分发时带适用声明 | 需保留适用声明 | 标注“本地音标 · CMUdict”，使用现有离线库中的版权、条件和免责声明 |
| Commons 真人录音 | 只复用已有许可资源 | 不导出音频 | 不上传音频 | 按文件保留作者、来源、许可及转码说明，不复制录音包 |
| 用户课程原声及源文件 | 仅引用课程现有文件 | 不导出源文件 | 不上传源文件 | 删除后仅保留有权留存的学习快照。TTS 也不落入收藏 |

## M4-7 许可回归

2026-12-28 · 核对现有代码与上表，不新增许可结论。#82 已有回归覆盖 Azure 和有道字段本地拒绝、编辑后的词典归属、CMUdict 许可、课程逐项确认及 ima 排除。账号协议与平台条款尚无新增证据，继续保留字段限制。真实个人库自写样本的结果不代表取得第三方上传许可。

## M4-6 私人 ima 上传范围

2026-12-25 · 沿用上表，文件授权不延伸至云端。用户自写内容需预览确认，课程材料另逐课确认并填写必要署名。CMUdict 附完整版权、条件和免责声明。平台条款兼容性待核的 Wiktionary 字段及未获上传许可的 Azure、有道字段在预览中列明并排除，即使经过用户编辑也保留来源判断。音频、源文件、内部定位与令牌不进入笔记。现有本地保存和文件导出规则不变。

## M4-1 实现边界

VocabularyCredit 逐字段标注来源，VocabularyStore 在插入前拒绝未获准的 Azure 和有道字段。Wiktionary 需要词头、来源、许可和修改说明，CMUdict 记录提供者，独立声明复用原资源。课程快照的前提是用户拥有相应权利。当前只是本地准入和来源数据，未实现文件及 ima 的字段判断。测试用自写文本，不调用供应商。禁止将本地允许直接推导成可导出或可上传。

## M4-2 本地收藏（2026-12-24）

查询卡默认仅存原文，保留必要的课程位置和上下文。可主动选取本地词条释义及可用的词性和美式音标，或只附音标。Wiktionary 按实际词头记录来源链接、修订号（如有）、许可和修改说明，详情展示署名与无修订号时的数据来源日期。CMUdict 从现有离线资源读取声明。编辑保留原有归属。Azure 和有道的展示与保存分开，界面提示暂不收录，允许后补用户自写译文。以上沿用现有矩阵，未新增第三方许可。

## M4-4 本地文件（2026-12-25）

仅适用于本次 CSV、Markdown。依据上表，课程选文与上下文按课程逐项确认，支持随本次导出填写作者、来源及必要说明。课程已删除时仍使用课程 UUID 和标题快照。用户须核对材料授权及手动文本中是否含受限内容。

中文、词性和美式音标按原字段来源处理。Wiktionary 校验实际词条或修订链接，附贡献者、修改说明、CC BY-SA 4.0 及链接，无修订号时附 Kaikki / Wiktextract 数据日期。编辑后继续署名。CMUdict 随记录附带离线库中的完整声明。来源不完整或包含 Azure、有道等未确认字段时整批停止。未取得新许可，不推定允许上传 ima。

M4-5～6 逐字段、逐用途检查署名和授权，遇有限制先报告 R8/R9 阻塞，不擅自取消字段和格式。ima 提交前说明排除项。不得以编辑、复制粘贴或更换格式规避授权。

## 核查依据

- 微软的 [Azure 产品条款](https://www.microsoft.com/licensing/terms/product/MicrosoftAzure/all)、[翻译署名说明](https://www.microsoft.com/en-us/translator/business/attribution/) 和 [词典例句说明](https://learn.microsoft.com/en-us/azure/ai-services/translator/text-translation/reference/v3/dictionary-examples) 分别用于核对账户条件、来源显示与字段区别。
- [有道智云服务条款](https://ai.youdao.com/DOCSIRMA/html/agreement/terms/ydzyfwkt/index.html) 第 9.2 条涉及缓存和复制限制。
- [Wikimedia 使用条款](https://foundation.wikimedia.org/wiki/Policy:Terms_of_Use/en#7._Licensing_of_Content)、[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)、[Commons 复用指引](https://commons.wikimedia.org/wiki/Commons:Reusing_content_outside_Wikimedia) 和 [CMUdict 许可证](https://github.com/cmusphinx/cmudict/blob/master/LICENSE) 用于核对来源及再分发条件。
- [著作权法第二十四条](https://www.ncac.gov.cn/xxfb/flfg/flfg_532/202103/t20210309_50530.html) 规定个人学习使用已发表作品的条件。另查原始项目 docs/M0_SERVICE_READINESS.md 第 266～324 行的历史记录。
