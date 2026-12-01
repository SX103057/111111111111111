# Workshop Downloader for iOS

一个面向 iPhone / iPad 的原生 SwiftUI 创意工坊下载器。

## 当前状态

当前版本已建立可由 Xcode 构建的 iOS App、SwiftUI 界面、Steam 公开条目详情查询，以及对 Steam 返回 `file_url` 的基本下载支持。

**当前仍不是完整工坊浏览器。** 现有 UI 仍以手动输入 AppID 和 PublishedFileID 为主，只有 `file_url` 路径已接入基本下载。`hcontent_file` 的底层匿名 CM、manifest request code、CDN token、manifest、chunk 和 depot key 已对一个公开样本完成真实在线验证；真实样本已验证 AES 解密并识别为 VZstd。现已加入 VZstd 解压、容器 CRC32、输出长度和 Steam manifest Adler32 校验代码；VZstd 解压代码尚待 smoke test 和真实样本验证；iOS App target 已成功编译，当前 CI standalone smoke test 的 Homebrew module map 路径问题正在修正。VZip、ZIP chunk 处理、文件组装与 UI 接入仍未完成。关键词搜索、分页、下载队列和补给站接入仍未完成。

Steam 内容服务器目录查询已经通过真实在线探测：GitHub Actions 于 2026-12-01 对 appID 570、cellID 0 请求目录，成功解码并筛选出 11 个服务器，类型均为 `SteamCache`，HTTPS 支持均为 `mandatory`。11 项 smoke tests 也通过（截至提交 `cd202...`），覆盖目录 JSON 字段、AppID/代理/服务器类型过滤、负载排序、HTTPS 选择、Steam CM packet framing/匿名登录字段、manifest parser 和 ZIP 解包。**这只验证了目录 API，不代表任何 manifest URL 可访问，也不代表 UGC 文件可下载。**

当前已加入 CDN manifest/chunk 请求、单文件 ZIP 解包、Depot Manifest 解析、匿名 CM、manifest request code/CDN token、depot key 获取和 AES 解密。真实样本已验证 AES 解密并识别 VZstd；VZstd 解压、容器 CRC32、长度与 manifest Adler32 的在线结果仍待 CI 确认。补给站 API 的请求路径、参数、响应结构和使用限制需要先依据可验证资料确认，不能把 APK 中发现的历史接口地址直接当作稳定的公开 API。

## 当前设计方向

- 原生 SwiftUI，不将 Android APK 或 Android 专用二进制直接移植到 iOS。
- 首版以匿名访问为目标，不要求用户提供 Steam 账号或密码。
- 数据源通过 `WorkshopSource` 协议隔离；Steam 与补给站分别适配，补给站接口核实后再接入。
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
Vendor/Zstd/                    smoke test 使用的 Zstandard module map（App 通过 SPM 引入 libzstd）

Tests/                           Manifest parser / CDN directory / ZIP smoke tests
PROJECT_CONTEXT.md               长期项目记忆与开发约定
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

1. 实现并验证 VZip/LZMA 与 ZIP chunk 解压。
3. 按 manifest offset 组装文件并验证 SHA-1。
4. 将 UGC 下载链路接入 App UI，完成公开样本端到端下载。
5. 实现 Steam Community 公开工坊列表、关键词搜索、分页和版本详情。
6. 核实补给站接口的公开文档、许可、访问限制及响应结构，再决定是否接入。
7. 实现下载队列、进度、断点续传（确认服务端支持后）、校验与 ZIP 解压。
8. 在真实 iPad 和国内网络环境验证访问、下载和文件导出。

## 项目长期说明

开始新的开发会话前先阅读根目录的 `PROJECT_CONTEXT.md`，以及 `docs/STEAM_UGC_PROTOCOL.md`。两份文件记录项目目标、约束、实际实现状态、协议流程和下一步任务；每次重要提交后都应同步更新。

## License

项目许可证尚未指定。引入第三方代码前，应先核对其许可证并保留要求的版权声明与 NOTICE。第三方参考说明见 `THIRD_PARTY_NOTICES.md`。