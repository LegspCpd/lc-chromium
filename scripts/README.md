# scripts —— 仅限 GitHub Actions

本目录下的所有脚本**只允许在 GitHub Actions 中运行**。bash 脚本开头都有安全闸门：
当 `GITHUB_ACTIONS` 环境变量不为 `true` 时会立即报错退出。

> **⚠️ 本仓库严禁在本地下载或编译 Chromium。**
> 本地只允许维护补丁、脚本与配置，任何源码下载、补丁应用、编译命令都交由
> `.github/workflows/build.yml` 在云端执行。

## 脚本说明

| 脚本 | 作用 |
| --- | --- |
| `download-chromium.sh` | 获取 depot_tools、下载 `CHROMIUM_VERSION` 指定版本 Chromium（浅克隆）、`gclient sync`、运行 hooks |
| `apply-patches.sh` | 按 `patches/series` 顺序应用补丁；`--check` 仅做可应用性检查；已应用的补丁自动跳过 |
| `build.sh` | 用 `args/` 下对应平台的 GN 参数生成构建文件，并用 `autoninja` 编译 `BUILD_TARGET`（默认 `chrome`） |
| `package-linux.sh` | 整理 Linux 运行文件为 payload（tar.gz） |
| `package-macos.sh` | 把 `Chrome.app` 整理为 `lc-chromium.app` 的 payload |
| `package-windows.ps1` | 整理 Windows 运行文件为 payload.zip（PowerShell） |
| `make-installers.sh` | 生成在线/离线安装包（Windows 调 NSIS，Linux/macOS 渲染安装脚本） |
| `upload-imgbed.sh` | 上传产物到 `https://img.legspcpd.qzz.io/`，支持普通与分块上传 |

## 环境变量

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `CHROMIUM_VERSION` | 工作流中的 `DEFAULT_CHROMIUM_VERSION` | 目标 Chromium 版本 tag，如 `158.0.8127.107` |
| `DEPOT_TOOLS_DIR` | `.cache/depot_tools` | depot_tools 目录 |
| `CHROMIUM_ROOT` | `.cache/chromium` | Chromium 工作区根目录（含 `src/`） |
| `CHROMIUM_SRC` | `$CHROMIUM_ROOT/src` | 补丁应用目标 |
| `BUILD_TARGET` | `chrome` | 编译目标 |
| `GN_ARGS_FILE` | 按平台自动选择 | `args/default.gn` / `args/windows.gn` / `args/mac.gn` |
| `JOBS` | CPU 核心数 | 并行任务数 |
| `EXTRA_GN_ARGS` | 空 | 追加/覆盖 GN 参数 |
| `IMGBED_TOKEN` | GitHub Secret | 图床 Token（仅在 Actions Secrets 中保存） |
| `IMGBED_BASE_URL` | `https://img.legspcpd.qzz.io` | 图床地址 |
| `IMGBED_PAYLOAD_URL` | 构建时注入 | 在线安装包使用的图床备用地址 |

## 本地调试的正确方式

不要在本地下载源码。验证补丁的方法只有两种：

1. 推送到 GitHub，在 Actions 中触发构建，查看日志；
2. 在 Actions 构建出的云端环境中调试（不涉及本地目录）。

脚本中任何涉及 `fetch`、`gclient`、`gn`、`ninja`、`makensis` 的操作都只会在 CI 里发生。
