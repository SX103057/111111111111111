# Workshop Downloader for iOS

面向 iPhone / iPad 的原生 SwiftUI Steam Workshop 下载器。首要应用场景是《Slay the Spire 2》（STS2，AppID `2868840`），下载协议保持通用。应用只处理所选来源实际允许访问的内容，不要求用户输入 Steam 登录凭据，不绕过访问控制、不伪造授权。

## 当前开发状态

- 当前开发分支：`feat/pics-workshop-depot-integrated`。完整 Mod ZIP 导出已实现；提交 `963d6e2d4cd2e1eb96bff7d4dae3812340ac492b` 修复多个 Mod 之间的分享 URL 状态串扰。提交 `cafd888a98b30fe3f4d1df93827b14e1ba5527dc` 将手动真实 UGC 探针总输出限制统一为 32 MiB、单个 Manifest/Chunk 8 MiB。提交 `c691b707013025a148757867aa119913aebe5be5` 开始接入来源版本检测；`a74e7e8a3e656eace5fd588710b2d486dbc98f41` 修正下载历史写入参数顺序；`dd05cc858a005a80d922d4b3f4b381d87ed8088d` 补充版本令牌持久化断言并修正结果措辞；`21cbb74b8f90e72526589a1954d19b1027bd00e3` 接入补给站描述符 `versionId`，使用 `wrev2` 保存；`d9bc7a8ba41770002506d04952aa8612fde6b4fb` 加强缺失远端身份字段时的未知状态；`3bba573321a14dfdd0cd6380046df4b504d23b21` 补充 DIRECT 解码、持久化和兼容测试；`81cb628bfa2e3960972677536cae3325b1dde775` 加强 Steam Manifest 身份缺失时的未知状态；`24eb0197ecc4c8a41b1363c35df872395abe0526` 补充 Steam 时间戳回退边界测试；`ccacee7fd5ac128b6b815752a508bd46938167db` 接入 Steam 页面声明的 Required Items 前置 Mod 展示。
- PR [#2](https://github.com/SX103057/111111111111111/pull/2) 仍为 Draft / Open，未合并；默认分支 `main` HEAD 为 `f01900b5d8be74e34fc3ac2f611a430ef0d77e97`。
- ZIP 分享状态隔离 CI：[Run #408 / 47654680805](https://github.com/SX103057/111111111111111/actions/runs/47654680805)，UGC 32 MiB 探针边界 CI：[Run #409 / 47655310526](https://github.com/SX103057/111111111111111/actions/runs/47655310526)，真实 UGC 首次传输：[Run #410 / 47655813482](https://github.com/SX103057/111111111111111/actions/runs/47655813482)，UGC 临时目录清理 CI：[Run #411 / 47657409940](https://github.com/SX103057/111111111111111/actions/runs/47657409940)，以上均为 **success**。版本检测主体 CI：[Run #413 / 47658112937](https://github.com/SX103057/111111111111111/actions/runs/47658112937)，版本持久化 CI：[Run #415 / 47658733410](https://github.com/SX103057/111111111111111/actions/runs/47658733410)，补给站版本身份扩展与回归：[Run #421 / 47662802599](https://github.com/SX103057/111111111111111/actions/runs/47662802599)，Steam Manifest 缺失回退边界与最终 CI：[Run #423 / 47663178827](https://github.com/SX103057/111111111111111/actions/runs/47663178827)，Required Items 只读前置 Mod 展示：[Run #424 / 47746803103](https://github.com/SX103057/111111111111111/actions/runs/47746803103)，均为 **success**。Run #424 的 73 项 smoke tests、Release build、直链下载集成测试、Steam/STS2/补给站在线探测和 IPA 上传全部通过。Run #412、#414、#417 的早期问题已在后续提交修正；Run #419、#420、#422 因后续提交触发而取消。
- `testDownloadArchiveExporter` 在 smoke suite 的重复执行轮次中均 PASS：标准 CRC32、ZIP 结构、UTF-8 中文路径、文件清单、逐文件原始字节一致性、路径穿越拒绝、符号链接拒绝和归档大小限制均有覆盖。
- 最新 IPA artifact（Run #424）：[16028940337](https://github.com/SX103057/111111111111111/actions/runs/47746803103/artifacts/16028940337)，1,116,895 bytes，Artifact ZIP SHA-256：`4fa96d5d4e99495953007c4c60f74a761e15b54dcaaad4639352d6b55f2b0465`，到期时间 `2026-12-14T04:08:44Z`。**IPA 未签名，安装需使用自己的合法签名方式。**
- 完整 ZIP 导出已接入下载历史：后台流式写入临时目录，完成后提供 iOS 分享面板入口；ZIP 保留 Mod 内部相对路径和 UTF-8 文件名，采用 STORE（不压缩）/ZIP32，单个归档数据量上限 2 GiB，不支持 ZIP64。
- 用户反馈下载进度和完成提示表现正常；跨 Mod ZIP 分享入口回退问题已修复并通过 Run #408 CI。用户最新反馈认为该问题应已解决；仍需在真实文件上确认 A、B 两份 ZIP 的内容身份及 Files 保存结果。
- Steam STS2 在线授权样本仍是 6 个请求中 5 个具备 Manifest 元数据，5 个 Manifest Request Code 均返回 `EResult=15 (AccessDenied)`；没有获取这些 STS2 样本的 Steam Manifest/Chunks。
- 补给站真实 CDN UGC 传输已在 Run #410 首次端到端成功。workflow_dispatch 请求的默认条目 `3847749746` 描述符标记文件大小为 1,181,276,194 bytes，超过 32 MiB 探针上限；探针据此自动回退并选择公开目录小样本 `3851749171`（advertised 1,706,730 bytes）。该样本实际下载成功：AppID/DepotID 2868840，ManifestID `2699260170733534171`，Manifest 解包后 2 个文件、3 个唯一 Chunk，最终文件输出 1,706,730 bytes，逐文件 SHA-1 校验通过。该结果证明补给站 UGC 下载链路在这个小样本上真实可用，但不证明默认条目 `3847749746`（约 1.18 GB）已下载，也不代表所有条目均可用。32 MiB 总输出/8 MiB Manifest 或单 Chunk 限制仍保持。
- 仓库可见性当前为 **Public**，GitHub 仓库 license 元数据为空（尚未指定许可证）。公开仓库提交前必须检查是否包含密钥、账号凭据或私人数据。
## Workshop 浏览与排序

已接入 Steam Community Workshop 浏览页解析（SSR JSON，兼容旧 HTML fallback）、关键词查询、分页、AppID 过滤和详情查看。STS2 在线探测确认以下五种排序均可返回 30 项并支持下一页：

1. 热门（7 天）
2. 热门（30 天）
3. 最多订阅
4. 最近更新
5. 最新发布

请求排序由 Steam 服务端决定，客户端保留服务端顺序，不自行重排。公开 SSR 数据可用于展示的指标：
- 累计订阅：`lifetime_subscriptions`
- 累计收藏：`lifetime_favorited`
- 浏览量：`views`

这些指标仅用于信息展示，不代表新增了对应的服务端排序。当前没有确认可用的下载量字段，因此不会把订阅数标成下载量。缺失字段保持为空，不伪造 0。

## 下载来源与能力

### Steam Community

- Steam 公开工坊条目详情查询（AppID + PublishedFileID）。
- Steam PICS AppInfo 解析 `depots.workshopdepot`。
- 匿名 Steam CM 会话、manifest request code、CDN token 与 depot key 请求。
- Steam Depot Manifest 解析、chunk 解密/解压、Adler32 / SHA-1 校验及事务式文件组装。
- 普通公开直链下载，应用自有 staging 文件默认上限 256 MiB。
- Steam Manifest 明确返回 AccessDenied 时，持久化为独立失败类型并展示授权拒绝说明；不把普通网络错误误标为授权问题，也不尝试未授权 CDN 回退。

### Spire Supply Station（尖塔补给站）

- 已接入公开目录、条目详情和下载描述符 API。
- 描述符支持 UGC / DIRECT 模式；下载会校验 AppID、PublishedFileID、内容版本和描述符身份。版本记录额外保存描述符 `versionId`（若服务端提供），与 Manifest ID、`contentVersion` 一起作为远端版本身份线索。
- UGC 路径支持 manifest/chunk 获取、CDN token 刷新、文件组装与完整性校验；DIRECT 路径使用受限 HTTPS 下载。
- 下载任务使用独立来源标识和历史记录，不与 Steam Community 来源静默互换。
- 在线已验证：STS2 目录、条目详情、UGC 下载描述符和一个真实 CDN UGC 文件传输可用。Run #410 成功样本 ID `3851749171`，文件数 2、实际输出 1,706,730 bytes、逐文件 SHA-1 校验通过；请求的默认 ID `3847749746` 因超过 32 MiB 探针限制而未传输。
- 已添加手动在线 UGC 传输探针：仅 UGC 模式执行，Manifest/单 Chunk 上限 8 MiB、总解码和输出上限 32 MiB，文件只写入 runner 临时目录，不上传文件内容。Run #410 已实际执行一次，详情见上；当前代码已增加显式清理后的存在性检查，Run #411 验证通过。
- **UGC 模式的真实 CDN 文件传输已对公开小样本完成一次端到端验证。** DIRECT 模式尚未做真实 CDN/文件样本验收；UGC 结果也不代表所有工坊条目都可下载。在线描述符成功与真实文件传输成功仍须分别记录。

### 猫站

猫站与尖塔补给站是不同来源。目前没有把猫站作为独立网络数据源接入本应用；不能把补给站适配器的完成状态说成猫站已接入。

## 任务、历史与文件安全

- 持久化 FIFO 下载队列：单活动传输；取消当前项后保留后续任务；重试从头开始并排到队尾；重启后未完成任务标记为中断，不自动续跑。
- 支持下载进度、取消清理、失败回滚、已完成下载历史与系统分享。
- Steam 工坊详情会读取页面明确标记的 `RequiredItems` 区块，并在下载前以只读列表展示所声明的前置 Mod 和详情链接；列表不可读取与明确为空是两种状态。当前不会自动下载前置项，也不会把合集成员或“依赖此项目的作品”当作当前 Mod 的前置。
- 完成下载时保存来源版本基线：Steam 优先记录 `hcontent_file`/Manifest 标识，缺失时使用远端 `time_updated`；尖塔补给站记录 `contentVersion` 与 Manifest 标识。
- 下载历史中的 Steam/尖塔补给站记录提供只读“检查更新”。Steam 优先比较 `hcontent_file`/Manifest；历史基线本来没有 Manifest 身份时才用远端 `time_updated` 回退。若曾保存 Manifest 身份而远端缺失，只有更新时间明确变晚时提示可能更新，否则返回未知。补给站比较 `contentVersion`、`versionId` 与 Manifest ID。补给站新版令牌使用 `wrev2`，仍兼容读取旧 `wrev1`。已保存的身份字段若远端缺失、旧历史无版本基线或字段无法比较，均显示“无法确认”。检查不会自动覆盖本地文件。
- 已完成下载记录提供逐文件分享入口（最多显示前 3 个文件），并新增“导出完整 Mod ZIP”，可将该记录追踪的全部文件打包后通过 iOS 分享面板导出。
- ZIP 使用流式写入和 CRC32 前后核验；保留 Mod 内部相对路径和 UTF-8 文件名，不包含 App 的 Downloads/item 前缀。当前为 STORE 无压缩 ZIP32，归档数据上限 2 GiB，不支持 ZIP64。
- 导出只使用该历史记录登记的普通文件；拒绝路径穿越、符号链接、跨下载目录混合打包和超限归档。ZIP 暂存于应用临时目录，完成后可通过系统分享。
- 删除历史时，只清理受该记录追踪的文件和空目录；保留共享目录、无关下载和未记录文件。
- 历史路径的读取、登记和删除会拒绝符号链接路径，避免内部链接把操作转向另一份文件。路径检查采用逐组件 `lstat`；它不是对所有并发路径替换（TOCTOU）竞态的原子防护。
## 验证边界与已知限制

- 在线公开样本 AppID `646570` 的匿名 CM 登录及 manifest request-code 调用获准；一个公开样本此前完成过 manifest 获取与解析、depot key、VZstd chunk 解码、文件组装、SHA-1 校验及暂存写入。这不代表所有游戏和条目都兼容。
- 本轮 STS2 在线授权探测请求 6 个条目，其中 5 个具备 manifest metadata；5 个 manifest request-code 均返回 `EResult=15 (AccessDenied)`，未获取 STS2 manifest/chunks。必须尊重该访问结果，不使用他人凭据或尝试绕过。
- Steam Community 搜索结果可能命中完整描述，而不只标题、标签或短简介；当前查询结果不应只按标题/标签在本地过滤。
- 当前不支持 VZd / VSZd 增量 patch、暂停/断点续传或并发下载。完整 ZIP 导出为打包导出，不等于压缩下载或安装 Mod。
- 一个公开样本的完整下载成功不等于所有游戏、工坊条目和网络环境均兼容。
- ZIP 导出已通过 CI 的系统 unzip 结构/CRC 检查和 Python zipfile UTF-8 路径、字节一致性测试；尚待 iPad 真机验证分享面板。
- Steam 与补给站来源版本令牌比较、Steam Manifest 缺失回退边界、wrev2 写入/重载、旧 wrev1 兼容、UGC/DIRECT `versionId` 解码、远端身份字段缺失时返回未知，已通过 Run #423 的 72 项 smoke tests。RequiredItems 解析、去重、相对链接、标题清理、当前项排除、区块缺失/显式空列表区分已通过 Run #424 的 73 项 smoke tests。版本检测与真实 Steam 页面前置列表仍待 iPad 真机验收；当前只展示，不自动下载。检测的是来源提供的版本标识或远端更新时间变化，不等于证明文件字节必然不同；重新下载后的文件完整性仍以 SHA-1 等内容校验为准。
- 项目许可证尚未指定。引入第三方代码前必须检查许可和声明要求。

## STS2 文件说明

下载器负责获取和导出文件，不在 iOS 上加载或执行 Mod。STS2 Mod 可能包含 JSON manifest、DLL、PCK 等文件，具体取决于 Mod；下载器保留 manifest 中的相对目录结构，不擅自改名或合并。导出到运行游戏的电脑后，按游戏自身的 Mod 安装方式处理。

## 构建

使用 macOS 与 Xcode 打开 `WorkshopDownloader.xcodeproj`，选择 `WorkshopDownloader` scheme。

```sh
xcodebuild \
  -project WorkshopDownloader.xcodeproj \
  -scheme WorkshopDownloader \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

GitHub Actions 生成未签名 IPA。安装前需使用用户自己的合法签名方式完成签名。

## 下一步

1. 使用合法签名方式安装 Run #424 IPA，在 iPad 确认真实 Steam 页面上的 RequiredItems 是否稳定展示，检查有前置、明确无前置、页面信息缺失三种情况。
2. 验证下载详情不会自动下载前置项；确认查看链接能打开对应 Workshop 条目。
3. 在 iPad 回归版本检测、ZIP 分享面板、Files 保存、A/B 多 Mod ZIP 内容身份、浏览/详情/队列/取消重试/历史删除及空目录清理。
4. 对 Steam STS2 Manifest AccessDenied 保留准确错误，不使用他人凭据或尝试绕过访问控制；合集解析、批量下载、自动补齐前置、暂停续传、并发和 VZd/VSZd 增量补丁均未实现。
5. 每次应用代码变更均以精确 commit SHA 对应的 CI 结果为准；协议修改前继续阅读 `PROJECT_CONTEXT.md` 与 `docs/STEAM_UGC_PROTOCOL.md`。
