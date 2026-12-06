# Workshop Downloader for iOS

面向 iPhone / iPad 的原生 SwiftUI Steam Workshop 下载器。首要应用场景是《Slay the Spire 2》（STS2，AppID `2868840`），下载协议保持通用。应用只处理所选来源实际允许访问的内容，不要求用户输入 Steam 登录凭据，不绕过访问控制、不伪造授权。

## 当前开发状态

- 当前开发分支：`feat/pics-workshop-depot-integrated`。
- 当前 PR 分支应用代码提交：`ba59a14e7f111755fb3d9e5ffc06b5a6b709315b`；PR [#2](https://github.com/SX103057/111111111111111/pull/2) 仍为 Draft / Open，未合并。
- 最近一次已完成 CI：[Run #400 / 47648172475](https://github.com/SX103057/111111111111111/actions/runs/47648172475)，对应提交 `ae99b122...`，结果 **success**；当前代码提交 `ba59a14...` 的 Run #401 / 47650332616 正在验证中。
- 验证内容：Xcode generic iOS Release build 成功；66 项 smoke tests 通过；本地 HTTP 直链进度/取消集成测试通过；Steam Workshop 与补给站在线目录、详情、描述符探测完成；unsigned IPA 打包上传成功。
- Steam STS2 在线授权样本：6 个请求中 5 个具备 Manifest 元数据，5 个 Manifest Request Code 均返回 `EResult=15 (AccessDenied)`；未获取这些 STS2 样本的 Manifest/Chunks。
- 补给站在线探测：STS2 目录返回 30 项并支持下一页；所测详情身份匹配；下载描述符返回 UGC 模式、Manifest/Depot 元数据及 8 个校验端点。**Run #400 的真实 CDN UGC 文件传输步骤为 Skipped；当前没有据此宣称真实补给站文件下载成功。**
- 最新 IPA artifact：[15986344137](https://github.com/SX103057/111111111111111/actions/runs/47648172475/artifacts/15986344137)，1,050,109 bytes，Artifact ZIP SHA-256：`0d9352b79573b7689b376ee95234d7b7b21d6dc533ff16ceaad740d60879f14d`，到期时间 `2026-12-13T12:17:42Z`。**IPA 未签名，安装需使用自己的合法签名方式。**
- 用户反馈最新版本的下载进度和完成提示目前表现正常；这不替代全流程回归与真实 UGC 文件验收。
- 仓库可见性当前为 **Public**，且 GitHub 仓库元数据中的 license 为空（尚未指定许可证）。检查提交历史和 Actions 日志，不要提交密钥、账号凭据或私人数据。
- 默认分支 `main` 当前 HEAD：`f01900b5d8be74e34fc3ac2f611a430ef0d77e97`；上述应用更新仍在 PR #2 分支，尚未进入 main。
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
- 描述符支持 UGC / DIRECT 模式；下载会校验 AppID、PublishedFileID、内容版本和描述符身份。
- UGC 路径支持 manifest/chunk 获取、CDN token 刷新、文件组装与完整性校验；DIRECT 路径使用受限 HTTPS 下载。
- 下载任务使用独立来源标识和历史记录，不与 Steam Community 来源静默互换。
- 在线已验证：STS2 目录、条目详情和 UGC 下载描述符可访问；本轮描述符匹配所选条目，提供文件大小、manifest/depot 数据及 8 个校验后的端点。
- 已添加手动在线 UGC 传输探针：需要在 GitHub Actions 手动运行时填写获准测试的 PublishedFileID；仅 UGC 模式执行，manifest/单 chunk 上限 8 MiB、总解码和输出上限 32 MiB，下载文件只写入 runner 临时目录并在结束后清理，不上传文件内容。该探针尚未针对具体用户选择的条目运行。
- **真实补给站 CDN 文件的端到端下载仍未验证。** UGC / DIRECT 传输完整流程目前仍由本地模拟 HTTP 测试覆盖；在线描述符成功不能当作真实文件下载成功。

### 猫站

猫站与尖塔补给站是不同来源。目前没有把猫站作为独立网络数据源接入本应用；不能把补给站适配器的完成状态说成猫站已接入。

## 任务、历史与文件安全

- 持久化 FIFO 下载队列：单活动传输；取消当前项后保留后续任务；重试从头开始并排到队尾；重启后未完成任务标记为中断，不自动续跑。
- 支持下载进度、取消清理、失败回滚、已完成下载历史与系统分享。
- 删除历史时，只清理受该记录追踪的文件和空目录；保留共享目录、无关下载和未记录文件。
- 历史路径的读取、登记和删除会拒绝符号链接路径，避免内部链接把操作转向另一份文件。路径检查采用逐组件 `lstat`；它不是对所有并发路径替换（TOCTOU）竞态的原子防护。

## 验证边界与已知限制

- 在线公开样本 AppID `646570` 的匿名 CM 登录及 manifest request-code 调用获准；一个公开样本此前完成过 manifest 获取与解析、depot key、VZstd chunk 解码、文件组装、SHA-1 校验及暂存写入。这不代表所有游戏和条目都兼容。
- 本轮 STS2 在线授权探测请求 6 个条目，其中 5 个具备 manifest metadata；5 个 manifest request-code 均返回 `EResult=15 (AccessDenied)`，未获取 STS2 manifest/chunks。必须尊重该访问结果，不使用他人凭据或尝试绕过。
- Steam Community 搜索结果可能命中完整描述，而不只标题、标签或短简介；当前查询结果不应只按标题/标签在本地过滤。
- 当前不支持 VZd / VSZd 增量 patch、暂停/断点续传或并发下载。
- 一个公开样本的完整下载成功不等于所有游戏、工坊条目和网络环境均兼容。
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

1. 在服务条款与作者许可允许的前提下，选择一个明确获准测试的 STS2 补给站 PublishedFileID，手动运行 workflow_dispatch 的 UGC 传输探针；核对文件数量、实际字节数、manifest/chunk 校验、SHA-1 与相对目录结构。未执行真实传输前，不把描述符探测或 mock 测试记为成功下载。
2. 使用自己的合法签名方式安装当前 IPA，继续完成 iPad 回归：Steam/补给站浏览与搜索、分页、详情、真实下载、连续任务、取消/重试、历史删除、空目录清理和文件分享。用户已反馈进度/完成提示表现正常。
3. 对 Steam STS2 的 Manifest AccessDenied 保留准确错误，不使用他人凭据或尝试绕过访问控制。
4. 之后再规划 Mod 版本检测、依赖提示、合集/批量下载；暂停续传、并发下载与 VZd/VSZd 增量补丁目前均未实现。
5. 阅读 `PROJECT_CONTEXT.md`、`docs/STEAM_UGC_PROTOCOL.md` 和最新项目上下文补记后再修改协议层；每次应用代码变更均以精确 commit SHA 对应的 CI 结果为准。
