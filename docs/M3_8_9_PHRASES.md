# M3-8.9 短语及多词真人录音

在 codex/m3-integrated 的 285ecf3 基线上继续整合。内置资源清单 v7，没有调整 App 构建号、后端部署或扩展包格式。前 5,000 条继续内置。

## 审核与覆盖

从 [上轮记录](M3_8_BUILTIN.md) 的 342 条格式暂缓项中复核。44 条因格式、来源映射或许可初筛暂缓。298 份 Commons 原件已按大小与 SHA-1 核验，其中 13 份说话人标识待核、3 份内嵌署名不一致、4 份作者待核、2 份许可依据不足、1 份署名依据不足，均未打包。剩余 275 份经来源核对、转码和解码检查后内置。口音依赖来源标注，实际听感与内容仍待人工复核。

| 新增类型（按空格、连字符、撇号顺序归类） | 数量 | 示例 |
| --- | ---: | --- |
| 多词 | 218 | figure out、good night、ice cream |
| 连字符词 | 47 | part-time |
| 撇号词 | 10 | don't、I'm |

应用内共 3,184 条（3,183 个 M4A 和独立 WAV），资源及清单 37,750,451 字节，增加 3,810,259 字节。沿用按词条计数的口径，旧版 mail/male、sail/sale 两组同音词各自转码后字节相同，新增录音没有重复。原 1,750 份暂缓录音剩 1,475 份，本轮的 67 份包含在内。多读音及多说话人留待后续。

## 交互与验收

- 先查完整选文。忽略大小写、边缘常见标点和空白差异，兼容跨行、弯撇号和不换行连字符。句内标点和连字符不会被任意删除。
- 仅当完整录音缺失时，允许 3 至 5 词选文去掉开头的 a、an 或 the，再匹配带名词标记的完整多词条目。共 138 条有此标记。保留否定、数量和重复冠词保护。相关结果显示实际播放词条，来源署名跟随同一录音，保留单一真人播放按钮。翻译和合成朗读仍用原选文。
- 集中验证时断网检查 FIGURE 换行 out!、Don’t、part‑time、a world of。a phone number 应标明相关短语 phone number。figure it out、an apple、the figure out 不得截取或拼接代读。go with、runny nose 尚未收录。复核五档速度、VoiceOver、来源展开、蓝牙首音和手动恢复课程。

## 本地复现和验证

在 M0Probe 下使用原审核缓存。screen_phrases.py 生成候选，fetch_remaining.ps1 -Phrases 仅下载缺少的原件，audit_and_bundle.py --group phrases --install 复用原件来源审计并内置通过项。明细在 build/m38/phrases-audit.json，原始缓存与试听页不入库。

verify_project.py 和 83 项 Python 本地测试通过。verify_builtins.py 完成全量解码并比对签名包 v3 的 1,229 项。原 2,908 条 M4A 索引与 285ecf3 一致，独立 WAV 校验通过。核对 build/m38/builtin 下 index.html 与 phrases.html 的每条音轨引用，分别为 3,184 和 275 条。已新增 XCTest，未编译 Swift、执行模拟器或真机验收。未调用 Azure。

后续录音及读音切换规则见 [M3-8.10 多音词真人录音](M3_8_10_READINGS.md)。
