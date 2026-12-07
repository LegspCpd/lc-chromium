# scripts —— 仅限 GitHub Actions

本目录下的所有脚本**只允许在 GitHub Actions 中运行**。每个脚本开头都有安全闸门：
当 `GITHUB_ACTIONS` 环境变量不为 `true` 时会立即报错退出。

> **⚠️ 本仓库严禁在本地下载或编译 Chromium。**
> 本地只允许维护补丁、脚本与配置，任何源码下载、补丁应用、编译命令都交由
> `.github/workflows/build.yml` 在云端执行。

## 脚本说明

| 脚本 | 作用 | 执行位置 |
| --- | --- | --- |
| `download-chromium.sh` | 获取 depot_tools、下载 `CHROMIUM_VERSION` 指定版本的 Chromium（浅克隆）、`gclient sync`、运行 hooks | Actions |
| `apply-patches.sh` | 按 `patches/series` 顺序应用补丁；`--check` 仅做可应用性检查；已应用的补丁自动跳过 | Actions |
| `build.sh` | 使用 `args/default.gn` 生成 GN 构建文件，并用 `autoninja` 编译 `BUILD_TARGET`（默认 `chrome`） | Actions |

## 环境变量

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `CHROMIUM_VERSION` | 工作流中的 `DEFAULT_CHROMIUM_VERSION` | 目标 Chromium 版本，必须写成完整 tag，如 `158.0.8127.107` |
| `DEPOT_TOOLS_DIR` | `.cache/depot_tools` | depot_tools 目录 |
| `CHROMIUM_ROOT` | `.cache/chromium` | Chromium 工作区根目录（含 `src/`） |
| `CHROMIUM_SRC` | `$CHROMIUM_ROOT/src` | 补丁应用目标（`apply-patches.sh` 使用） |
| `BUILD_TARGET` | `chrome` | 编译目标，可改为 `mini_installer` 等 |
| `JOBS` | CPU 核心数 | 并行任务数 |
| `EXTRA_GN_ARGS` | 空 | 追加/覆盖 GN 参数 |

## 本地调试的正确方式

不要在本地下载源码。验证补丁的方法只有两种：

1. 推送到 GitHub，在 Actions 中触发构建，查看日志；
2. 在已经由 Actions 构建出的云端环境中调试（不涉及本地目录）。

脚本中任何涉及 `fetch`、`gclient`、`gn`、`ninja` 的操作都只会在 CI 里发生。
