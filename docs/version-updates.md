# 版本更新机制

## 版本来源

- 唯一事实来源是仓库根目录的 `version.txt`（当前 `158.0.8127.107`）。
- 构建工作流 `build.yml` 在 `prepare` 阶段读取它；手动触发时可用 `chromium_version` 输入覆盖。
- 工作流从不使用 Chromium `main` 分支，只使用发布 tag。

## 每周自动检测

`.github/workflows/check-upstream.yml`：

1. 每周一 02:00 UTC（北京时间 10:00）运行，也可手动触发；
2. 请求 ChromiumDash 的 **Stable** 通道（`platform=Linux`），只取正式稳定版；
3. 与 `version.txt` 比较，若上游更新：
   - 写入 `version.txt` 并提交（commit 信息 `chore(version): bump Chromium to ...`）；
   - 用 `gh workflow run` 显式派发一次构建（GITHUB_TOKEN 的推送不会触发 push 事件）。
4. 若版本相同，任务直接结束。

## 升级失败时

新版本可能让补丁上下文失效，构建会在 `应用 patches/series` 阶段失败，日志会指出冲突文件。
处理方式：

1. 基于新版本重新生成补丁（在云端源码树里 `git format-patch`）；
2. 或临时从 `patches/series` 移除该补丁，先保证构建通过；
3. 版本回退：把 `version.txt` 改回上一个成功版本并推送。

## 与 Release 的关系

- Release 标签格式：`lc-<版本>-<run_number>`；
- 产物文件名固定（如 `lc-chromium-win-x64-offline-setup.exe`），因此
  `https://github.com/LegspCpd/lc-chromium/releases/latest/download/<文件名>` 始终可用；
- 当前构建失败时，Release 阶段会回退使用**最近一次成功 run** 的 Artifact 发布，
  一旦有更新的成功构建立即覆盖。
