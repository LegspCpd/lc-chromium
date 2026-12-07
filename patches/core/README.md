# patches/core —— 核心补丁

存放**核心级**改动，通常涉及：

- 关闭遥测、崩溃上报、指标上传等默认数据收集行为；
- 隐私与安全默认值强化（第三方 Cookie、Referrer、权限默认值等）；
- 移除或禁用 Google 服务集成、后台更新、实验性上报；
- 与构建/功能开关强相关、必须优先应用的基础改动。

## 约定

- 文件命名：`<四位序号>-<简短英文描述>.patch`，例如 `0001-disable-metrics-upload.patch`；
- 使用 `git apply` 可应用的 git 格式补丁（`git format-patch` 生成），默认按 `-p1` 解析；
- 补丁路径必须相对 Chromium 源码根目录（`src/`）；
- 新增补丁后，务必在 `patches/series` 中登记序号位置。

> 本目录只存放补丁，不存放任何 Chromium 源码。禁止在本地应用或验证补丁，
> 一切验证在 GitHub Actions 中完成。
