# lc-chromium

基于官方 [Chromium](https://www.chromium.org/Home/) 的定制浏览器项目，采用**纯补丁仓库（Patch-only Repository）**模式。

> **⚠️ 强制规定：本仓库严禁在本地下载、克隆或编译 Chromium 源码。**
> 所有源码下载、补丁应用、编译、打包、上传与发布都必须在 GitHub Actions 中完成，
> 构建产物自动发布到 [GitHub Releases](https://github.com/LegspCpd/lc-chromium/releases)，
> 并同步上传到图床作为备用下载地址。
>
> 本地只允许：维护补丁（`patches/`）、脚本（`scripts/`）、构建参数（`args/`）、安装包模板（`installers/`）、文档（`docs/`）。
> 禁止在本地执行 `fetch`、`gclient`、`gn`、`ninja`、`autoninja` 等任何与源码下载或编译相关的命令。

## 支持平台

| 平台 | 架构 | 构建环境 | 产物 |
| --- | --- | --- | --- |
| Windows | x64 | `windows-2022` | 在线安装包、离线安装包（NSIS） |
| Linux | x64 | `ubuntu-latest` | 在线安装脚本、离线安装包（tar.gz） |
| macOS | arm64 | `macos-15` | 在线安装脚本、离线安装包（zip） |

## 安装包与安装目录规则

每个平台都会产出**在线版**和**离线版**两种安装包：

- **离线版**：安装包里包含完整浏览器文件，无需联网即可安装；
- **在线版**：体积小，安装时按以下顺序下载完整文件：
  1. GitHub Releases（`https://github.com/LegspCpd/lc-chromium/releases/latest/download/...`）；
  2. GitHub 连不上时，自动切换到图床备用地址 `https://img.legspcpd.qzz.io/`。

**安装目录规则：**

- **Windows**：安装程序启动后**先让用户选择盘符**（C:、D:、E: ……），
  然后在所选盘符下**强制创建 `lc-chromium` 目录**，所有文件都安装到该目录，
  不再像原版 Chrome 那样默认装到 `C:\Program Files`。卸载时只删除该目录。
- **Linux**：安装脚本提示选择安装目录，默认 `/opt/lc-chromium`（无权限时回退到 `~/.local/lc-chromium`），
  目录名统一带 `lc-chromium` 前缀。
- **macOS**：安装脚本提示选择安装目录，默认 `~/Applications`，安装 `lc-chromium.app`。

## 仓库结构

```
lc-chromium/
├── .github/workflows/build.yml   # 三平台构建 + 图床上传 + Release 发布
├── patches/
│   ├── core/                     # 核心补丁（去遥测、隐私、安全）
│   ├── extra/                    # 额外功能补丁（品牌化、UI、默认设置）
│   └── series                    # 补丁应用顺序
├── scripts/                      # 仅在 Actions 中运行的脚本
│   ├── download-chromium.sh      # 下载指定版本源码
│   ├── apply-patches.sh          # 按 series 应用补丁
│   ├── build.sh                  # gn gen + autoninja
│   ├── package-linux.sh          # 整理 Linux payload
│   ├── package-macos.sh          # 整理 macOS payload
│   ├── package-windows.ps1       # 整理 Windows payload
│   ├── make-installers.sh        # 生成在线/离线安装包
│   ├── upload-imgbed.sh          # 上传产物到图床（普通 + 分块）
│   └── README.md
├── installers/
│   ├── windows/lc-chromium.nsi   # NSIS 安装器（选择盘符 → 固定 lc-chromium 目录）
│   ├── linux/install.sh.in       # Linux 安装脚本模板
│   └── macos/install.command.in  # macOS 安装脚本模板
├── args/
│   ├── default.gn                # Linux 构建参数
│   ├── windows.gn                # Windows 构建参数
│   └── mac.gn                    # macOS 构建参数
├── docs/
│   ├── development.md            # 开发与补丁流程
│   └── installers.md             # 安装包与图床说明
├── .gitignore
├── README.md
└── LICENSE
```

## 构建流程（全部在云端）

1. 推送 `main`，或在 **Actions → Build lc-chromium → Run workflow** 手动触发（可填写 Chromium 版本）；
2. 三个平台并行：安装依赖 → `depot_tools` 下载固定版本 Chromium → 应用 `patches/series` → 编译 `chrome`；
3. 打包 payload，上传图床得到备用地址；
4. 生成在线/离线安装包（Windows 用 NSIS，Linux/macOS 用安装脚本）；
5. 上传 Artifact；
6. 三个平台全部成功后，自动创建 GitHub Release，说明中同时给出 GitHub 与图床下载地址。

固定版本位于工作流环境变量 `DEFAULT_CHROMIUM_VERSION`（当前 `158.0.8127.107`，接近当前稳定版），**不使用 Chromium `main` 分支**。

图床凭据通过仓库 Secret `IMGBED_TOKEN` 注入，脚本和日志中都不会出现明文 Token。

## 如何贡献一个补丁

1. 在 Actions 中基于当前固定版本完成一次基线构建；
2. 在云端 Chromium 源码树中修改代码，用 `git format-patch -1 --no-stat` 生成补丁；
3. 放入 `patches/core/`（隐私/遥测等核心改动）或 `patches/extra/`（额外功能）；
4. 在 `patches/series` 中按顺序登记，例如 `core/0001-disable-metrics-upload.patch`；
5. 推送后等待 Actions 验证。补丁失败时日志会指出冲突文件，基于新版本重新生成即可。

补丁命名：`<四位序号>-<简短英文描述>.patch`。

## 许可

本项目自身代码遵循 [BSD 3-Clause License](LICENSE)；Chromium 源码及其补丁遵循 Chromium 项目自身的许可协议。
