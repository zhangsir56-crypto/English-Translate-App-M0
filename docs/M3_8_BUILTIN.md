# M3 真人美音内置策略与本地验收

2026-12-18，codex/m3-integrated。前 5,000 条合格录音（含 complimentary）随 App 安装。第 5,001 条开始才使用扩展包。原有动态署名、离线播放和独立签名包更新机制保留。旧 v3 包不用导入，全部重复的扩展包提示已内置。TestFlight（18）不含此次整合。

| 来源 | 审核数量 | 内置 | 暂缓 |
| --- | ---: | ---: | ---: |
| 旧内置 | 246 | 246 | 0 |
| 签名包 v3 | 1,229 | 1,229 | 0 |
| 历史暂缓 | 1,016 | 986 | 30 |
| 其他候选 | 2,168 | 448 | 1,720 |
| 合计 | 4,659 | 2,909 | 1,750 |

合计包括单独收录的 complimentary 和 4,658 个有文件信息的候选。nook 无有效原件信息，不纳入统计。以文件为审核单位，1,750 份暂缓不等于缺少同样数量的不同词条。资源含 2,908 个 M4A、一个 WAV 及索引等，共 33,940,192 字节，非安装体积。

## 复核依据

历史暂缓逐条核对作者、修订号、上传来源、原件内嵌注释、声明及音频。对于 Dvortybot 来源且页面明确列出多许可和 CC BY-SA 3.0 迁移声明的文件，选用文件页明确列出的许可，保留页面署名和原件字段。未把 BY-CA 当作标准许可证。参考 [Commons 再利用](https://commons.wikimedia.org/wiki/Commons:Reusing_content_outside_Wikimedia)、[上传账号说明](https://commons.wikimedia.org/wiki/User:Dvortybot)、[多版本模板](https://commons.wikimedia.org/wiki/Template:Cc-by-sa-all)。保留 28 个署名或授权疑点，chocolate 峰值异常，shriek 尾页异常。

其他候选完成 2,168 项元数据筛选，481 份原件进入深度复核，448 份通过。缺失或多读音 833，超出单词支持范围 342，映射不唯一 306，作者未核实 155，其他来源、格式等 84。美国口音依据词典标签和来源描述，仍需人工听评。没有将多义异读、词形相似或跨短语的录音直接代播。

本机审计明细位于 M0Probe/build/m38 下的 held-audit.json 与 remaining-audit.json。原件和本地缓存未提交。保留 queue.json、held.json、review.json、原始页面及签名包 v3 供历史复现。screen_remaining.py 生成余项清单。fetch_remaining_rights.ps1 和 fetch_remaining.ps1 分别核查声明与下载通过初筛的原件。promote_recordings.py 迁入旧包，audit_and_bundle.py 的 held 和 remaining 两组按顺序审核，--install 仅将通过项写入内置资源。后续构建使用 expand_recordings.py 按剩余容量分配，禁止将已内置内容重复发包。

## 验证

verify_builtins.py 已逐字节比对 v3 全部 1,229 条，验证其签名和校验值。完整解码 M4A 并保留独立 WAV，生成 build/m38/builtin/index.html 供搜索、试听及导出。工程静态检查和 82 项本地离线测试通过。尚未验证 Xcode 编译、模拟器、安装体积、真机首查耗时与蓝牙播放。集中验证时重点检查首次启动断网可直接查询 apple、book、friend、brilliant、ADHD 和 complimentary，旧包去重、署名、五档速度以及录音缺失时的行为。未推送远端或合入 main。

后续短语复核及内置清单 v7 见 [M3-8.9 短语及多词真人录音](M3_8_9_PHRASES.md)。
