# M0：XLSX 写入方案决定

核实日期：2026-11-05。iOS18/Swift实验已通过运行#9：固定libxlsxwriter v1.2.4，原生写入、附件导出与1000行/13列逐格XML检查均通过。用户已反馈WPS正常打开且指定内容显示正常；Excel未单独测试，不是M4产品导出已实现。初次文档判断和各轮历史保留于下方，当前结果以末尾为准。

## 文档级决定

优先采用上游 **jmcnamara/libxlsxwriter，锁定v1.2.4**，直接通过SwiftPM使用C接口，不叠加Swift包装库，也不自行实现ZIP/Office XML。理由：已有写字符串/换行格式能力，上游直接提供Package.swift且仍有维护记录。初次仅为候选选择；后续已获准的运行#9通过iOS18.5模拟器编译/链接、写入和XML检查。实际查看器、真机及M4完整产品行为仍须独立验收。

## 至多两个候选

| 候选 | 已核实 | 取舍 |
| --- | --- | --- |
| libxlsxwriter | v1.2.4清单使用Swift tools5.7，提供libxlsxwriter库目标，包含ZIP辅助源码并链接zlib；官方有iOS/Swift使用说明。发行页当前列v1.2.4为Latest；本轮主分支最近提交为2026-07-07 | 优先；无需额外Swift包装层。清单未声明具体iOS最低版本，仍需本项目Xcode/模拟器/真机验证 |
| SwiftXLSX（3973770） | 清单声明iOS10、Swift tools5.5，另依赖ZipArchive 2.3..<2.5；主分支最近提交为2024-04-10 | 不选。上游相对较久未更新，本轮未取得明确LICENSE文件；不能仅凭公开源码推断获准再分发 |

证据：[libxlsxwriter固定版本清单](https://github.com/jmcnamara/libxlsxwriter/blob/v1.2.4/Package.swift)、[发行记录](https://github.com/jmcnamara/libxlsxwriter/releases)、[iOS/Swift安装说明](https://libxlsxwriter.github.io/getting_started.html)、[上游最近提交](https://github.com/jmcnamara/libxlsxwriter/commit/3227eb0c1556ba41d94605a7abee0e097782d10a)；[SwiftXLSX清单](https://github.com/3973770/SwiftXLSX/blob/main/Package.swift)、[SwiftXLSX仓库文件](https://github.com/3973770/SwiftXLSX)、[其最近提交](https://github.com/3973770/SwiftXLSX/commit/6414cb5f3827a99bfcde2a26f2ecb2c0a35b4982)。这些日期是本轮读取时点记录，不能保证以后没有新提交。上游发行说明称版本为序列号而非SemVer，因此使用精确版本而非自动升级范围。

## 数据与授权边界

- 所有用户选文、译文、备注等文本字段显式调用`worksheet_write_string`；官方另有独立的公式写入函数，因此`=1+1`、`+...`、`-...`、`@...`等用户文本不走公式接口。最终须检查生成的单元格类型与公式节点，不只查看显示值。[字符串与公式API](https://libxlsxwriter.github.io/worksheet_8h.html)
- 该API支持UTF-8 Unicode；中文、IPA及Emoji按字符串写入，换行配合`format_set_text_wrap`。字符正确并不保证所有查看器都有对应字体，实际显示须用Excel/WPS打开核验。[格式API](https://libxlsxwriter.github.io/format_8h.html)
- 每次写入及`workbook_close`均检查返回错误，确认临时文件完整后才交给分享；错误和超长单元格不能静默截断或伪报成功。库接口文档不代表本项目已实现这些检查。
- 上游主体为FreeBSD许可；其打包组件还列有其他许可，包括tmpfileplus的MPL2.0等。接入时保留实际固定版本的许可证与第三方声明，不简化成“全部BSD”。[上游许可证及组件清单](https://github.com/jmcnamara/libxlsxwriter/blob/v1.2.4/License.txt)
- 这是写入库许可，不授予柯林斯词典内容收藏/导出权；内容授权仍按M0_SERVICE_READINESS.md处理。

## 接入前的最小验收

1. 独立验证SwiftPM v1.2.4在现有Xcode及iOS18目标的解析、链接、模拟器构建，确认实际导入模块与临时目录配置，不引入CocoaPods。
2. 写出含1000条数据的工作簿；覆盖中文、`/ˈlɜːrnɪŋ/`、Emoji、多行、引号、公式样式文本和长句。检查ZIP/XML中的文本类型及无用户公式，再用Excel/WPS打开，要求无修复提示、无错列、无公式执行。
3. 验证写入失败、空间不足、超长字符串、取消分享；原收藏不变，失败不遗留假成功文件。记录设备、内存/耗时及实际结果。

以上均未执行；M0不能因选出候选库而标记通过，本轮也没有将依赖加入M0Probe或扩大到M4导出实现。

## M0实验范围（2026-11-05，已执行一次，修正待复验）

目的：验证候选在现有iOS目标可编译链接、写出符合需求的真实XLSX。它是M0兼容性实验，不实现M4生词本/收藏/导出界面。现有5项Core和8项原生测试作为回归证据。

修改范围：

- 仅向M0验证工程的测试目标接入上游精确v1.2.4、锁定解析结果并保留固定版本许可证/第三方声明；App界面与运行依赖不添加XLSX能力。
- 增加一个原生写入测试及标准库ZIP/XML校验脚本。使用自造1000行、13个统一导出字段；覆盖中文、IPA、Emoji、多行、逗号/引号和公式样式文本。没有词典正文或个人学习记录。
- 测试通过才把单个测试.xlsx从模拟器复制到CI检查步骤，逐项解析行列数、原始文本和单元格类型，确认没有用户公式节点；写入/关闭错误必须使测试失败，附一个可控的无效目标路径失败用例。
- 手动工作流增加上述步骤，运行一次、20分钟上限；不自动重试。仅保留测试.xlsx及精简证据，产物留存1天，不上传音频/PDF、完整App或密钥。

成功标准：固定依赖解析/编译/链接成功；原生生成文件成功；Python标准库检查1000条和13列一致，特殊文本逐字恢复、无公式；原有回归测试通过。打开Excel/WPS无修复提示属于单独人工查看证据，无法打开时不得标记通过。失败记录原始错误和输入提交，不额外自动消耗一轮CI。

用户已明确回复“允许执行该实验”，批准本范围的代码、依赖下载、私库提交及一次云运行。材料不送第三方转写/翻译，无API充值、部署或会员购买。


### 编码准备与本地证据

仅向hosted XCTest链接libxlsxwriter v1.2.4，精确提交2894634d65cee6021901a165bfc2bb0fad6da193；App功能源码及Core Swift Package不变。Package.resolved已固定版本/提交，工作流使用-onlyUsePackageVersionsFromResolvedFile，生成后再次校验锁文件。固定版本License.txt按原始字节保存，Git blob=50010a345abea9e3082f3c7fd89cf7bcf5f9c1ef。

新增XLSXProbeTests两项：1000行13列字符串写入及写入/关闭返回值检查；不存在父目录的保存目标必须返回文件创建错误。使用App可写临时目录配置tmpdir。verify_xlsx.py逐格比对原生保存的期望文本，拒绝公式/非文本单元格，检查行列/地址、Unicode/换行/首尾空格和换行样式。自检覆盖共享字符串、内联字符串及公式/数字拒绝，不拿自检夹具当真实XLSX生成证据。

本地verify_project.py通过：51对象、10个Swift源文件，测试专属链接、版本锁及许可证哈希通过；校验器自检通过。本机无Swift/Xcode，新增原生两项尚未编译。当前无YAML解析库，不声称本地完成工作流语法解析，平台执行结果另记。手动工作流仅新增表格实验步骤和一天留存的自造XLSX/JSON产物，20分钟上限，无自动重试。


### 运行#6结果：未通过，修正待复验

[实际运行](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41990564940)使用提交87ea1d5415ead7fa0a29a497f24c2e5c57c4ae69，Xcode16.4/Swift6.1.2。固定1.2.4解析成功；Core5项、静态检查和校验器自检通过。XLSXProbeTests第23行将const指针错误转为可变指针，Swift编译失败，hosted测试未运行，未生成文件，XML检查及产物留存均跳过。

已把该行改为options.tmpdir = temporaryPath；仍在同一withCString闭包内完成所有C调用，借用生命周期不变。修正后的本地静态/校验器自检通过，但尚未再次原生编译。下一次只复验同范围，不增加用量；需用户确认另一次20分钟上限云运行，禁止自动重试。实际表格/字体与Excel或WPS打开仍无证据。


### 运行#7：Swift编译错误消除，架构链接失败

[复验](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41996375869)使用805156de，Core5项和校验器自检通过；指针赋值不再编译报错。链接器明确忽略仅arm64的libxlsxwriter.o，因为M0测试还构建x86_64；未解析的C符号来自此不匹配。原生测试和XLSX生成仍未执行，产物为空。

已补齐项目Debug的ONLY_ACTIVE_ARCH=YES，按当前destination构建，与包的活动架构一致；[Apple建议](https://developer.apple.com/documentation/technotes/tn3117-resolving-build-errors-for-apple-silicon)也区分Debug为Yes、Release为No。未改Release、Swift测试、固定包版本或工作流；未排除任何CPU。现有静态检查覆盖该Debug设置，本地通过，实际链接及写入修正仍需另一次获准复验。


### 运行#8：iOS原生通过，完整文件验收仍开放

[运行#8](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/41998291947)在cf1b3fe2上通过5项Core/10项hosted，iPhone16/iOS18.5实际写出50,299字节XLSX，1000行/13列写入及关闭检查通过，无效目标保存错误用例通过。指针与Debug架构问题已在本次原生执行中验证消除。

整体仍失败：simctl查询已关闭的模拟器容器失败，文件未收集，XML逐格和产物上传未执行，无下载产物。不能将“成功写入字符串”当成已逐格恢复Unicode/公式样式文本，更不能声称WPS打开通过。

已准备改用XCTest keepAlways附件、显式xcresult和xcresulttool导出；新collect_xlsx.py只选取自造表格/期望数据，原XML检查和一天留存范围不变。附件收集自检及原静态检查通过，新收集流程尚未原生复验；下一步只申请一次相同实验复验。


### 运行#9：原生与实际文件自动化验收通过

[运行#9](https://github.com/zhangsir56-crypto/English-Translate-App-M0/actions/runs/42001380616)验证01b4c973：5项Core、10项hosted通过，附件导出、二文件收集、原XML检查和一天产物上传均success。表格50,299字节，1000条/13列、13,013个文本单元格逐字一致、0公式；Unicode/多行/首尾空格及换行格式检查通过，无效目标保存错误用例通过。实际文件位于../M0Probe/build/run9/probe.xlsx；本地ZIP摘要与GitHub产物API一致，详见M0_STATUS.md。

候选的固定版本编译/链接/iOS原生写入与文件内容已获得证据，可作为后续M4优先采用方案；实际WPS/Excel打开仍为独立缺口。本机UI工具在尝试打开前出现焦点/缓存/截图错误，未查看文件，不修改云端报告中的viewer_opened=false。没有实现产品导出界面、持久化或分享，CSV/PDF/Markdown未因此通过。


### WPS人工验收已补齐（2026-11-05）

用户确认运行#9的实际probe.xlsx正常打开、无修复提示，C2中文/Emoji、E2音标正常，B2按文本显示“=1+1”。按用户人工反馈记为基础WPS打开通过；并非代理成功操作WPS或Microsoft Excel实测，WPS版本未记录。

结合运行#9的原生/XML证据，本轮M0写入库兼容性实验通过，后续M4采用固定libxlsxwriter v1.2.4已有依据。实际生词本、分享、四种导出、长文版式与全部异常验收仍在M4实现后进行。云端原始report.json的viewer_opened=false保持不变，人工反馈单独留证。
