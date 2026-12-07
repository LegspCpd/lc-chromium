# 补丁工作流（只取需要的源文件）

本仓库不克隆整棵 Chromium 源码。需要修改浏览器行为时，只按版本取出**涉及的那几个文件**，
在本机改完生成补丁，再交给 GitHub Actions 验证和编译。

## 1. 取文件（本机，单文件级别）

```bash
bash scripts/fetch-source-file.sh chrome/common/chrome_features.cc
```

- 版本来自 `version.txt`（当前 `158.0.8127.107`），通过 `chromium/chromium` 的 GitHub API 按 tag 取单个文件；
- 原始文件落在 `sources/pristine/<路径>`（只读参考）；
- 可编辑副本落在 `sources/work/<路径>`；
- `sources/` 已加入 `.gitignore`，不会进入仓库，也不会下载整棵源码树；
- 一次可以传多个路径；`--list` 只拉原始文件、不生成可编辑副本。

## 2. 修改

直接编辑 `sources/work/<路径>`。只改必要的最小范围，保持上游代码风格。

## 3. 生成补丁

```bash
bash scripts/make-patch.sh chrome/common/chrome_features.cc core 0001-disable-gemini-glic.patch
```

- 与 `sources/pristine` 做 diff，输出到 `patches/core/` 或 `patches/extra/`；
- 会自动在临时目录用 `git apply --check` 自检，不通过就报错，避免坏补丁进入 `series`。

## 4. 登记并验证

```bash
echo "core/0001-disable-gemini-glic.patch" >> patches/series
git add patches/ && git commit -m "feat(patch): disable Gemini/Glic entry points" && git push
```

推送后：

1. `prepare` 阶段解析 `patches/series`，校验每个补丁格式；
2. `build` 阶段在真实 Chromium 源码上 `git apply`，失败会指出冲突文件；
3. 通过后继续编译，`verify` 与 `integrity` 阶段检查产物。

## 5. 已有补丁

| 补丁 | 作用 |
| --- | --- |
| `core/0001-disable-gemini-glic.patch` | 关闭 Gemini in Chrome（Glic）主开关、Actor 与 Actor UI 默认值，移除 AI 助手入口 |

## 6. 原则

- 补丁必须能在目标版本上干净应用，**以 CI 结果为准**，本地 diff 自检只是第一道闸；
- 升级 `version.txt` 后所有补丁都要重新验证，冲突时重新生成；
- 不在 `series` 中保留未验证的补丁——一个坏补丁会让整条构建失败。
