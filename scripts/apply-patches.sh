#!/usr/bin/env bash
# ===========================================================================
# scripts/apply-patches.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
#
# 按 patches/series 中的顺序，把本仓库的补丁应用到 Chromium 源码树。
#
# 用法（在 CI 中）：
#   CHROMIUM_SRC=/path/to/chromium/src bash scripts/apply-patches.sh
#   bash scripts/apply-patches.sh --check      # 只检查能否干净应用，不落盘
#
# 说明：
#   - patches/series 每行一个补丁路径，相对 patches/ 目录，例如 core/0001-xxx.patch；
#   - 以 # 开头为注释，空行忽略；
#   - 补丁通过 `git apply` 应用，默认按 -p1 解析（git format-patch 的默认格式）；
#   - 如果补丁已经应用过（常见于复用了源码缓存），会跳过而不是报错；
#   - 任一补丁应用失败即退出，并打印冲突信息，方便在 Actions 日志中定位。
#
# ⚠️ 严禁在本地运行本脚本或下载 Chromium 源码做验证。
# ===========================================================================
set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/apply-patches.sh 只允许在 GitHub Actions 中运行。" >&2
  echo "      本仓库严禁在本地下载源码或应用补丁进行构建验证。" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PATCH_ROOT="${REPO_ROOT}/patches"
SERIES="${PATCH_ROOT}/series"
CHROMIUM_ROOT="${CHROMIUM_ROOT:-${REPO_ROOT}/.cache/chromium}"
CHROMIUM_SRC="${CHROMIUM_SRC:-${CHROMIUM_ROOT}/src}"

DRY_RUN=0
if [[ "${1:-}" == "--check" ]]; then
  DRY_RUN=1
fi

if [[ ! -d "${CHROMIUM_SRC}" ]]; then
  echo "错误：找不到 Chromium 源码目录 ${CHROMIUM_SRC}" >&2
  exit 1
fi
if [[ ! -f "${SERIES}" ]]; then
  echo "错误：找不到补丁清单 ${SERIES}" >&2
  exit 1
fi

echo "==> Chromium 源码: ${CHROMIUM_SRC}"
echo "==> 补丁清单    : ${SERIES}"
[[ "${DRY_RUN}" -eq 1 ]] && echo "==> 模式: 仅检查（--check）"

applied=0
skipped=0

while IFS= read -r raw_line || [[ -n "${raw_line}" ]]; do
  # 去掉行尾注释与首尾空白
  line="${raw_line%%#*}"
  line="$(printf '%s' "${line}" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
  [[ -z "${line}" ]] && continue

  patch_file="${PATCH_ROOT}/${line}"
  if [[ ! -f "${patch_file}" ]]; then
    echo "错误：series 中登记的补丁不存在: ${line}" >&2
    exit 1
  fi

  # 已经应用过的补丁（反向检查通过）直接跳过，避免复用缓存时重复应用
  if git -C "${CHROMIUM_SRC}" apply --reverse --check "${patch_file}" >/dev/null 2>&1; then
    echo "--> 已应用，跳过: ${line}"
    skipped=$((skipped + 1))
    continue
  fi

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "--> 检查: ${line}"
    git -C "${CHROMIUM_SRC}" apply --check "${patch_file}"
  else
    echo "--> 应用: ${line}"
    if ! git -C "${CHROMIUM_SRC}" apply --whitespace=nowarn "${patch_file}"; then
      if [[ "${APPLY_STRICT:-1}" == "1" ]]; then
        echo "错误：补丁应用失败: ${line}" >&2
        echo "      通常是该补丁与 Chromium ${CHROMIUM_VERSION:-当前} 版本不匹配，需要更新补丁。" >&2
        exit 1
      fi
      echo "警告：补丁应用失败，已跳过: ${line}" >&2
      echo "${line}" >> "${CHROMIUM_SRC}/skipped-patches.txt" 2>/dev/null || true
      skipped=$((skipped + 1))
      continue
    fi
  fi
  applied=$((applied + 1))
done < "${SERIES}"

if [[ "${DRY_RUN}" -eq 1 ]]; then
  echo "==> 检查完成：${applied} 个补丁可应用，${skipped} 个已应用"
else
  echo "==> 补丁应用完成：新应用 ${applied} 个，跳过 ${skipped} 个"
fi
