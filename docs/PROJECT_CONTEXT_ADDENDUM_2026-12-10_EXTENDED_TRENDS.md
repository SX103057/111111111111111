# Steam 工坊 30 天 / 365 天热门排序改为 CM QueryFiles — 2026-12-10

## 用户反馈与本轮范围

- 用户确认上一版分页滚动的实际画面“应该没问题了”。结合 CI #602 的定位测量结果（Steam 与补给站锚点均在约 ±2pt 内）以及本次用户反馈，分页滚动修复标记为通过；本轮没有再改滚动代码。
- 本轮集中处理设备日志中“近 30 天热门”和“近一年热门”在 Steam Community HTML 页面上连续 -1001 超时、单次操作约 63–64 秒的问题。
- 图片不在本轮改动范围内。此前设备日志及本次日志均显示补给站图片 fallback 能成功补齐，暂停无证据的重复修改。

## 根因与协议区别

- 设备日志显示，trending30Days 和 mostPopularYear 因 supportsUnifiedQuery == false 被主动导向 steamcommunity.com/workshop/browse/，并分别用 days=30、days=365 请求 HTML。两次请求均触发 -1001，造成约 64 秒的等待。
- Steamworks 的 IPublishedFileService/QueryFiles Web API 文档对 RankedByTrend 的 days 参数给出 1–7 天范围；这不等同于 Steam Client 的工坊接口。
- Steamworks 的 ISteamUGC::SetRankedByTrendDays 客户端接口允许 1–365 天。另一个真实 Workshop 客户端实现也使用 PublishedFile.QueryFiles#1、query_type=3，将 days=30/365 发送给已登录 Steam Client 服务。
- 本项目的 Steam CM protobuf 构造器已经实现 QueryFiles 字段 14（days）。本轮通过真实 CM 请求实测确认，匿名 Steam Client CM 服务也接受 30 和 365，因此无需为这两种公开排序强制用户登录。

## 本轮代码变更

应用代码提交：8e93e344c32accee2b522757f2b961ec972a7c62

- SteamWorkshopBrowseSort.supportsUnifiedQuery 现在允许 30 天与 365 天排序走现有 Steam CM PublishedFile.QueryFiles#1 路径。
- unifiedTrendDays 对应值现在分别为 30 和 365；两者继续使用 query_type=3（RankedByTrend）。
- 两种排序在 CM 不可用时仍保留 Steam Community HTML fallback，但单次超时缩短为 10 秒且不重试，避免再次出现约 64 秒的无效等待。它不会将近 7 天数据冒充为 30 天或一年数据。
- 其他排序、下载、前置检查、补给站目录/详情和图片加载流程未在本轮改变。

自动化测试提交：71a9ed795a25e93ccc4b619d416f77f9bce10077

- Smoke test 检查 30 天与 365 天都使用 query_type=3，并验证 protobuf 字段 14 分别等于 30 和 365。
- 扩展现有 live Steam CM QueryFiles probe，分别实际请求 30 天和 365 天；每个结果独立记录，单项失败不会遮住另一项。

## CI #604 真实验证结果

- Actions：[Run #604](https://github.com/SX103057/q7m4v9c2-n8x5p1r6/actions/runs/48526029105)
- 测试应用代码 SHA：71a9ed795a25e93ccc4b619d416f77f9bce10077
- 结论：success。
- iOS Release 编译成功。
- 81 项 Smoke Tests 全部通过。
- 本地 HTTP 直链下载进度、取消和 HTTP 状态/响应上限集成测试通过。
- Steam 实时目录、PICS、公开 UGC 匿名 CM 授权、STS2 Manifest 授权与工坊浏览探测完成。
- 9 种 STS2 工坊排序全部成功（successfulSorts=9/9），前十条结果形成 8 种不同排序。
- 新增独立匿名 CM QueryFiles 实测：
  - trending30Days：days=30，state=success，返回 30 条，hasNextPage=true。
  - mostPopularYear：days=365，state=success，返回 30 条，hasNextPage=true。
  - 两个响应分别于 2026-12-10 10:36:13.488Z 和 2026-12-10 10:36:13.911Z 记录，间隔约 0.42 秒。
- Steam 前置依赖探测及 Supply Station 目录、详情、下载 descriptor 探测完成。
- 手动 opt-in 的真实 Supply Station UGC 文件传输步骤为 skipped；本次没有新的真实文件传输验收。

## 构建产物

- unsigned IPA artifact ID：16397325310
- [Run #604 artifact](https://github.com/SX103057/q7m4v9c2-n8x5p1r6/actions/runs/48526029105/artifacts/16397325310)
- 上传 ZIP：1,579,015 bytes；GitHub digest：sha256:d44a4aa62ad13ccb35418a7bd08c2b2d8d45362b7e15fcf09389421cac72c2a3。
- 提取的 IPA：1,592,628 bytes；SHA-256：948add7e42689e10999b80fe8ddadd61bc5acc1677c19a6e522d1c61bc246d00。
- Bundle ID：com.sx103057.workshopdownloader；版本：0.1.0 (1)。
- 包内无签名目录和 provisioning profile；此 IPA 是 unsigned，安装前必须按用户自己的签名方式签名。
- Artifact 预计于 2026-12-17 10:36:38 UTC 过期。

## 尚需实机验收

1. 将本次 Run #604 的 IPA 签名并安装，在 iPad 上分别选择“近 30 天热门”和“近一年热门”，确认列表加载、排序内容以及第二页翻页正常。CI 来自 GitHub 环境，不能替代用户设备网络上的验收。
2. 重测此前触发 per-file 256 MiB 限制的 STS2 大型 Mod：AppID 2868840、PublishedFileID 3829924471。重点记录 storage preflight、chunk progress、文件组装和 SHA-1；如果设备容量不足，不应盲目提高上限。
3. 重测前置流程：PublishedFileID 3847749746 应显示 RitsuLib 3747602295；确认检查和下载进度清晰、主 Mod 也确实下载，并在前置已安装后再次下载仍显示前置检查结果。超时必须继续显示 unavailable/unverified，不能当作无前置。
4. 如能使用中国大陆直连网络，再单独验证补给站目录、详情和前置检查的实际延迟。CI 不代表大陆运营商网络表现。

## 分支与 PR 状态

- 所有代码和文档更改都只在 feat/pics-workshop-depot-integrated。
- PR #2 保持 Draft / Open / Unmerged。
- main 未修改，未执行合并。
- 本次没有改变 Steam 的访问控制，也没有绕过 STS2 Manifest 授权。
