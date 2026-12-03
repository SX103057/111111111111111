

## 2026-12-03 — Run 194：最新字段命名修正与 IPA

- 代码提交 `91531449cd2e7242d9c090aef6c72a57d9ba14a8`，Run `47032360358`（run_number 194）已完成，overall success。
- Xcode 26.6 generic iOS Release build 成功；39 项 smoke tests 全部通过；本地 HTTP 下载进度/取消测试通过。
- Workshop 搜索诊断字段已由 `descriptionMatchesQuery` 改为 `shortDescriptionMatchesQuery`，明确表示它只检查 SSR 的 `short_description`，不代表完整详情描述。
- 通用公开样本 AppID `646570` / PublishedFileID `3677098410` 完成在线端到端下载：匿名 CM Logon、Manifest Request Code、Manifest 获取与解析、Depot Key、VZstd chunk 解码、checksum、文件组装、SHA-1 和 staged write 均成功。该结果只适用于该样本，不可外推到所有 AppID。
- STS2（AppID/DepotID `2868840`，ManifestID `6635831939682559514`，branch `public`）匿名 CM Logon 与 PICS AppInfo 成功，但 `ContentServerDirectory.GetManifestRequestCode#1` 返回 `EResult=15 (AccessDenied)`。因此 STS2 Manifest/Chunk 下载仍未开始，不能宣称 STS2 下载已打通。
- STS2 Workshop 五种排序均返回 30 项且有下一页，前十项顺序 5/5 不同；元数据核验仍显示 `mostSubscribed/subscriptions` 与 `recentlyUpdated/time_updated` 非递减，`mostRecent/time_created` 递减。前两项排序语义尚未得到验证，不能仅凭列表不同宣称正确。
- 本次 unsigned IPA artifact：ID `15683264540`，名称 `WorkshopDownloader-unsigned-IPA`，上传大小 737,773 bytes；artifact ZIP SHA-256 `288018d7654132e3c4a3951867767ba64ca903d71fdc80a97ea6415c7f10fcd5`。下载地址：<https://github.com/SX103057/111111111111111/actions/runs/47032360358/artifacts/15683264540>。未签名、未进行 iPad 实机验证，保留 7 天。
- 在线 Steam 探测步骤为 non-blocking；Run overall success 仅代表 job 成功，不代表 STS2 Manifest 探测成功。
- 下一步：优先在 iPad 安装并验证本次 IPA 的搜索、分页、详情、预览图、下载队列和文件导出；继续分析搜索词命中完整描述/分类的情况，避免仅凭 short_description 本地诊断误判 Steam 搜索结果。不要盲目重试已明确 AccessDenied 的 STS2 Manifest 请求，也不要绕过 Steam 授权。
