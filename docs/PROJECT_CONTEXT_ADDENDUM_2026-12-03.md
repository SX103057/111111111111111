# 项目进度补记（2026-12-03 10:43 UTC）

## Run 224：删除 Mod 后残留“下载任务已完成”状态修复

- 用户反馈：下载并删除某个 Mod 后，再次打开该 Mod 的详情页，底部仍显示“下载任务已完成”。
- 根因：已完成任务账本（DownloadTaskStore）与下载历史（DownloadHistoryStore）分开持久化。删除历史及本地文件时，旧逻辑没有同步删除任务账本中的 `.completed` 记录；详情页仍从任务账本读取状态，因此显示陈旧完成状态。
- 修复代码提交：`7f2e50ad647f79fc505321dc57a40b69ce680889`。新增专用 `removeCompleted(id:)`，只允许清理已完成任务；删除历史后按 AppID + PublishedFileID 检查是否仍有其他历史记录，没有才清理相应完成任务。应用启动恢复后也会清理找不到对应历史的旧完成记录。
- 安全保护：仅在下载历史成功加载后执行对账；如果同一 Mod 仍有其他有效下载历史则保留完成状态；缺少 AppID 或 PublishedFileID 的记录不会被清理。
- 测试补充提交：`ecdf03cb5d71b6a8b49dc0dfbdb5fe9f7bae85c9`，验证专用接口删除完成任务、普通删除接口仍拒绝删除完成任务，以及删除结果确实持久化。
- Actions Run 224：<https://github.com/SX103057/111111111111111/actions/runs/47088348825>，验证 HEAD `ecdf03cb5d71b6a8b49dc0dfbdb5fe9f7bae85c9`，结果 success。Xcode generic iOS Release build、Steam depot manifest parser smoke tests、direct-download progress/cancellation tests、Steam 在线诊断步骤、unsigned IPA package/upload 全部成功。
- Run 224 unsigned IPA artifact：ID `15709117831`，名称 `WorkshopDownloader-unsigned-IPA`，ZIP 大小 782,134 bytes，SHA-256 `c6c29dad38d41fd675a9d7fd82c4a8a43b9b53d508c98b8e86fb0c7aa0f3611d`。链接：<https://github.com/SX103057/111111111111111/actions/runs/47088348825/artifacts/15709117831>。到期时间：2026-12-10 10:42:08 UTC。该 IPA 未签名。
- 当前整合分支 HEAD：`ecdf03cb5d71b6a8b49dc0dfbdb5fe9f7bae85c9`。PR #2 仍为 Draft/Open，未合并。
- **仍需 iPad 实测**：安装本次 IPA 后，先确认旧版本遗留的已完成任务状态会在启动对账时消失；再下载一个 Mod、删除其下载历史和本地文件，重新打开详情页，确认不再显示“下载任务已完成”。同时确认同一个 Mod 若仍有另一条有效下载历史，完成状态不会被误清理。
- 本次 CI 通过只证明编译和自动化测试通过，不等于 iPad UI 实测通过。IPA 是未签名构建产物，需要用户使用自己的合法签名方式签名安装。
