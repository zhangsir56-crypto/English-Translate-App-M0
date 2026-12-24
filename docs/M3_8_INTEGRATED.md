> 2026-12-18 更新。前 5,000 条合格录音均内置，含原有 WAV。第 5,001 条起才考虑独立扩展包。旧版 v3 所有录音均已内置。以下为历史版本记录，当前以 [内置录音审计](M3_8_BUILTIN.md) 为准。

# M3 前端整合与离线美式录音包

2026-12-18。分支 codex/m3-integrated 的 76a3c56 保留 P1 87ec05f 和 Antigravity 71e3060 两个父提交，已应用 M3_8_ANTIGRAVITY.patch，不要重复应用。#68 只覆盖 71e3060。本轮没有推送、云验证、上传、部署或合入 main。

## 成品

- 候选 2,312 条，原件全部下载并比对 SHA-1。进入本轮成品 1,296 条，其中新增内置 67，独立包 1,229。合计可查 1,475 条，未把下载量作为验收量。内置文件夹含 245 个 M4A，另有原版 complimentary WAV。
- 扩展包 build/m38/American-English-3.uspack，12,642,977 字节，SHA-256 为 16b686b2f1452f82c70a6344fe50c23a07c7fa8a9a43090279932bb2bef61281。1,046 条 CC BY-SA 3.0，183 条 CC BY-SA 4.0。v1 和 v2 仅供本机更新测试。v3 是独立完整包，不纳入 App 或 Git。保留 build/m38 下的原件、签名包和试听页，清理缓存前另行备份。
- 逐条校验签名包、成品摘要、去重、解码及音频时长。本地 build/m38/试听-v3/index.html 可筛选、播放和导出结果，含新增内置和扩展录音，尚未人工验收。
- build/m38/held.json 记录本轮 1,016 个隔离项。内嵌许可、版权或作者字段需要复核 985 条，许可模板 20 条，来源作者 9 条，chocolate 峰值异常，shriek 尾页异常。此前 4,480 个剩余候选中另有 2,168 个未进入本轮筛选范围。

## 使用

本地开发版内置 246 条（原有 179 加新增 67）。在三份项目样本 005 - Cut In Line、010 - Driving Sales、M3-7-English PDF 中累计至少出现两次的合格新增单词优先内置。词频只反映这三份样本，未读取用户 App 课程库。内置含 about、time、think。单词只忽略大小写和首尾空白，不以词根、相似短语或近似拼写代播。

将 American-English-3.uspack 保存至 iPhone「文件」。安装包含本次改动的版本后，在「设置 → 离线真人美音 → 从文件导入录音包」选择文件，等待验证完成。每个版本都是完整包，不需按顺序安装。已安装后再次打开 App 会异步验证本地包。移除只影响扩展包，内置始终优先。没有自动下载、静默联网或在线语音替代。系统文件提供商可能需要先联网取回云端文件。

## 构建与验证

开发主机在 M0Probe 运行。依赖为本机独立目录内的 pypdf 7.4.1、cryptography 51.0.1、av 19.1.0 和 numpy 2.5.5。已生成的内置包直接入工程，正常 Xcode 构建不需这些工具。

1. 从 M3_8_AUDIO.md 所述快照生成 build/m38/review.json。用 rank_recordings.py 传入样本 PDF 路径生成本地排序，fetch_extension_rights.ps1 串行核对原页，fetch_extension.ps1 -Limit 2312 低速按需获取。一次 429 后已降速，连接中断只续缺失文件。不得把课程文本或凭据上传。
2. expand_recordings.py --version N 不带 --install 时仅审计和试转码。加 --install 生成新版扩展包。只有明确重建内置时才加 --rebuild。单独更新只写 build/m38，不改变内置索引。版本必须递增，指定新版本前核对是否会遗漏上一包词条。
3. verify_extension.py build/m38/American-English-N.uspack 从签名文件复验并生成本地试听页和 credits.json。OGG 完整转码，44.1 kHz 单声道，增益调整，首尾分别增加 150/100 ms 静音，AAC 64 kbps，必要时 ALAC。来源与许可显示在逐词署名区。转码文件沿用原许可 [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) 或 [4.0](https://creativecommons.org/licenses/by-sa/4.0/)。本次仅本地测试，机器筛选不证明口音、作者身份或公开分发适用性。
4. USA1 文件前 64 字节为 Ed25519 签名，覆盖其后全部内容（格式标记、4 字节大端清单长度、UTF-8 JSON、顺序排列的 M4A）。每条另验 SHA-256。App 限制文件 64 MiB、清单 8 MiB，不解压外部路径。验证成功且版本递增后原子替换，失败保留原包。签名不加密媒体。只提交 extension.pub。私钥仅存当前 Windows 用户的 LocalAppData/EnglishTranslateApp/recordings.dpapi，DPAPI 绑定该账户，迁机或重装前需安排密钥恢复。丢失密钥需通过新版 App 更新公钥。

## 待集中验证

测试签名错误、截断、旧版覆盖、扩展安装后断网重启、移除、蓝牙首播与五档倍速。重点核对 work、complimentary、about、book、apple、thumb、subtle、interruption 和未收录项。回归 Antigravity 的查询卡、动态署名、PDF 连续拖选、字幕选区、旧请求隔离和课程播放暂停。Swift XCTest 已编写，尚未执行。Windows 本地回归中模拟 Azure 缺少授权时曾出现 WinError 10053，单项和随后 80 项复测通过，未改动后端。
