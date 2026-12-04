# Workshop Downloader for iOS

面向 iPhone / iPad 的原生 SwiftUI Steam Workshop 下载器。首要应用场景是《Slay the Spire 2》（STS2，AppID `2868840`），下载协议保持通用。应用只处理 Steam 实际允许访问的公开内容，不要求用户输入 Steam 登录凭据，不绕过访问控制、不伪造授权。

## 当前开发状态

- 当前开发分支：`feat/pics-workshop-depot-integrated`
- 当前分支最新提交：`cc4ee073662ff8db450c5f2d13eb01924d86fce1`（新增 Steam Manifest AccessDenied 的强类型失败分类、任务持久化和界面提示）。
- 最新 CI：[Run 274](https://github.com/SX103057/111111111111111/actions/runs/47262238321)，结果 **success**。
- Run 274：Xcode iOS arm64 Release 构建成功；42 项 smoke tests 全部通过；直链下载进度/取消测试通过；Steam 在线探测步骤完成；未签名 IPA 打包并上传成功。
- 最新 IPA artifact：[`15806702761`](https://github.com/SX103057/111111111111111/actions/runs/47262238321/artifacts/15806702761)，artifact ZIP 817,536 bytes。**这是未签名 IPA，不代表已在 iPad 安装或实测。**
- 新增错误处理：仅当 Steam 对 `ContentServerDirectory.GetManifestRequestCode#1` 明确返回 `EResult=15` 时，任务才标记为 `steamAuthorizationDenied`；详情和任务列表会解释这是授权拒绝而非网络错误。旧任务记录缺少该字段时仍可解码。
- STS2 在线授权样本：6 个条目中 5 个具备可请求的 manifest metadata，5 个均收到 `EResult=15 (AccessDenied)`，0 个获准；未获取 STS2 manifest/chunks。浏览成功不代表下载授权成功。
- “最多订阅”排序的 30 项结果与 `lifetime_subscriptions` 降序一致。最近更新请求返回 `time_updated` 字段，但当前采样数据存在相邻时间值不严格递减的情况，不能宣称全页严格按该字段排序。
- PR [#2](https://github.com/SX103057/111111111111111/pull/2) 仍为 Draft / Open，尚未合并。
- 仓库当前 GitHub 元数据为 **Public**（`private=false`）。如原本希望保持私有，请在 GitHub 仓库设置中自行确认可见性，并检查提交历史与 Actions 日志中没有密钥、账号数据或私人日志。
 
## Workshop 浏览与排序

已接入 Steam Community Workshop 浏览页解析（SSR JSON，兼容旧 HTML fallback）、关键词查询、分页、AppID 过滤和详情查看。STS2 在线探测确认以下五种排序均可返回 30 项并支持下一页，且第一页前十项顺序各不相同：

1. 热门（7 天）
2. 热门（30 天）
3. 最多订阅
4. 最近更新
5. 最新发布

请求排序由 Steam 服务端决定，客户端保留服务端顺序，不自行重排。公开 SSR 数据当前确认可用于展示的指标：
- 累计订阅：`lifetime_subscriptions`
- 累计收藏：`lifetime_favorited`
- 浏览量：`views`

这些指标仅用于信息展示，不代表新增了对应的服务端排序。当前没有确认可用的下载量字段，因此不会把订阅数标成下载量。缺失字段保持为空，不伪造 0。

## 下载能力

- Steam 公开工坊条目详情查询（AppID + PublishedFileID）。
- Steam PICS AppInfo 解析 `depots.workshopdepot`。
- 匿名 Steam CM 会话、manifest request code、CDN token 与 depot key 请求。
- Steam Depot Manifest 解析、chunk 解密/解压、Adler32 / SHA-1 校验及事务式文件组装。
- 普通公开直链下载，应用自有 staging 文件默认上限 256 MiB。
- 下载进度、取消清理、失败回滚、已完成下载历史与系统分享。
- 详情弹窗内展示任务排队/运行/失败/取消状态；运行时显示当前下载阶段、进度和取消按钮。
- Steam Manifest 明确返回 AccessDenied 时，持久化为独立失败类型并展示授权拒绝说明；不把普通网络错误误标为授权问题，也不尝试未授权 CDN 回退。
- 持久化 FIFO 下载队列：单活动传输；取消当前项后保留后续任务；重试从头开始并排到队尾；重启后未完成任务标记为中断，不自动续跑。

## 验证边界与已知限制

- 在线公开样本 AppID `646570` / PublishedFileID `3677098410` 曾完成匿名 CM 授权、manifest 获取与解析、depot key、VZstd chunk 解码、文件组装、SHA-1 校验及暂存写入。它是通用公开样本，不是 STS2 样本。
- STS2 AppID `2868840` 的 PICS AppInfo 成功解析出 Workshop depot `2868840`；匿名 CM 登录也成功。但 manifest request code 返回 `EResult=15 (AccessDenied)`，因此没有获取 STS2 manifest/chunks。必须尊重该访问结果，不使用他人凭据或尝试绕过。
- Steam Community 搜索结果可能命中完整描述，而不只标题、标签或短简介；当前查询结果不应只按标题/标签在本地过滤。
- 当前不支持 VZd / VSZd 增量 patch、暂停/断点续传或并发下载。
- 一个公开样本的完整下载成功不等于所有游戏、工坊条目和网络环境均兼容。
- 补给站与猫站网络适配器尚未配置；参考项目仅用于研究，接入前需核实接口、权限和许可证。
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

1. 对 Run 274 IPA 进行合法签名并在 iPad 实测：浏览、搜索、分页、指标显示、详情、下载、队列取消/继续、历史恢复、AccessDenied 提示和文件分享。
2. 继续扩大公开 Workshop UGC 端到端样本覆盖，并分别记录 Steam 授权结果与下载结果。
3. 继续核实 STS2 的访问授权条件；在 Steam 明确拒绝时停止，不绕过。
4. 评估是否有可靠证据支持下载量/收藏量排序；没有服务端参数或可重复证据前不添加伪排序。
5. 阅读 `PROJECT_CONTEXT.md` 与 `docs/STEAM_UGC_PROTOCOL.md` 后再开展协议层修改；每次变更都以精确 commit SHA 对应的 CI 结果为准。
