# Workshop Downloader for iOS

一个面向 iPhone / iPad 的原生 SwiftUI Steam Workshop 下载器，**首要应用场景是《Slay the Spire 2》（STS2，Steam Workshop AppID 2868840）**，底层下载协议仍保持通用。用户输入工坊条目 ID 后查询并下载公开内容；当前不支持关键词搜索。首版 Steam 路径不要求登录，只处理 Steam 实际允许匿名访问的公开条目；不会绕过访问限制、伪造授权或规避限速。

## 当前状态

项目已具有可构建的 iOS App、Steam 公开工坊条目详情查询、普通直链下载，以及 SteamPipe UGC 下载核心链路。

**请区分已验证代码与最新待测提交：**

- 最新完整验证的应用代码：`63f5b68b8253bf448df02f4340f82aec8e6d3c00`（Actions Run 152）。
- 注意：Run 152 后仅测试代码增加了三条旧版任务的迁移排序回归（提交 `d3c677ca3785bbf6beefe172a44196e9d73b5048`），应用源代码未变；该扩展测试已由 Run 153 全部通过。Xcode 26.6 iOS arm64 Release 编译、30 项 Smoke Tests（含 FIFO 重试排队到队尾、取消后保留下一项、旧任务 JSON 迁移和无效旧数据不写回）、直链/HTTP 限制测试、Steam 在线探测和一个公开 Workshop 样本的完整下载均通过。
- Run 152 再次验证在线公开样本 AppID 646570 / PublishedFileID 3677098410：匿名 CM 授权、manifest 获取与解析、32-byte depot key 授权、VZstd chunk 解码、文件组装、SHA-1 校验和暂存写入成功。PICS 十个 AppID 的探测也全部成功；这仍是有限样本，不构成所有游戏通用性的证明。
- Run 137 已验证精确大小边界：1024 字节恰好达到上限时接受；1025 字节时拒绝。Content-Length 和 chunked 两种响应均通过，且超限后清理 staging 文件。Run 137 同时验证 CDN/CM/Workshop 三类有界响应体、10 个 AppID 的 PICS AppInfo、匿名 CM 登录及一个公开 Workshop 样本的完整下载。
- 最新功能提交：`c75eb2f20439aee5053f2ef8300d79ee9bcaaabe` 已由 Actions Run 138 验证通过：超限错误已本地化，设置页展示 256 MiB 普通直链上限，错误文案断言通过。Run 138 已重新验证全部 28 项 smoke tests 和公开样本下载流程。
- 最新功能提交：`19d6d3900c434adcf63f1be3255c404487f46ae0` 增加跨来源的已完成下载历史、重启恢复和文件相对路径校验；Actions Run 139（ID `46988580819`）已通过全部 29 项 smoke tests，含新增历史测试。
- 下载历史文件分享提交：`c0a514d4ffdcc9fc8017c911d3212dae60ed231e` 加入安全文件解析与系统分享入口，并通过外部符号链接/文件缺失测试；Actions Run 142（ID `46990193597`）已完整成功，unsigned IPA artifact `15665465176`。
- 持久化任务状态账本：`607e5f9f9ec0cc862d237ba818b34432e187ef38` 新增 queued/running/completed/failed/cancelled/interrupted 状态，并接入普通直链与 SteamPipe 下载流程；Run 143（ID `46991541744`）的 30 项测试和完整 CI 已通过。unsigned IPA artifact `15665302515`。
- Steam 任务重试入口：`773aa53771a4618604f5c28b02e78dec71c98c78` 为失败/取消/中断任务添加“从头重试”，重新查询当前条目详情，再按原下载方式执行；Run 144（ID `46992007387`）已通过完整 CI。
- Pull Request #2 仍为 Draft，尚未合并。整合分支从当前 main 建立；main 尚不包含该分支全部改动。提交数量会随文档和测试更新变化，以 GitHub 当前 compare 结果为准。
- Run 153（测试提交 `d3c677ca3785bbf6beefe172a44196e9d73b5048`；应用源代码仍为 Run 152 验证的 `63f5b68b8253bf448df02f4340f82aec8e6d3c00`）再次完整通过 CI，并扩展了三条旧任务的稳定迁移排序测试。最新 unsigned IPA artifact：`15668399043`，636,202 bytes，ZIP SHA-256 `a9abab5346a10f38f335042e72e8cdad1fac30a0419e56533053566a1a267a1f`；[下载未签名 IPA 构建产物](https://github.com/SX103057/111111111111111/actions/runs/46998624994/artifacts/15668399043)，有效至 2026-12-09 23:55:16 UTC。CI 生成的是未签名 IPA。尚未完成真实 iPad 实机安装、运行和目标网络环境测试。

## STS2 专项说明\n\n- STS2 Steam Workshop AppID：`2868840`。发现页默认填入该 AppID，但仍允许修改为其他 Steam 游戏。\n- 当前下载结果保存在 App 的 `Documents/Downloads/Workshop-{PublishedFileID}` 目录，保留 Steam manifest 中的相对目录结构，便于导出后人工整理。\n- STS2 Mod 常见组成包括 JSON manifest，以及按 Mod 需要提供的 DLL / PCK；不是每个 Mod 都必须同时包含三者。下载器不修改、合并或重命名 Mod 文件。\n- iOS 下载器只负责获取和导出文件，不在 iOS 上加载或执行 STS2 Mod。将文件转移到运行 STS2 的电脑后，仍需按游戏的 Mod 安装方式处理。\n- 目前已在真机验证的 `3677098410` 属于 AppID `646570`，**不是 STS2 样本**。STS2 专项端到端验收仍需使用 AppID `2868840` 下的真实公开条目。\n\n## 已验证能力

- Steam `GetPublishedFileDetails` 公开条目查询；检查可见性和 banned 状态。
- Steam 内容服务器目录查询、候选 CDN 筛选和有界 HTTP 响应读取。
- 匿名 Steam CM 连接、manifest request code、CDN token 与 depot key 请求。
- Steam PICS AppInfo 解析，读取 `depots.workshopdepot`；十个 AppID 的在线样本均成功返回 workshopdepot（样本结果不代表所有游戏必然相同）。
- Steam Depot Manifest 解析、加密文件名处理、chunk 解密/解压、Adler32/SHA-1 校验。
- 磁盘分块暂存与事务式文件组装；限制 chunk、单文件和聚合输出大小。
- 普通直链下载改用 `URLSessionDataTask` 分段接收并写入应用自有 staging 文件；默认上限 256 MiB，超限前检查累计字节，完成后才发布文件，取消/错误清理 staging。
- 本地 HTTP 集成测试覆盖正常内容/进度、取消、404、已知 Content-Length 和 chunked 超限及 staging 清理。

STS2 的专项测试计划与文件结构要求见 [`docs/STS2_PRODUCT_REQUIREMENTS.md`](docs/STS2_PRODUCT_REQUIREMENTS.md)。\n\n## 重要限制

- 当前 UI 仍以手动输入 AppID 和 PublishedFileID 为主，不是完整的 Steam Community 搜索/浏览器。
- 普通直链下载的 256 MiB 上限约束应用自有 staging 文件，不等于约束 URLSession 内部网络缓冲或单次回调 Data 的内存大小。
- VZd / VSZd 属于 Steam 增量 patch 流，不是普通完整 chunk 的独立压缩格式。当前应用下载所选 manifest 的完整内容，不依赖增量 patch；未来如需增量更新，需先实现源 manifest/chunk 缓存和 Steam patch 元数据流程。
- 一个公开样本的端到端成功，不代表所有 Workshop 项目的 depot 映射、权限或数据格式都兼容。
- 匿名 CM 登录成功不代表任意 depot 都公开；Steam 返回 401/403 或权限拒绝时必须停止。
- 补给站数据源仍是待核实事项：确认接口、许可、访问限制和响应格式后再决定是否接入。
- 猫站本地更新仓库目前可作为特定游戏的更新元数据/热门 ID/作者索引参考；其动态下载描述符含短时 requestCode，不能把仓库快照当作永久下载源。当前 iOS 猫站适配器仍未配置。
- 项目许可证尚未指定。引入第三方代码前必须核对许可并保留要求的版权声明。

## 工程结构

```
WorkshopDownloader/
  App/                         App 入口
  Features/Library/             SwiftUI 页面
  Core/Models/                  工坊条目模型
  Core/Sources/                 数据源协议与仓库
  Core/Downloads/               下载管理与进度
  Core/Manifest/                Depot Manifest、chunk 与文件组装
  Sources/Steam/                Steam Web API、CM、PICS、CDN
  Sources/SupplyStation/        补给站适配器占位
Vendor/                         C 解压依赖包装
Tests/                          协议、解析器与下载集成测试
PROJECT_CONTEXT.md              长期项目上下文
docs/STEAM_UGC_PROTOCOL.md       Steam UGC/SteamPipe 协议记录
THIRD_PARTY_NOTICES.md           第三方许可与声明
```

## 构建

使用 macOS 与 Xcode 打开 `WorkshopDownloader.xcodeproj`，选择 `WorkshopDownloader` scheme。

命令行 Release 构建：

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

GitHub Actions 会构建并打包未签名 IPA。安装前需使用用户自己的合法签名方式完成签名。

## 当前队列实现（Run 149 与 Run 152 已通过）

- 当前分支加入了持久化 FIFO 执行器：使用单调递增 queueOrder 选择等待任务，重试进入队尾；单 worker 顺序下载；取消当前项后保留后续任务；每项执行前重新查询 Steam 条目详情。
- 用户可在当前任务执行期间继续查询并把新条目加入队列。重试也重新进入同一 FIFO 队列，不会并行启动第二个 worker。
- 基础执行器代码 SHA `1a2f457d032273db26b404549b8c4e1635190ec8` 已由 Run 147 通过；重试尾部排序 SHA `4fd9cc76cb93b0833e7fd34881fd02a2337f0480` 已由 Run 149 通过；旧任务迁移与状态写入失败保护 SHA `63f5b68b8253bf448df02f4340f82aec8e6d3c00` 已由 Run 152 完整验证。
- 仍是单活动传输。应用重启后等待/运行任务转为中断，不自动重启；不支持暂停或断点续传。旧版 JSON 缺失 `queueOrder` 时，会按 `createdAt` 与 UUID 稳定排序并分配队列序号；写回前先验证全部记录，采用原子写入。无效旧数据会被拒绝，原文件保持不变。任务状态写入失败时，队列 worker 停止而不是重复选取同一任务。旧 JSON 迁移和无效旧数据不写回的行为已由 Run 152 的 smoke tests 验证；worker 停止分支目前已编译通过，但尚未在执行器级故障注入或真机上单独验证。

## 下一步

1. 在真实 iPad 上完成合法签名安装和 FIFO 使用验证：运行一个下载时加入多个不同条目，确认依次执行；取消当前项后确认后续项继续；重启后确认遗留任务显示为中断而不会自动开始。
2. 验证历史恢复、系统分享面板、文件移动/删除后的不可用提示，以及目标网络下的 Steam 直链和 UGC 下载。
3. 不把“从头重试”宣传为断点续传。只有实现并验证 HTTP Range/ETag 或 SteamPipe chunk checkpoint 后，才考虑暂停/恢复；两种下载方式需要分别设计。
4. 评估 Steam Community 浏览页面解析的稳定性，并核实猫站实际接口与许可。参考项目仅用于学习，不强制接入；不把短时 requestCode 当作永久下载地址。
5. 若需要增量更新，再设计 Steam patch metadata/source manifest/cache 流程；不把 VZd/VSZd 混入普通 chunk 解码。

## 项目长期说明

开始新开发会话前先阅读 `PROJECT_CONTEXT.md` 和 `docs/STEAM_UGC_PROTOCOL.md`。重要代码变更、测试结果和限制应同步记录。CI 只验证其对应的精确代码 SHA；未签名 IPA、CI 成功、真机安装和真实网络测试是不同的验证阶段。
