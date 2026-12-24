# M3-8.15 英文 Wiktionary 补充来源

本轮固定 578 个公共学习词条，覆盖出行、日常会话和已知读音缺口。查询仅用公共词表，未上传课程、用户选区或个人词库。App 运行时离线读取内置文件。此批未穷尽英文词典。

[词条调查表](M3_8_15_DISCOVERY.csv) 中 225 个已有录音、137 个没有匹配本轮明确美音标注的录音、23 个文件已知或文件名不规范、8 个有多个候选待择优、185 个进入原件审核。取英文页 English 章节的 US、GA、GenAm 或 General American 音频引用。无美音证据不采用其他口音，见 [go with](https://en.wiktionary.org/wiki/go_with#English) 和 [runny nose](https://en.wiktionary.org/wiki/runny_nose#English)。

[原件结果](M3_8_15_AUDIT.csv) 中 128 条通过本地校验，另有 40 条需进一步核对内嵌许可、11 条署名待核、5 条读音或词义不可靠、1 条峰值异常。保留原始证据，未将待核数据打包。新增 101 条 CC BY-SA 3.0、8 条 CC BY-SA 4.0、13 条 CC0、6 条页面声明公有领域。来源与修改说明沿用查询卡的署名入口。

- 完整表达包括 as soon as possible、at least、check in、check out、come on、make sure、on time、pick up。没有拼接单字。
- [record 动词](https://commons.wikimedia.org/wiki/File:En-us-record-verb.ogg)和 [live 形容词](https://commons.wikimedia.org/wiki/File:En-us-live-adj.ogg)补齐原有另一读音。默认仍为一个真人发音入口，另一读音折叠。
- [read 现在时](https://commons.wikimedia.org/wiki/File:En-us-read.ogg)单独标注。过去式无直接录音，不借用 red 或当前时态。lead、row 暂不绑定，未以无明确读音的录音替代。
- 资源 v14 内置 3,865 份 M4A 和 1 份 WAV，共 3,866 条。3,850 个查询词条中 16 个各有两条读音。含索引、公钥和 WAV 共 45,365,169 字节，不等同于安装包增量。

## 可复查材料

项目内保留前述两张表、音频、索引、来源、测试和构建脚本。缓存与原件仅保留在本地 build/m38。脚本 discover_english_audio.py 使用固定词表生成候选，fetch_audio_evidence.ps1 的 new、files 模式分别查询英文词条和文件页，inspect() 生成原件队列，fetch_remaining.ps1 的 external 模式补齐文件。已有缓存可以直接执行 `python -B -X utf8 bundle_supplements.py --stage external` 核查，不带安装参数。未来在线版本可能变化，须另建快照重新审核。

验收时分别检查 We will record the show、a record of events、I live in China、a live broadcast、I will read it、I read it yesterday。最后一例应提示该读音未收录，保留其他播放途径。再断网试听完整短语与蓝牙首播，确认没有切换发音人的额外按钮。
