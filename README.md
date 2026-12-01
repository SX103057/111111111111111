# Workshop Downloader for iOS

一个面向 iPhone / iPad 的原生 SwiftUI 创意工坊下载器。

## 当前状态

当前版本已建立可由 Xcode 构建的 iOS App、SwiftUI 界面、Steam 公开条目详情查询，以及对 Steam 返回 `file_url` 的基本下载支持。

**当前仍不是完整工坊浏览器。** 需要用户输入 AppID 和 PublishedFileID；仅当 Steam 返回可用的 `file_url` 时才提供直接下载。返回 `hcontent_file` 的完整 UGC 下载、匿名 CM 会话、request code/CDN token、chunk 下载/解压/校验、关键词搜索、分页、下载队列和补给站接入仍未完成。Steam CDN 目录、公开 manifest 请求候选、单文件 ZIP 解包和 Depot Manifest 解析层已写入并通过合成数据 CI 测试，但尚未用真实 Steam manifest/CDN 完成网络验证。补给站 API 的请求路径、参数、响应结构和使用限制需要先依据可验证资料确认，不能把 APK 中发现的历史接口地址直接当作稳定的公开 API。

## 当前设计方向

- 原生 SwiftUI，不将 Android APK 或 Android 专用二进制直接移植到 iOS。
- 首版以匿名访问为目标，不要求用户提供 Steam 账号或密码。
- 数据源通过 `WorkshopSource` 协议隔离，优先验证补给站路径。
- 下载任务与数据源解耦；后续再加入任务状态、校验、解压和文件导出。
- 优先验证国内网络直连可用性，不预先承诺所有网络环境均可直连。

## 工程结构

```
WorkshopDownloader/
  App/                         App 入口
  Features/Library/             浏览页面
  Core/Models/                  创意工坊条目模型
  Core/Sources/                 数据源协议与仓库
  Core/Downloads/               文件下载与保存
  Sources/SupplyStation/        补给站数据源适配器占位
  Sources/Steam/                Steam 公开条目详情、CDN 与 manifest 请求客户端
  Core/Manifest/                Depot Manifest 与 ZIP 容器解析
Vendor/CZlib/                   raw DEFLATE zlib C 包装

Tests/                           Manifest parser / CDN / ZIP smoke tests
docs/PROJECT_CONTEXT.md            长期项目记忆与开发约定
docs/STEAM_UGC_PROTOCOL.md         UGC/SteamPipe 协议与实现路线
THIRD_PARTY_NOTICES.md             上游许可与第三方说明
.github/workflows/ios-build.yml GitHub Actions 构建流程
```

## 本地构建

使用 macOS 与 Xcode 打开 `WorkshopDownloader.xcodeproj`，选择 `WorkshopDownloader` scheme 和 iOS 设备或模拟器后构建。

命令行构建：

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

## GitHub Actions

推送到 `main` 或手动触发 `iOS Build` 工作流后，会尝试构建并打包未签名 IPA。未签名 IPA 不是可直接安装的成品，安装前仍需使用用户自己的合法签名方式完成签名。

## 后续工作顺序

1. 完成 Steam 内容服务器目录查询与 CDN manifest 下载。
2. 实现匿名 Steam CM WebSocket、Protobuf framing 和授权码/token 获取。
3. 实现 VZip / VZstd / ZIP chunk 处理、校验和安全文件组装。
4. 用公开样本完成真实 UGC 端到端验证。
5. 实现 Steam Community 公开工坊列表、关键词搜索、分页和版本详情。
6. 核实补给站接口的公开文档、许可、访问限制及响应结构，再决定是否接入。
7. 实现下载队列、进度、断点续传（确认服务端支持后）、校验与 ZIP 解压。
8. 在真实 iPad 和国内网络环境验证访问、下载和文件导出。

## 项目长期说明

开始新的开发会话前先阅读根目录的 `PROJECT_CONTEXT.md`，以及 `docs/STEAM_UGC_PROTOCOL.md`。两份文件记录项目目标、约束、实际实现状态、协议流程和下一步任务；每次重要提交后都应同步更新。

## License

项目许可证尚未指定。引入第三方代码前，应先核对其许可证并保留要求的版权声明与 NOTICE。第三方参考说明见 `THIRD_PARTY_NOTICES.md`。