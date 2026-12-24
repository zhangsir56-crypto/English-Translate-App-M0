# M3-8.1 真人录音候选审计与试听准备

2026-12-17，基于 codex/m3-query 的 db7265a，新分支 codex/m3-audio。范围限离线工具和试听材料，App 仍只带 complimentary。前端可从 db7265a 独立开发，沿用 QueryAudio 的播放接口。双方审计和整合验证前暂缓合入 main。

## 证据与筛选

- 离线词典 source 表的两份 SHA-256 与原始快照一致。按英文词头精确匹配，限定 US、General-American 或文件名前缀 En-us-。得到 4,571 词条，4,706 词条与文件对应关系。明确带结构化美式标签的词条为 1,264。
- 4,668 个原始文件名按首字符大写、下划线转空格归一为 4,659 个标题。94 批 Commons imageinfo 查询，4,658 份文件信息、4,657 个不同的 SHA-1。En-us-nook.ogg 无可用文件信息。4,562 份同时有作者和许可简称。
- Commons 许可字段标注 320 个 Public domain、584 个 CC0。其他许可另行复核。保留原始记录供后续作者署名、来源链接、改动说明和共享条件核对。字段本身不能证明发音者身份或完整权利链。
- 试点只考虑单一映射、文件名和词头一致、CMUdict 单一读音、美式描述匹配且无明显合成标记的候选，详见 review_recordings.py。179 条进入候听池。人工编排 100 词用于首轮试听，非词频排名。83 条标为 Public domain，17 条标为 CC0。
- 不用短语模糊匹配播放录音。带词性、异读或含义限定的文件暂不播放。严禁把合成结果标为真人。

## 复现与验收

在 M0Probe 目录使用 Python 3 和 PowerShell 7。新快照请使用独立输出目录或干净工作树，缓存与当前快照绑定。先将 $SnapshotDirectory 设置为含 en1.jsonl 和 en2.jsonl 的快照路径。以下查询和下载仅访问 Wikimedia，已有缓存可复用。

```powershell
python -B audit_recordings.py "$SnapshotDirectory"
./fetch_recording_metadata.ps1
python -B review_recordings.py
python -B -m unittest test_recording_audit
python -B shortlist_recordings.py
./fetch_listening_pilot.ps1
python -B build_listening_sheet.py
```

本地生成的 build/m38 目录不进入 Git。用桌面浏览器打开 listen.html，逐条核对美式口音、读音、首尾、噪音与倍速，关闭前导出 JSON。原件、元数据和人工结论分开保存。若有内嵌许可与页面不一致或时长差异，复核完成前暂缓打包。尚未进行人工听评、iOS 转码与打包、云构建或真机复测。

## 本地校验结果

100 份原件共 1,401,195 字节，大小与 SHA-1 均匹配。已校验 Ogg 页序号、首尾标记、Vorbis 头与末页采样位置，未做全流解码。筛选单元测试 4 项通过。
- 文件内嵌许可待核（11） magazine、twin、platter、wizard、empirical、potassium、sapphire、storyline、bot、fedora、mummy。
- 与 Commons 记录时长相差超过 50 毫秒（3） thumb、interruption、subtle。

## 2026-12-17 试听反馈和专项核对

用户反馈 P1 试听听感正常。此反馈针对本地试听，不代表已完成 iOS 打包或真机首播验收。

### 授权来源核对

Commons revisions 与 imageinfo 联查，11 条的当前文件 SHA-1 均与本地原件一致。以下数字为 Commons 页面修订号，可通过 https://commons.wikimedia.org/wiki/Special:PermanentLink/修订号 复查。

- magazine 1229143351、twin 1229169577、platter 898690846、wizard 966205150、empirical 1229130030、sapphire 1229160567、storyline 1229165099、bot 1229120599、fedora 1202728949、mummy 1229145936。逐项核实页面作者及文件内录音者均为 DroEsperanto，页面明确声明作者本人释放至公有领域并带 PD-self，原件 LICENSE 和 SWAC_COLL_LICENSE 均为 Creative Commons BY，未标版本。建议沿用 complimentary 的双重记录，随包保留作者、来源、原始许可文字和转码说明，不自行补写版本。
- potassium 844204417。页面推定作者 Muke，模板同时列出 CC BY-SA 2.0 和 PD-self，原件 ARTIST 为 Betsy Megas、LICENSE 为 Creative Commons BY-CA。修正首轮前缀匹配，不能据此归为普通 CC BY。暂缓收录本文件，优先寻找作者与许可一致的替代录音。
- 上述为来源审计，未实际打包。API 中推定作者字段曾被初筛视为非空，批量扩充时须单独排除。

### 完整解码

本地 FFmpeg 7.1 解码至单声道 44.1 kHz 16 位 PCM。三项 Commons 时长均精确对应倒数第二个 Ogg 页的采样位置，实际解码样本数与末页一致。末段 RMS 为从元数据时长至音频结束的均方根电平。

|词条|页面对应样本数|解码样本数|解码秒数|末段 RMS|
|---|---:|---:|---:|---:|
|thumb|17984|24064|0.545669|-35.3 dBFS|
|interruption|16960|32256|0.731429|-29.3 dBFS|
|subtle|38720|73216|1.660227|-31.9 dBFS|

三项可保留。不得按页面时长裁切或定时停播。QueryAudio 使用 player.isPlaying 等待播放结束。转码后再复核首尾、五档倍速和蓝牙首次播放。

## M3-8.3 本地离线集成

基于 db7265a。初筛 179 个候选，排除 potassium，加入 178 条，保留 complimentary 原有 WAV，总计 179 个词条。本次仅扩充严格匹配的单词。CC BY-SA 等其他许可暂留候选库，未纳入包。试听记录覆盖其中 99 份原件，另 79 份新增，均待成品复听。

- App/USRecordings 目录以 Xcode 文件夹引用随包复制。index.json 逐词保留来源、页面修订号、录音者、许可、原件摘要、转码参数及成品摘要。首尾空白忽略、英文字母大小写不敏感，整词精确命中。缺少资源时仍可独立使用原有朗读路径，不自动联网。
- 145 条页面标为公有领域，33 条为 CC0。原件内有 21 条 DroEsperanto 的 CC BY 声明，保留原文与署名。机器字段含推定作者的 9 条仅在原始上传账号和描述中明确记载的录音者一致且有 PD-self 声明时纳入。作者或许可无法对应的 potassium 保持隔离。自动校验不能替代人工确认真人属性、口音与实际读音。
- FFmpeg 7.1，44.1 kHz 单声道，全长保留，按峰值和均方根电平调整增益，前后各加 150/100 毫秒静音。177 条 AAC-LC 64 kbps，gooey 首尾能量检测未通过 AAC，转为 ALAC 复测通过。178 条复解码时长、峰值、首尾有声帧和摘要校验通过。含索引共 1,872,113 字节，非实际安装体积。
- 本地 verify_project.py、录音专项 7 项测试及页面脚本检查通过。许可证原始哈希不变，Windows 检出请保留 ThirdPartyNotices/libxlsxwriter-v1.2.4-License.txt 的 LF。未运行 Xcode、iOS XCTest、云构建、TestFlight 或生产请求。

### 重建与整合

完成上方快照审计后，在 M0Probe 下依次运行 fetch_recording_rights.ps1、fetch_recording_batch.ps1、python -B build_recording_pack.py --ffmpeg <本地可执行文件>。比对 build/m38/encoded 和 App/USRecordings 的文件、摘要及授权再替换。干净的 iOS 构建直接使用已生成资源，无需联网重建。运行 python -B build_pack_listening.py --ffmpeg <本地可执行文件> 生成 build/m38/pack.html，前 79 项为新增项。

前端基准 feature/antigravity-m3-ui 的 71e3060。该版 LessonQuery.swift 已自行定义发音区，旧版只对 complimentary 显示完整作者。双方整合后在仓库根目录先执行 git apply --check docs/M3_8_ANTIGRAVITY.patch，核对通过后应用该补丁以复用 RecordingAttribution。前端发生变化时重新核对。P1 未改动前端分支。

云验证需检查资源入包、XCTest 真实解码与五档倍速。真机断网测试 work、algorithm、magazine、gooey、complimentary，核对署名、蓝牙首播与切换。复听 thumb、interruption、subtle 首尾，检查 potassium、lead、live 和未收录短语不会误播。确认字幕和 PDF 的选择、暂停和手动恢复没有回退。
