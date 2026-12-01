# 项目长期上下文（每次继续开发前先读）

> 本文件是本仓库的项目记忆和工作约定。任何后续会话、代码代理或协作者在修改代码前，都应先阅读本文件与 \`docs/STEAM_UGC_PROTOCOL.md\`，然后以 GitHub 当前 \`main\` 分支为准重新核对状态。聊天记录只作辅助，不代替仓库现状。

## 1. 项目身份与唯一工作仓库

- 项目：Workshop Downloader for iOS（iOS 创意工坊下载器）。
- 唯一目标仓库：<https://github.com/SX103057/111111111111111>
- 默认分支：\`main\`。
- Xcode 工程：\`WorkshopDownloader.xcodeproj\`。
- App target / scheme：\`WorkshopDownloader\`。
- Bundle ID：\`com.sx103057.workshopdownloader\`。
- 最低系统：iOS 16.0。
- 设备：iPhone 与 iPad（\`TARGETED_DEVICE_FAMILY = 1,2\`）。
- **不要再把旧仓库 \`SX103057/WorkshopDownloader-iOS\` 当成当前项目仓库。** 当前唯一仓库就是上面这个数字名称的仓库。

## 2. 产品目标

做一个原生 iOS / iPadOS 创意工坊下载器，目标不是把 APK 或 Android 运行时移植到 iOS。

优先目标：
1. 在 iPhone / iPad 上原生运行，界面使用 SwiftUI。
2. 首版不要求用户登录 Steam；仅处理 Steam 允许匿名访问的公开内容。
3. 先让单个公开工坊条目的详情查询与下载可靠，再实现列表搜索、分页、任务队列和文件管理。
4. 数据来源保持可替换：优先验证补给站服务；Steam 公共协议作为另一个来源和 UGC 下载路径。
5. 尽量支持国内网络直连，但不能把“预期可直连”说成“已验证可直连”。必须在真实网络环境做测试。
6. 主要开发操作尽可能通过 GitHub 和远程 macOS Actions 完成，减少要求用户在 iPad 上手工敲代码、或必须拥有 Mac/Xcode 的步骤。
7. 输出未签名 IPA 只是构建产物；安装前仍需由用户通过自己的合法签名方式签名。

非目标和明确边界：
- 不要求、收集或保存 Steam 密码、Cookie、刷新令牌或其他账号凭据。
- 不尝试访问私有、付费、已删除、被限制或用户无权访问的项目。
- 不绕过 Steam 访问控制、加密、速率限制或补给站的访问限制。
- 不能假定所有 Steam 工坊条目都可匿名下载。
- 不把 Android APK、DEX、Android SO 或 Android 专用 Kotlin/JVM 组件直接塞进 iOS App。
- 不把尚未测试的接口地址、协议猜测或“已编译”写成“端到端已可下载”。

## 3. 用户工作方式与沟通约定

- 用户主要使用 iPad；优先给出实际可在 iPad 上完成的简单步骤。
- 用户编程基础有限，避免把大量手动工程操作丢给用户。能在仓库中直接完成的改动，优先通过 GitHub 文件/提交能力完成。
- 回答中文，客观、直接、短句；区分“已写入”“已编译”“已上传 IPA”“已安装”“真实网络下载验证”这几种完全不同的状态。
- 不要重复询问已在对话或此文件中明确的信息。
- 不要要求用户发送 GitHub PAT、密码、Steam 密码、Cookie、API 私钥或签名私钥。
- 发现仓库公开时，提醒用户不要把密钥、账号数据、私人日志或敏感信息提交进去。仓库当前可见性可能变化，每次重要工作时重新读取 GitHub 仓库元数据，不要仅依赖旧记忆。
- 用户说“继续”时，结合本文件的“当前状态”和“下一步”直接推进，不要重新从零问项目目标。

## 4. 技术路线与架构

### 应用层
- SwiftUI 页面、导航、输入校验、加载状态、错误信息、文件分享。
- 不要在 View 中直接放置复杂网络协议；使用独立客户端与服务层。
- 下载任务应有明确状态、取消、进度和来源信息。

### Core
- \`Core/Models\`：领域模型（工坊条目、版本、下载任务、结果）。
- \`Core/Sources\`：\`WorkshopSource\` 协议与数据源仓库，隔离来源差异。
- \`Core/Downloads\`：任务管理、文件保存、完整性校验、解压与文件导出。
- 后续可以加 SQLite 持久化，但不要在没有需求或测试前过早引入数据库。

### 数据源
- \`Sources/Steam\`：Steam Web API、公开工坊浏览，以及 SteamPipe/UGC 协议客户端。
- \`Sources/SupplyStation\`：补给站客户端；只有在确认接口、许可、参数、响应格式和访问限制后才接入。
- \`Sources/SteamWorkshopClient.swift\` 目前包含公开条目详情查询；后续应按职责拆分，不要无限堆进一个文件。

### 编译与交付
- GitHub Actions 工作流：\`.github/workflows/ios-build.yml\`。
- 使用 GitHub 托管 macOS runner 和 Xcode，构建 generic iOS device。
- 当前工作流输出 \`WorkshopDownloader-unsigned-IPA\` artifact。它不是可直接安装的已签名 App。
- 自动构建以 Xcode 实际退出码和 Actions job 结果为准；只看到 workflow queued / in_progress 不能算成功。
- 构建成功后检查 artifact 是否真实存在、是否过期，并在需要时下载检查 IPA 内部结构。
- 一次逻辑改动尽量合并成一个原子提交，避免逐文件提交造成多个互相竞争的 Actions。更新分支前必须先读取最新 main SHA，并用 expected SHA 防止覆盖其他提交。
- GitHub 写入建议流程：创建 blobs → 基于最新 base tree 创建 tree → 创建 commit → 使用 expected SHA 更新 main ref → 验证 branch tree → 检查 Actions。

## 5. 当前已实现内容（以仓库代码为准）

- SwiftUI 主界面：发现、下载、设置三个标签页。
- Steam 公开详情查询：输入 AppID 和 PublishedFileID，POST 请求 \`ISteamRemoteStorage/GetPublishedFileDetails/v1/\`。
- 对 Steam 返回的 \`file_url\` 支持基本 HTTP 下载，文件存至应用 \`Documents/Downloads\`。
- \`Info.plist\` 已打开 iOS 文件 App 的文件共享与原位打开能力。
- \`WorkshopSource\` 与 \`WorkshopRepository\` 已建立数据源抽象。
- 补给站适配器仍为未配置占位，不应显示成“已接入”。
- Steam 返回 \`hcontent_file\` 时，界面可识别它是 UGC manifest 路径，但完整 SteamPipe 下载仍未完成。
- Depot manifest 解析器已加入，解析 SteamPipe 容器与必要的 Protobuf 字段。
- `SteamDepotManifestArchive.swift` 与 `Vendor/CZlib/` 已加入；只支持单文件 ZIP 的 stored/DEFLATE 两种方法，限制解压大小，检查 CRC32，拒绝 ZIP64、多文件和加密条目。
- `SteamContentDirectoryClient.downloadAndParseManifest` 已连接 CDN manifest 获取、ZIP 解包、manifest 解析和 depot/manifest ID 核对；但还未在真实 Steam 网络样本中验证。
- Steam 内容服务器目录查询和 CDN manifest 候选请求层已加入；目录 GET 显式传入 `cell_id`、`max_servers`、`format=json`，本地筛选符合 AppID 的 `CDN`/`SteamCache` 直连节点，跳过 `use_as_proxy` 节点，按 `weighted_load` 排序、去重。HTTPS 策略：`mandatory` 只用 HTTPS；`optional` 先试 HTTPS 再回退 HTTP；未知值使用 HTTP。没有 request code 时尝试公开路径，遇到 HTTP 401/403 会明确报授权要求，不会绕过限制。
- 当前 CI 8 项 smoke tests 已通过，覆盖 manifest protobuf parser、目录 JSON 解码与筛选、CDN URL 生成、ZIP stored/DEFLATE 解包、CRC 错误及多条目拒绝。合成测试使用 fixture；另有独立的非阻断真实目录 API probe。
- 尚未实现匿名 CM、manifest request code、CDN auth token、代理 CDN 路径、chunk 下载/解密/解压/校验/组装。
- GitHub Actions 已对当前代码完成 Xcode generic iOS 构建、8 项 smoke tests、实时 Steam 目录 probe 和未签名 IPA 上传。每次新增代码后仍必须重新检查新的 Actions 结果。不要把历史构建结果当成当前代码的构建结果。

## 6. Steam UGC 下载的已知真实流程

对于公开条目，\`GetPublishedFileDetails\` 可能返回：
- \`file_url\`：可尝试普通 HTTP 直链下载。
- \`hcontent_file\`：SteamPipe/UGC 清单路径，需要后续协议处理。不能把它当作文件 URL。

上游参考实现显示，UGC 路径通常需要：
1. 从 Steam 内容服务器目录发现可用 CDN。
2. 尝试建立 Steam CM WebSocket 会话并匿名 Logon（仅针对公开内容，不使用账号密码）。
3. 调用 \`ContentServerDirectory.GetManifestRequestCode#1\` 请求 manifest 授权码；可能返回失败或零值，必须按真实响应处理。
4. 需要时调用 \`ContentServerDirectory.GetCDNAuthToken#1\` 获取特定 host 的 CDN token；不能伪造 token。
5. 从 CDN 读取 \`/depot/{depotId}/manifest/{manifestId}/5/{requestCode}\`。在没有有效 request code 的公开 fallback 情况下，可以按已验证实现尝试不带尾部授权码的公开路径；失败时应准确呈现错误。
6. 解析 SteamPipe depot manifest 容器，读取文件元数据、chunk SHA 标识、偏移、长度和 Adler32 checksum。
7. 下载每个 chunk：\`/depot/{depotId}/chunk/{chunkSHA}\`。
8. 按实际格式处理 VZip、VZstd 或 ZIP chunk；若有 depot key 且文件名/chunk 被加密，才可使用该 key 解密。不能把所有 chunk 假定为一种压缩格式。
9. 按 chunk offset 组装文件，并验证长度、Adler32 与文件 SHA-1。
10. 将文件安全写入应用目录；拒绝绝对路径、\`..\` 路径穿越、符号链接逃逸和不合理的超大文件。

**重要：** 公开匿名 CM 会话不等于拥有所有 depot 权限。对受限内容必须停止并返回 Steam 的实际拒绝结果，不能绕过鉴权。

## 7. 重要参考资料与第三方许可

- Steam 官方 \`ISteamRemoteStorage\` 文档：<https://partner.steamgames.com/doc/webapi/ISteamRemoteStorage>
- Steam 官方 UGC / Remote Storage API 文档：<https://partner.steamgames.com/doc/api/ISteamRemoteStorage>
- 协议和 manifest 参考上游项目：<https://github.com/Apricityx/WorkshopAndroidDownloader>
- 上游仓库 \`LICENSE\` 标明 Apache License 2.0。当前 Swift 代码是独立编写的，不能因此误称已移植其 Kotlin 代码。若后续直接复制、改写或移植上游代码，必须先遵守 Apache-2.0 条款：随附许可证、保留适用版权/专利/归属声明，标明被修改文件，并遵守上游 NOTICE（如有）。同时更新 \`THIRD_PARTY_NOTICES.md\`。
- 本项目自身许可证尚未确定；不要擅自声称项目已采用 MIT/Apache 等许可证。

## 8. 开发和质量规则

- 先查证，再实现；先做最小可验证闭环，再扩展。
- 每个协议层必须有单元测试或可复现的 smoke test，不要只靠“编译成功”。
- 解析二进制数据时检查边界、长度、整数溢出、重复字段和未知字段；未知 Protobuf 字段需按 wire type 正确跳过。
- 下载器须设置超时、响应大小限制、并发上限、有限重试和清晰日志；不能无限循环或无限下载。
- 不记录完整 token、Cookie、Steam ID、私钥或任何认证材料。
- 不静默吞掉错误；尤其不能把 403/访问拒绝、manifest code=0、缺少 depot key 等情况伪装成普通网络失败。
- 文件名只允许安全相对路径；不要直接把服务器返回路径拼接到 Documents。
- 下载任务应固定条目 ID、AppID、来源、manifest/版本信息，避免中途错误混用另一来源/版本。
- 所有“国内直连”结论都必须有具体网络、时间和请求结果作为依据。
- 上游代码升级或协议变化时，重新核对许可、diff、构建、测试和错误处理。

## 9. 下一步优先级

1. 找到可公开访问、且 GetPublishedFileDetails 返回 `hcontent_file` 的 Steam Workshop 样本；记录 AppID、PublishedFileID、consumer_app_id 与 manifest 标识的对应关系。
2. 用该样本测试当前无 request code 的公开 CDN manifest 候选路径，记录 HTTP 状态与响应类型；如返回 401/403，停止并进入匿名 CM 授权研究，不绕过限制。
3. 用真实 manifest 响应验证它是否为当前支持的单文件 ZIP 格式，再验证 ZIP CRC、SteamPipe protobuf parser、depotID/manifestID 匹配。
4. 实现匿名 Steam CM WebSocket、Protobuf framing、ClientHello、anonymous Logon、service method 请求/响应和 heartbeat。
5. 实现 manifest request code / CDN auth token / depot key 的获取，并通过日志隐藏敏感字段。
6. 实现 VZip / VZstd / ZIP chunk 处理和 Adler32 校验；再加文件组装、SHA-1 验证与路径安全。
7. 用公开样本端到端验证 UGC，至少覆盖 file_url 与 hcontent_file 两类。
8. 实现公开工坊搜索、分页、详情与 UI。
9. 核实补给站接口后再接入；完成下载队列、取消、暂停策略、断点续传、ZIP 解压、导出与文件管理。
10. 在真实 iPad 和用户实际网络环境做最终验收。

## 10. 最近一次验证快照（2026-12-01）

- 最近一次 CI 验证的代码提交：`9f64f24e358cad353b09de68499ab05f21818aca`。本文件之后可能有仅修改文档的 commit；每次开发前必须重新从 GitHub 读取 `main` ref，不要依赖这里的 SHA 作为当前分支 HEAD。
- 最新代码验证 Actions：<https://github.com/SX103057/111111111111111/actions/runs/46582608689>，对应代码提交 `9f64f24e358cad353b09de68499ab05f21818aca`，结果 `success`。
- Actions 步骤结果：Xcode generic iOS device 构建成功；8 项 smoke tests 通过；实时 Steam 内容目录 probe 成功；未签名 IPA 打包和上传成功。
- 实时目录 probe 日志：appID=570、cellID=0、最多请求 20 个，返回 11 个通过筛选的服务器，类型全部为 `SteamCache`，`https_support` 全部为 `mandatory`。没有把 CDN 主机名写入日志。它只验证目录 API 与 JSON 解码，不验证 manifest 路径。
- 新增目录 JSON fixture 测试覆盖：CDN/SteamCache 类型筛选、AppID 限制、代理节点排除、空/空白 vhost 排除、weighted_load 排序、结果数量限制，以及 mandatory/optional HTTPS 分支。
- Steam API 请求当前显式添加 `format=json`；响应解码和筛选逻辑抽成 `SteamContentDirectoryClient.decodeServers`，方便 fixture 测试。
- 最新 Artifact：`15455363245`，名称 `WorkshopDownloader-unsigned-IPA`，artifact ZIP 152,803 bytes，创建于 2026-12-01 05:24:20 UTC，到期时间 2026-12-08 05:24:18 UTC。
- 已下载并检查本次 IPA：`/mnt/data/WorkshopDownloader-0.1.1-live-directory-unsigned.ipa`，文件大小 156,003 bytes；SHA-256 `b8ec405f3e6fe24639a441b233c38bb76b177c14baec482652d705a4f7d58665`；Bundle ID `com.sx103057.workshopdownloader`；版本 `0.1.0 (1)`；MinimumOSVersion `16.0`；UIDeviceFamily `[1,2]`；Mach-O CPU type arm64；未包含 `_CodeSignature`，属于未签名 IPA；文件共享与原位打开均开启。
- 构建日志中的 `AppIntents` metadata skipped 警告因 App 不依赖 AppIntents.framework，不影响构建。GitHub Actions 依赖另有 Node.js/punycode/url.parse deprecation warnings；不属于 App 运行时错误。
- 中间尝试的 Actions run `46582449941` 因我写入的 YAML `run:` 字段引用格式错误而立即失败、未创建 job；随后在 commit `9f64f24...` 修为 block scalar，并由上述成功 workflow 验证。
- 当前仍未真实验证 Steam CDN manifest 响应格式、request code/CDN auth token、匿名 CM、chunk 下载/解密/解压/校验/组装。`downloadManifestPayload` 的 64 MiB 限制目前是在 `URLSession.data(for:)` 完整缓冲后检查，不是流式内存上限；后续应改为流式或 delegate 限制。
- ZIP 解包器仍只支持单文件 ZIP 的 stored/DEFLATE，默认解压上限 64 MiB；拒绝 ZIP64、加密、多磁盘、多文件与未知压缩方法。
- 当前客户端仍跳过 `use_as_proxy` 节点，不实现代理模板；补给站适配器仍为未配置占位。
- 仓库最新元数据显示 visibility 为 `public`；提交前检查是否含凭据或私有数据。
## 11. 每次会话结束前必须更新本文件

更新以下内容：
- 当前代码已经实现什么；
- 哪些功能尚未实现；
- 当前 main 的 commit SHA；
- 最近一次有效构建的 Actions URL、结果和 artifact ID/过期日期；
- 已发现但尚未修复的警告/缺陷；
- 下一项最小可验证任务。

不要把计划写成完成状态。
