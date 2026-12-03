# STS2 产品需求与验收计划

## 1. 产品定位

本项目是 iPhone / iPad 上的 Steam Workshop 下载工具，首要场景为《Slay the Spire 2》（STS2）。下载器不运行游戏，也不执行 Mod；职责是获取公开 Workshop 内容、完整保存文件并提供导出。

- STS2 Steam Workshop AppID：`2868840`
- Workshop 页面：<https://steamcommunity.com/app/2868840/workshop/>
- 公开条目详情：通过 `ISteamRemoteStorage/GetPublishedFileDetails/v1/` 按 PublishedFileID 查询。
- 当前不支持匿名关键词搜索；不在客户端内置 Steamworks Web API key，也不假定未文档化的搜索接口稳定。

## 2. 下载流程

1. 默认填入 AppID `2868840`，用户输入 PublishedFileID。
2. 查询 Steam 公开条目详情，确认返回状态、可见性和封禁状态。
3. 若 Steam 返回 `file_url`，走受限大小的普通直链下载。
4. 若 Steam 返回 `hcontent_file` 与 `consumer_app_id`，走 SteamPipe UGC 流程；从 PICS 解析 Workshop depot，按 Steam 实际授权获取 manifest/chunks。
5. 完成文件组装和完整性校验后，保存到独立条目目录。
6. 用户通过 iOS 文件分享/导出将目录内容转移到目标电脑。

所有 Steam 授权拒绝、HTTP 401/403 和不可访问条目都应如实报错，不尝试绕过。

## 3. 文件结构要求

STS2 Mod 常见结构包含一个 JSON manifest，并按 Mod 功能需要包含 DLL 和/或 PCK。具体文件集合以每个 Workshop 条目实际发布内容为准，不能假定三种文件全部必需。

下载器必须：

- 保留 Steam manifest 提供的相对路径、子目录与文件名。
- 保证同一 PublishedFileID 的文件保存在同一条目目录。
- 不将所有文件扁平化，不擅自重命名、修改、合并或删除文件。
- 保留原始字节；下载后以 Steam 提供的长度、checksum、SHA-1 等校验结果为准。
- 对绝对路径、路径穿越、符号链接逃逸和异常文件大小继续执行现有安全限制。
- 不在 iOS 上加载或执行 DLL、PCK 或其他 Mod 内容。

当前 UGC 保存位置为 App 的 `Documents/Downloads/Workshop-{PublishedFileID}`。该目录适合导出与后续人工整理；它不是自动安装到另一台电脑 Steam 目录的功能。

## 4. 专项测试矩阵

尚未建立真实 STS2 测试样本集合。收集公开样本时，按实际文件清单分类，不预先编造 ID。

| 样本类别 | 重点检查 |
|---|---|
| 资源/PCK 为主 | PCK 完整性、文件名和相对路径 |
| 含 DLL 的 Mod | DLL 与 JSON/PCK 是否同目录、字节完整性 |
| 依赖型 Mod / 库 | 多文件和依赖说明文件是否完整保存 |
| 多文件、多层目录 | 目录结构不扁平化、不丢文件 |
| 大体积 Mod | 下载上限、进度、取消清理、磁盘空间错误 |
| 更新后的 Mod | 新旧 PublishedFileID/manifest 内容差异、重复下载目录处理 |

每个样本记录：AppID、PublishedFileID、Steam 返回类型（direct / UGC）、文件数、相对路径列表、总字节数、校验结果、真机结果和网络环境。不要在日志或测试报告中记录任何密钥、token、request code 或 Cookie。

## 5. 当前验证边界

- 已在真实设备成功下载的样本：AppID `646570` / PublishedFileID `3677098410`。这是通用 Steam UGC 下载链路验证，不是 STS2 样本。
- STS2 专项尚需使用 AppID `2868840` 下的真实公开条目进行端到端验证。
- CI 在线探测、未签名 IPA 构建、真机安装、真机下载、导出到目标电脑、STS2 游戏内识别，是不同验证阶段，不能相互替代。
- 本工具不会替代 Steam 客户端的订阅和自动更新；不承诺所有条目都允许匿名访问。

## 6. 开发顺序

1. 先取得并验证若干 STS2 公开条目，覆盖不同文件结构。
2. 核对下载后的目录与文件清单，确保结构完整。
3. 优化 STS2 条目输入、详情展示、下载历史与导出体验。
4. 再评估公开浏览/搜索能力；只有找到合规、稳定、无需把秘密嵌入客户端的方案才实现。
5. 最后评估更新检测、依赖关系提示和批量导出；不提前承诺自动安装。


## 7. 合集与 Mod 依赖的区分

Steam 的合集（Collection）用于组织多个 Workshop 条目；合集成员关系不是 Mod 的运行依赖声明。Steam Web API 提供单独的 `GetCollectionDetails` 查询合集信息，`IPublishedFileService` 的 `return_children` 参数可请求子条目 ID。即使一个条目返回 children，也不能据此认定这些条目都是运行时必需的依赖。

后续如实现合集支持，应将其显示为“合集包含的条目”，并由用户明确选择是否逐项下载；不得默认递归下载。Mod 依赖应另行依据作者明确声明的依赖元数据或说明识别，并展示证据来源。当前版本尚未实现可靠的依赖自动识别。


## 8. STS2 匿名 Manifest 授权实测（2026-12-03）

样本 AppID `2868840` / PublishedFileID `3737335127` 已确认详情查询、匿名 CM Logon 和公开 AppInfo 查询成功；但 `GetManifestRequestCode` 返回 `EResult=15 (AccessDenied)`。这不是“下载器已完成 STS2 下载”的证据，也不能仅凭该错误断言唯一原因是缺少游戏许可。Steam 可能同时检查账号许可及 AppID、DepotID、ManifestID、branch 的匹配关系。

客户端现已将 `app_branch="public"` 显式写入请求，下一轮真机复测用于排除默认分支字段歧义。若仍被拒绝，先核对公开 AppInfo 中 Manifest 的 branch 归属；参数无误仍拒绝时，按 Steam 服务端授权结果停止，不做凭证共享或授权绕过。
