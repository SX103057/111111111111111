# Workshop Downloader for iOS

一个面向 iPhone / iPad 的原生 SwiftUI 创意工坊下载器。

## 当前状态

本仓库处于工程骨架阶段。本版本建立了可由 Xcode 构建的 iOS App 项目、基础数据模型、数据源抽象、下载文件管理器，以及 GitHub Actions 的未签名 IPA 构建流程。

**尚未接入真实数据源，也尚未实现创意工坊搜索和实际下载。** 补给站 API 的请求路径、参数、响应结构和使用限制需要先依据可验证资料确认，不能把 APK 中发现的历史接口地址直接当作稳定的公开 API。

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
  Sources/SupplyStation/        补给站数据源适配器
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

1. 核实补给站接口的公开文档、许可、访问限制及响应结构。
2. 用真实样本和错误响应实现并测试补给站适配器。
3. 实现搜索结果、详情与版本选择。
4. 实现下载队列、断点续传（确认服务端支持后）、校验与 ZIP 解压。
5. 加入普通 Steam 公共内容的备用路径（仅在协议与访问规则允许时）。
6. 在真实 iPad 和国内网络环境验证构建、访问与文件导出。

## License

项目许可证尚未指定。引入第三方代码前，应先核对其许可证并保留要求的版权声明与 NOTICE。