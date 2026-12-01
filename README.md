# Workshop Downloader for iOS

一个面向 iPhone / iPad 的原生 SwiftUI Steam Workshop 下载器。

## 当前状态

项目已具备可构建的 iOS App、Steam 公开工坊条目详情查询、直接文件下载，以及 SteamPipe UGC 下载核心链路。

**主分支与功能分支状态需要区分：**

- `main` 已通过 GitHub Actions Release 构建、25 项 smoke tests、直接下载进度/取消/HTTP 404 集成测试，以及一个公开 Workshop 样本的完整下载、文件组装、SHA-1 校验和暂存写入。
- Steam PICS `workshopdepot` 自动识别已整合到 `feat/pics-workshop-depot-integrated`，并通过完整 CI：27 项 smoke tests、直接下载集成测试、Steam 公开 AppInfo 查询、匿名 CM/UGC 下载探测和未签名 IPA 打包均成功（Actions run 105，attempt 3）。该分支尚未合并到 `main`。
- 旧 PR #1 尚未合并且分支已分叉；新的整合分支基于当前 `main` 并已通过 CI，后续应从该整合分支建立新 PR。不能把整合分支的结果当作 `main` 已包含的功能。
- 上述在线端到端验证目前只覆盖一个公开样本（AppID 646570 / PublishedFileID 3677098410），不能据此保证所有 Workshop 项目都可匿名下载。
- 未签名 IPA 仅用于构建验证，不能直接安装；尚未完成真实 iPad 实机安装和国内网络环境测试。

## 已验证能力

- Steam `GetPublishedFileDetails` 公开条目查询；检查公开可见性与 banned 状态。
- Steam 内容服务器目录查询与候选节点筛选。
- 匿名 Steam CM 连接、manifest request code、CDN token 与 depot key 请求。
- Steam Depot Manifest 解析、加密文件名处理、chunk 解密/解压与 checksum 校验。
- 对已验证公开样本完成 manifest、chunk、文件组装、SHA-1 和暂存写入。
- 直接 `file_url` 下载的字节进度、取消清理、HTTP 错误拒绝与本地 HTTP 集成测试。
- Steam PICS AppInfo 解析及 `depots.workshopdepot` 提取已在整合分支通过 CI 在线验证；样本 AppID 646570 返回 `workshopdepot=646570`。

## 重要限制

- 当前 UI 仍以手动输入 AppID 和 PublishedFileID 为主，不是完整的 Steam Community 搜索/浏览器。
- VZd/VSZd delta chunk 等尚未支持的格式必须明确失败，不得静默写入损坏内容。
- 已验证一个公开样本，不代表所有游戏的 depot 映射、权限或内容格式都兼容。
- 不绕过 Steam 鉴权、访问限制、限速或安全策略；匿名 CM 登录成功不代表任意 depot 都公开。
- 不要求用户提供 Steam 密码；不在仓库、日志或构建产物中提交账号凭据、Cookie、访问令牌或签名私钥。
- 补给站数据源仍是待核实事项：先确认公开接口、许可、访问限制和响应格式，再决定是否接入。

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

## 下一步

1. 为已通过 CI 的整合分支建立新 PR，检查差异与分支状态；审查后再合并。
2. 增加不同游戏、不同 Workshop depot 映射的公开样本验证，尤其覆盖 AppInfo 缺少/为零、需要访问令牌、拒绝访问等边界。
3. 审核 UI 的搜索、分页、详情、下载状态和错误提示，再实现 Steam Community 公开工坊搜索。
4. 设计持久化下载队列；直接 URL 下载与 SteamPipe UGC 的暂停/恢复机制必须分开实现。
5. 核实补给站接口后再决定是否接入。
6. 在真实 iPad 和目标网络环境测试安装、下载、取消与文件导出。

## 项目长期说明

开始新开发会话前先阅读 `PROJECT_CONTEXT.md` 和 `docs/STEAM_UGC_PROTOCOL.md`。重要代码变更、测试结果和限制应同步记录。项目许可证尚未指定；引入第三方代码前必须核对许可并保留要求的版权声明。
