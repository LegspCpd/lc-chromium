# 功能状态与实现边界

本文件如实记录每一项需求当前在仓库里的落地状态。**只有标注「已实现」的内容才真正可用**；
其余项目给出了技术路径与阻塞原因，避免把未经验证的改动包装成已完成。

| 需求 | 状态 | 实现方式 / 阻塞原因 |
| --- | --- | --- |
| 纯补丁仓库，本地不编译 | ✅ 已实现 | 所有脚本带 `GITHUB_ACTIONS` 闸门，构建只在 Actions 中执行 |
| Linux / Windows 构建 | ✅ 流水线已实现 | `build.yml` 矩阵任务；Linux 已在托管 runner 上完成源码准备与编译 |
| macOS 构建 | ⚠️ 需自托管 runner | 托管 macOS runner 只有 14GB SSD，放不下 Chromium；用 `vars.LC_RUNNER_MACOS` 指向自托管 Mac |
| 在线 / 离线安装包 | ✅ 已实现 | Windows NSIS 两个 EXE；Linux/macOS 在线脚本 + 离线包 |
| 安装前选择盘符，固定 `lc-chromium` 目录 | ✅ 已实现（Windows） | NSIS 自定义页面枚举 C:–Z:，安装到 `<盘符>:\lc-chromium` |
| 优先 GitHub，失败切图床 | ✅ 已实现 | 在线安装包内写死 GitHub → `img.legspcpd.qzz.io` 的回退顺序 |
| 图床自动上传（含分块） | ✅ 已实现并实测 | `scripts/upload-imgbed.sh`，接口协议已按真实服务验证 |
| 每周检测上游稳定版并升级 | ✅ 已实现 | `check-upstream.yml`，ChromiumDash Stable 通道 |
| 发布最近一次成功构建 | ✅ 已实现 | Release 阶段优先本次产物，缺失时回退到最近一次成功 run 的 Artifact |
| 自动测试与完整性校验 | ✅ 已实现 | `test-payload.sh`、`verify-integrity.sh`（结构、ELF/PE、无头启动、扩展加载、SOCKS5） |
| Issue/PR 自动检查与回复 | ✅ 已实现（规则化） | `issue-triage.yml`：缺信息、崩溃、构建日志、PR 描述；可配 SMTP 邮件通知 |
| 去掉「问问 Gemini」与 AI 入口 | ⚠️ 未实现 | 需要在 `chrome/browser` 与 `chrome/app` 中删除相关 feature/UI 代码，并随版本维护补丁；本仓库当前 `patches/series` 为空，未加入未经编译验证的补丁 |
| 微软账号登录 + 同步 Edge 收藏夹 | ❌ 不可行 | 需要 Microsoft 授权的 OAuth 客户端与 Edge 收藏夹同步服务端协议，Chromium 本身不含该服务，无法靠补丁实现 |
| Google 账号登录 + 同步 Chrome 收藏夹 | ❌ 不可行（同一构建内） | 官方账号同步依赖 Google 服务端授权与品牌密钥；未品牌化的 Chromium 构建不带这些密钥，账号登录/同步会被服务端拒绝 |
| Tor / `.onion` 支持 | ✅ 参数级支持 | Chromium 可通过 `--proxy-server=socks5://127.0.0.1:9050` 走 Tor；未内置 Tor 二进制。安装包内可加启动参数或快捷方式，.onion 需要 Tor 代理在运行 |
| Firefox 扩展（.xpi）兼容 | ❌ 未实现 | Chromium 的扩展系统只支持 Chrome 的 `manifest.json`（MV2/MV3）格式，`.xpi` 的 `manifest.json` 与 WebExtensions API 差异无法通过补丁完整桥接 |

## 关于「通过补丁修改浏览器功能」

`patches/series` 的应用机制是完整的：把 `git format-patch` 生成的补丁放入
`patches/core/` 或 `patches/extra/`，在 `series` 里登记即可在每次构建时应用。

但**补丁必须在云端 Chromium 源码上验证**。本仓库不会把未经真实编译验证的补丁写入
`series`，因为一个上下文不匹配的补丁会让整条构建失败。上面标 ⚠️/❌ 的项目需要先有
自托管构建环境（或成功跑通一次 Linux 构建），再逐步生成并验证补丁。

## Tor 使用方式

```bash
# 先在本机运行 Tor（SocksPort 9050），然后
/opt/lc-chromium/chrome --proxy-server="socks5://127.0.0.1:9050" https://example.onion
```

Windows 上可用快捷方式附加同样的 `--proxy-server` 参数；在线/离线安装包均不包含 Tor 本体。
