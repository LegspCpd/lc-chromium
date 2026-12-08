# Windows 构建：runner 说明

## 为什么需要自托管

GitHub 托管的 `windows-2025` / `windows-2022` runner：
- 4 核 CPU、16GB 内存；
- 单个 Job 最长 6 小时；
- Artifact 缓存有 10GB 级别上限。

而完整编译 Windows 版 Chromium 需要约 8–10 小时。实测分阶段 + 缓存续跑时，每段 3.5 小时只能让构建缓存增长约 280MB（说明恢复后 ninja 大量重编），因此在托管 runner 上无法在合理轮次内产出 `chrome.exe`。

## 方案一：把一台 Windows 机器注册为 self-hosted runner（推荐）

1. 在 GitHub 仓库 **Settings → Actions → Runners → New self-hosted runner**，选择 Windows x64，按页面给出的命令安装并 `run.cmd` 启动；
2. 建议给 runner 打标签：`windows`、`x64`；
3. 安装以下依赖后重启 runner：
   - Visual Studio 2022（含 “Desktop development with C++”）；
   - Windows SDK 10.0.28000.0（构建脚本也会自动安装）；
   - Python 3.11、Git、7-Zip；
4. 在仓库 **Settings → Secrets and variables → Actions → Variables** 新建：
   - `LC_RUNNER_WINDOWS` = `["self-hosted","windows","x64"]`（JSON 数组形式，或直接写 `self-hosted`）；
5. 手动触发 **Actions → Build Windows only → Run workflow**。

工作流会读取 `vars.LC_RUNNER_WINDOWS`，无需改文件。

## 方案二：GitHub 大号 runner（付费）

在组织设置里创建 Windows larger runner（至少 8 核 / 32GB / 150GB 磁盘），把 `LC_RUNNER_WINDOWS` 指向它的名称即可。

## 方案三：精简功能（不推荐）

关闭 PDF、SwiftShader、部分 WebUI 等组件可以缩短编译，但会牺牲功能，而且仍可能超过 6 小时。

## 当前流水线结构（`windows-only.yml`）

1. `补丁与版本检查`
2. `Windows 编译（阶段 1/2）`：安装 SDK → 下载 Chromium → 应用补丁 → 限时编译 → 打包 `build-cache-1`
3. `Windows 编译（阶段 2/2）`：恢复缓存（并刷新时间戳）→ 限时编译 → 出 payload
4. `Windows 离线安装包` / `Windows 在线安装包`
5. `产物验证`（结构、PE 格式、残留检查）
6. `发布 Windows 产物`

若仍有剩余目标，可用 **Windows resume build** 工作流从任意一轮的 `build-cache-*` 继续：

```
Actions → Windows resume build → Run workflow
  run_id: <上一轮 run 编号>
  artifact: build-cache-2
  budget: 230
```

## 安装目录行为

安装包启动后先让用户选择盘符，安装目录固定为 `<盘符>:\lc-chromium`，不再使用 `C:\Program Files`；卸载只删除该目录。
