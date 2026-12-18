# M3-8.10 同读音自动择优

按 [深化方案](M3_AUDIO_SPEC.md) 纠偏。原 306 份中 28 份属于不同读音、58 份形成 29 组、另 220 份隔离。通过来源与单读音检查后，优先无地区限定示例，比较首尾、有效时长、动态对比、增益和体积。v11 内置 29 份择优结果，共 3,602 条。发音人切换已移除。58 份候选在本地 build/m38/speaker-v10 逐份复核哈希。技术指标无法证明发音正确性，仍需人工听评。以下旧版对比设计仅作历史记录。

# M3-8.11 多位真人发音对比

基于 codex/m3-integrated 的 bbf8aeb，使用内置资源清单 v10。App 构建号、后端和扩展包格式不变。

## 候选与收录

从映射不唯一的 306 份原件中扣除[多音词阶段](M3_8_10_READINGS.md)已处理的 28 份，余 278 份。按文件名去重，排除多读音、缺少本地音标、同一人重复录制、词形不对应及证据不完整的组合。58 份形成 29 对，另 220 份继续暂缓。全部历史暂缓合计从 1,086 份降到 1,028 份。

本次 29 个词头为 aardvark、belarus、berry、burrow、catholic、china、comparative、dog、estrogen、ferry、five、four、goon、hafnium、happy、irony、japan、marry、mercury、notwithstanding、one、parallel、pole、shenanigan、sparrow、teens、thrice、turkey、various。

每组要求 CMUdict 仅有一个读音，且两份署名、来源链接、原件哈希、转码哈希均不同。地区说明明确的 10 条 B 录音标注新英格兰。Lingua Libre 文件名含括号账号时，本轮额外比对上传账号、说话人、转写和用户链接。说话人及口音依据来源声明，未做声纹鉴定。单个本地音标不能保证两人音值完全相同，仍需听评。

内置共 3,631 条，覆盖 3,588 个查询键，包括独立 WAV。资源和索引 42,970,290 字节，增加 650,787 字节。58 条新增录音没有成品哈希重复，原有索引项与基线一致。距内置上限还有 1,369 条。

## 交互

同一词头最多展示一个真人播放按钮和一组选项。优先保持原有多音词切换，禁止混合说话人与读音。发音人 A/B 仅表示该词的两个示例，跨词不固定对应同一个人。用户手动选择后再播放，署名随选择更新。更换选区复位。翻译及合成朗读仍使用原文。

## 验证

以现有审核缓存运行 screen_speakers.py、fetch_remaining.ps1 -Speakers、bundle_speakers.py --install、verify_project.py 和 verify_builtins.py。明细在 build/m38/speakers-audit.json，听评页为 build/m38/builtin/speakers.html。缓存和原件不入库。

89 项本地 Python 测试与工程静态检查通过。3,631 条录音全量核验，复查签名包 v3 的 1,229 条。已核对全量、短语、多读音及发音人试听页音轨引用和 29 组 A/B 顺序。

已新增 XCTest。本轮未执行 Swift 编译、模拟器、TestFlight、真实 API 或人工听评。集中验证时断网查 happy、dog、teens，复核地区标记、署名、五档速度、切换停止、换选区复位、蓝牙首音、VoiceOver 和大字体。再查 wind、record、work 和 a phone number，确认旧读音和相关短语仍独立工作。

[暂缓录音明细](M3_AUDIO_HOLDS.md)已冻结，后续见 [M3-8.12 播客原声对照](M3_8_12_PODCAST.md)。
