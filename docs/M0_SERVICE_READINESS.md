# M0：服务授权与构建准备

核实日期：2026-11-05。当前状态以本页为准；构建与样本历史见[M0_STATUS.md](M0_STATUS.md)。本轮仅复核官方资料、整理下一项验证范围，文档准备后，用户已批准XLSX独立测试代码及第6次CI；没有新增App功能、注册账户或联系服务方。第9次已整体通过原生写入、附件收集和XML逐格检查；用户随后确认WPS正常打开与指定内容显示，Excel未单独测试。

## 当前完成与缺口

| 项目 | 已有证据 | 下一项必要证据 |
| --- | --- | --- |
| 私库及云构建 | 指定私库保持private，运行#5成功，5项Core/8项iOS hosted测试通过 | 新验证仅在具体范围获准后运行；当前无需重新申请仓库或重复上传样本 |
| 真实文件 | 指定MP3/PDF哈希一致，MP3原生导入/暂停定位、PDF8页程序化选区通过 | 真实MP4、文件选择器、长按/同屏/倍率/听感及锁屏；程序化选区不代替手势 |
| 柯林斯 | 官方API条款直接读取成功，仍有存储/缓存限制 | 英汉产品、词性/美式IPA/音频真实字段，收藏/离线/四种导出的明确许可 |
| 有道/转写 | 公开文档可查；账户权限及真实响应没有证据 | 见[M0_TRANSCRIPTION_GATE.md](M0_TRANSCRIPTION_GATE.md)，先解决时间戳契约和账户实际价，不能凭示例猜单位 |
| XLSX | libxlsxwriter v1.2.4仅接入测试目标，运行#9编译/原生写入/附件导出/1000行13列逐格检查通过 | 用户WPS人工检查已通过；产品导出仍待M4，见[M0_XLSX_DECISION.md](M0_XLSX_DECISION.md)末尾 |
| 真机安装 | 用户没有Mac；现有云构建无签名 | 实际可用iPhone型号/系统、签名安装路径及设备记录；不要求现在购买会员 |

[运行#5](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41986189937)是编译与程序化测试证据，不提供可直接安装到iPhone的签名IPA。本轮未刷新GitHub账单，先前用户确认的Stop usage when budget limit is reached设置不重复询问，后续执行前复核可用额度或遵守平台停止结果。

## 柯林斯授权门槛

2026-11-05已直接读取[正式API条款](https://blog.collinsdictionary.com/terms-conditions-collins-api/)的Rights and Restrictions：个人非商业许可仍要求通过API请求使用内容，并限制导致后续API请求不再发生的下载、存储和缓存；没有为本项目明确授予长期收藏或四种导出许可。Attribution Requirements也要求版权标注。这是接入条件核实，不代替服务方正式解释。

本项目要保存的词典释义、IPA、例句或音频，不能因为个人使用、免费调用数或自行改写就自动视为获准。用户自写内容与词典返回内容分开记录，但不以此绕过产品已确认的释义收藏/导出需求。没有许可时R7–R9相应部分保持开放，不擅自更换供应商或缩减功能。

通过[官方API产品页](https://www.collinsdictionary.com/collins-api)及[申请入口](https://blog.collinsdictionary.com/collins-api-apply-for-a-key/)取得实际产品权限。此前表格未见英汉选项；本轮没有重新提交或推定英汉不存在。申请前需要服务方明确回答：

1. 单用户非商业iOS应用是否可获得英汉内容、美式IPA及带口音标记的音频？实际字段文档和样本是什么？
2. 是否允许仅对用户主动收藏的词条保存释义/IPA/例句，离线查看并导出XLSX、CSV、PDF、Markdown？数量、期限及版权行要求是什么？
3. 音频是否允许缓存、多久；密钥经个人后端代理使用是否符合许可？免费额度和超额停止机制是否适用？

以上是待问清单，没有发送邮件、提交表单或代用户接受协议。取得用户对具体申请/联系动作的授权后，再提供可审阅材料；密钥通过安全配置输入，不粘贴聊天或提交仓库。

## 安装路径：候选与实际结果分开

| 路径 | 本轮官方核实 | 本项目结论 |
| --- | --- | --- |
| Personal Team | Apple说明需在Xcode登录Apple Account，描述文件7天到期后须重建重装 | 可以评估借用Mac的短期验证；当前无Mac，不能保证从Windows/Actions直接完成该流程 |
| TestFlight | 构建需要App Store Connect上传与有效配置；单个build最多测试90天 | 后续可评估会员及更新维护；现在尚未选定或购买，不等于永久安装 |

来源：[Apple开发者账户与Personal Team](https://developer.apple.com/help/account/basics/about-your-developer-account)、[TestFlight概览](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)。会员费用继续按已确认口径独立审批，不计入100元运行月上限；本轮没有重新报价或批准付款。

## 继续执行顺序

1. 先完成可独立准备：转写契约门槛、XLSX兼容性实验范围、真实设备手测所需证据；本轮文档准备到此。
2. XLSX原生写入、附件收集、逐格XML与用户WPS人工检查已通过；无需重复本实验或CI。下一步先核对服务账户/产品权限的实际准备状态，再落实真实接口验证的范围和安全配置。
3. 三类XLSX证据已分别记录，WPS反馈不能扩大为Excel或真机通过。服务密钥只在安全配置中输入；账户申请、真实材料送服务方及收费调用继续按具体范围授权。
4. 真机、API账号/材料上传、词典许可及后端/APNs按各自依赖推进，证据齐全才标记M0完成；不把“已列出待办”当完成。
