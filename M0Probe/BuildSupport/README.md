# M0 macOS 构建草案（未启用）

m0-macos.yml.example 是本地可审阅草案，不在 .github/workflows 内，不会自动运行。当前未创建远程仓库、推送代码或消耗构建额度。

## 拟执行动作

取得用户明确同意和目标私有仓库后，仅上传工程源码、测试、构建说明和检查器；不上传个人 MP4/PDF、凭据、文档历史或任何签名材料。若只上传 M0Probe，保留它作为仓库内 M0Probe 子目录，避免草案工作目录不匹配。

把草案放到目标仓库根目录 .github/workflows/m0-macos.yml，手动触发一次。只读仓库权限、20分钟超时；不设置 push/PR 自动触发、不使用签名证书、不分发安装包。

输出：实际 Xcode/Swift 版本、纯时间逻辑 XCTest 结果、未签名 iOS 模拟器 App 编译日志。即使全部成功，也不算 hosted XCTest、模拟器交互、真机、APNs 或真实 API 通过；仍需按 M0Probe/README.md 的真机清单验证。

## 运行前必须确认

1. 用户选择目标私有仓库；创建/推送是新的外部写入动作，须明确批准。不得为获取免费计算而改成公开仓库。
2. 用户核实 GitHub 账户实际剩余 Actions 免费额度，并将收费使用的预算/停止策略设为禁止付费超额。本工作流的超时仅限单次时长，不保证免费；20分钟上限也不是已测构建耗时。
3. 执行前复核 runner/checkout 可用版本及工作流内容。使用官方标准 macOS runner；不租云 Mac、不购买会员、不增加签名密钥。

官方依据：[GitHub-hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)、[Checkout 官方说明](https://github.com/actions/checkout)、[Actions 计费](https://docs.github.com/en/billing/concepts/product-billing/github-actions)。

这只是免费额度内构建的候选方案，未核查实际账单设置与额度，未获运行许可，未验证构建成功。用户也可以提供现成可用的 Mac，直接执行工程 README 中的命令。