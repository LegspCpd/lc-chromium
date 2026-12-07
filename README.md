# lc-chromium

基于官方 [Chromium](https://www.chromium.org/Home/) 的定制浏览器项目，采用社区主流的**纯补丁仓库（Patch-only Repository）**模式。

> **⚠️ 强制规定：本仓库严禁在本地下载或编译 Chromium 源码。所有构建必须通过 GitHub Actions 完成，构建产物将自动发布到 Releases。**
>
> 本地只允许做：维护补丁（`patches/`）、脚本（`scripts/`）、构建参数（`args/`）、文档（`docs/`）。
> 禁止在本地执行 `fetch`、`gclient`、`gn`、`ninja`、`autoninja` 等任何与源码下载或编译相关的命令。

## 这个仓库包含什么

本仓库**不包含**完整 Chromium 源码，只维护让官方 Chromium 变成定制浏览器的“差异部分”：

```
lc-chromium/
├── .github/
│   └── workflows/
│       └── build.yml          # 构建 + 自动发布 Release 的完整工作流
├── patches/
│   ├── core/                  # 核心补丁：去遥测、隐私、安全相关改动
│   ├── extra/                 # 额外功能补丁：UI、默认设置、品牌化等
│   └── series                 # 补丁应用顺序（每行一个补丁路径）
├── scripts/
│   ├── download-chromium.sh   # 在 Actions 中下载指定版本 Chromium 源码
│   ├── apply-patches.sh       # 在 Actions 中按 series 顺序应用补丁
│   ├── build.sh               # 在 Actions 中生成构建文件并编译
│   └── README.md              # 脚本使用说明与安全警告
├── args/
│   └── default.gn             # GN 构建参数
├── docs/
│   └── development.md         # 开发与贡献指南
├── .gitignore
├── README.md
└── LICENSE
```

## 工作流程（全部在云端）

1. 向 `main` 分支推送（或手动触发 workflow）后，GitHub Actions 自动启动；
2. Actions 中安装编译依赖，克隆 `depot_tools`，下载 `CHROMIUM_VERSION` 指定的官方 Chromium 源码；
3. 按 `patches/series` 的顺序，把本仓库的补丁应用到 Chromium 源码树；
4. 使用 `args/default.gn` 生成构建文件，编译 `chrome`；
5. 打包产物，上传为 Artifact，并自动创建 GitHub Release。

只需在 GitHub 页面 **Actions → Build lc-chromium (Linux) → Run workflow** 手动触发，或在 `workflow_dispatch` 中填写 Chromium 版本号即可切换版本。

## 如何贡献一个补丁

1. 在 Actions 中基于当前固定版本构建一次（或在云端机器上准备一份 Chromium 源码，**不要在本地下载**）；
2. 修改源码后，用 `git format-patch` 生成补丁（建议 `git format-patch -1 --no-stat`）；
3. 将补丁放入 `patches/core/`（隐私/遥测等核心改动）或 `patches/extra/`（额外功能）；
4. 在 `patches/series` 中按正确顺序追加一行，例如 `core/0001-disable-metrics-upload.patch`；
5. 提交并推送，等待 Actions 验证补丁能干净地应用到目标版本上。

补丁命名规范：`<序号>-<简短描述>.patch`，如 `0001-remove-default-search-telemetry.patch`。

## 版本策略

- 构建版本固定在工作流环境变量 `DEFAULT_CHROMIUM_VERSION`（当前为 `158.0.8127.107`，接近当前稳定版），**不使用 Chromium `main` 分支**；
- 升级版本时，只需修改工作流中的 `DEFAULT_CHROMIUM_VERSION`，并重新验证全部补丁；
- 手动触发时可以在 `chromium_version` 输入框中临时指定其他版本。

## 产物

每次构建成功后会自动创建 Release（标签格式 `lc-<Chromium 版本>-<构建序号>`），产物为：

- `lc-chromium-<版本>-linux-x64.tar.gz`：可直接运行的非官方 Chromium 构建；
- `*.sha256`：产物校验和。

## 许可

本项目自身代码遵循 [BSD 3-Clause License](LICENSE)；Chromium 源码及其补丁遵循 Chromium 项目自身的许可协议。
