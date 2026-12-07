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

## 构建流水线（全部在云端，模块化 Job）

三条平台线各自独立（`build-linux.yml` / `build-windows.yml` / `build-macos.yml`），
每条线自己完成磁盘准备、编译、打包、测试、图床和发布，互不阻塞；发布到同一个
Release 标签 `lc-<版本>`，各自追加本平台资产与说明。

| 阶段 | Job | 职责 |
| --- | --- | --- |
| 1 | `prepare` | 校验 `patches/series`、解析版本（`version.txt`） |
| 2 | `build`（matrix ×3） | 下载源码 → 应用补丁 → 编译 → 产出 payload Artifact |
| 3 | `package-windows-offline` / `package-windows-online` / `package-linux` / `package-macos` | 各平台安装包，互不依赖、并行执行 |
| 4 | `verify`（matrix） | 结构检查、密钥文件、ELF/PE 格式、无头启动、扩展加载、SOCKS5（Tor） |
| 5 | `integrity` | 安装包齐全性、非空、SHA256 复核 |
| 6 | `imgbed`（matrix） | 上传 payload 到 `https://img.legspcpd.qzz.io/`（分块上传） |
| 7 | `release` | 汇总一次成功构建的产物并发布 GitHub Release（失败时回退到最近一次成功 run） |

- 触发：推送 `main` 或 **Actions → Build lc-chromium → Run workflow**；
- 不设置 `concurrency`：不同提交的构建互不阻塞，三平台矩阵并行；
- 版本由 `version.txt` 固定，每周由 `check-upstream.yml` 检测 Stable 更新（见 `docs/version-updates.md`）；
- 有测试失败时 Release 不发布该版本。

## 功能状态

各需求的真实落地状态（已实现 / 需自托管 / 不可行）见 [`docs/features.md`](docs/features.md)，
包括账号同步、Tor、Firefox 扩展、AI 入口清理等边界说明。

图床凭据通过仓库 Secret `IMGBED_TOKEN` 注入，脚本和日志中都不会出现明文 Token。

## 只取需要的源文件写补丁

不克隆整棵源码：按 `version.txt` 的版本单独取文件 → 修改 → 生成补丁 → CI 验证。

```bash
bash scripts/fetch-source-file.sh chrome/common/chrome_features.cc
# 编辑 sources/work/chrome/common/chrome_features.cc
bash scripts/make-patch.sh chrome/common/chrome_features.cc core 0002-my-change.patch
```

详见 [`docs/patching.md`](docs/patching.md)。`sources/` 已被 `.gitignore` 忽略，不会提交。

## 如何贡献一个补丁

1. 在 Actions 中基于当前固定版本完成一次基线构建；
2. 在云端 Chromium 源码树中修改代码，用 `git format-patch -1 --no-stat` 生成补丁；
3. 放入 `patches/core/`（隐私/遥测等核心改动）或 `patches/extra/`（额外功能）；
4. 在 `patches/series` 中按顺序登记，例如 `core/0001-disable-metrics-upload.patch`；
5. 推送后等待 Actions 验证。补丁失败时日志会指出冲突文件，基于新版本重新生成即可。

补丁命名：`<四位序号>-<简短英文描述>.patch`。

## 许可

本项目自身代码遵循 [BSD 3-Clause License](LICENSE)；Chromium 源码及其补丁遵循 Chromium 项目自身的许可协议。
