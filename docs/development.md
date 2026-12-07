# 开发指南（development.md）

本仓库是 **纯补丁仓库**：这里只有补丁、脚本、构建参数和文档，没有 Chromium 源码。

> **⚠️ 严禁在本地下载或编译 Chromium 源码。**
> 所有下载、打补丁、编译、打包、发布都在 GitHub Actions 中完成。

## 1. 目录职责

| 路径 | 职责 | 本地是否可修改 |
| --- | --- | --- |
| `patches/series` | 补丁应用顺序清单 | ✅ |
| `patches/core/` | 去遥测、隐私、安全等核心改动 | ✅ |
| `patches/extra/` | 品牌化、UI、默认设置等额外功能 | ✅ |
| `scripts/` | 只在 Actions 中运行的构建脚本 | ✅ |
| `args/default.gn` / `windows.gn` / `mac.gn` | 三平台 GN 构建参数 | ✅ |
| `installers/` | 三平台安装包模板（NSIS / shell 脚本） | ✅ |
| `.github/workflows/build.yml` | 构建、打包、发布 Release | ✅ |
| `chromium/`、`src/`、`out/` | Chromium 源码与构建产物 | ❌ 永远不要出现在本地 |

## 2. 写一个补丁

1. 在 Actions 中完成一次基线构建，确认当前版本可用；
2. 在云端 Chromium 源码树（`src/`）中修改代码；
3. 生成补丁（补丁必须是 `git apply -p1` 可用的格式）：

   ```bash
   git add <改动的文件>
   git commit -m "your change"
   git format-patch -1 --no-stat --stdout > 0001-your-change.patch
   ```

4. 放入 `patches/core/` 或 `patches/extra/`，命名 `<四位序号>-<英文短描述>.patch`；
5. 在 `patches/series` 中登记（顺序即应用顺序）：

   ```
   core/0001-your-change.patch
   ```

6. 推送后触发构建，日志中会显示 `--> 应用: core/0001-your-change.patch`；
   如果补丁冲突，日志会指出失败文件，需要基于新版本更新补丁。

### 补丁冲突的常见原因

- Chromium 版本升级导致上下文变化 → 基于新版本重新生成补丁；
- 补丁之间的应用顺序不对 → 调整 `series` 顺序；
- 上游已实现相同改动 → 直接删除该补丁并在 `series` 中移除。

## 3. 版本升级流程

1. 修改 `.github/workflows/build.yml` 中的 `DEFAULT_CHROMIUM_VERSION`（例如 `158.0.8127.107`）；
2. 同时更新 `README.md` 中说明的版本号；
3. 推送后观察 Actions：
   - 补丁全部应用成功 → 构建通过；
   - 补丁失败 → 按上面的流程修复补丁；
4. 版本稳定后，把旧版本的分支/Release 保留作为回滚点。

> 不要跟随 Chromium `main` 分支：它随时会破坏补丁，构建不可重复。

## 4. 构建参数

`args/default.gn` 是唯一的基础参数文件，常用可调项：

- `symbol_level`：CI 中保持 `0` 以节省磁盘；
- `is_official_build`：正式产物保持 `true`；
- `cc_wrapper = "ccache"`：配合工作流中的 ccache 缓存加速；
- 临时追加参数：在 workflow 中设置 `EXTRA_GN_ARGS` 环境变量。

## 5. 构建与发布

- 触发方式：push 到 `main`，或手动 **Actions → Build lc-chromium → Run workflow**；
- 三个平台并行构建：Linux（ubuntu-latest）、Windows（windows-2022）、macOS arm64（macos-15）；
- 产物：各平台在线/离线安装包 + payload + `.sha256`（见 `docs/installers.md`）；
- Release 标签：`lc-<Chromium 版本>-<构建序号>`，三个平台全部成功后才发布；
- 构建产物同时上传图床，Release 说明中给出 GitHub 与图床两种下载地址；
- Artifact 保留 14 天，Release 长期保留。

## 6. 安全与合规

- 不要在仓库中提交任何构建产物、源码或凭据；
- 不要在本地执行 `fetch`、`gclient`、`gn`、`ninja`、`autoninja`；
- 脚本开头有 `GITHUB_ACTIONS` 检查，本地误运行会立即退出；
- Chromium 源码与补丁遵循 Chromium 项目自身许可协议。
