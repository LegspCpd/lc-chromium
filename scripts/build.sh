#!/usr/bin/env bash
# ===========================================================================
# scripts/build.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
#
# 在已完成“源码下载 + 补丁应用”的 Chromium 源码树上：
#   1. 用 args/default.gn 生成 GN 构建文件；
#   2. 使用 autoninja 编译指定目标（默认 chrome）。
#
# 可用环境变量：
#   CHROMIUM_ROOT    Chromium 工作区（默认 .cache/chromium）
#   BUILD_TARGET     编译目标（默认 chrome，可选 mini_installer 等）
#   EXTRA_GN_ARGS    追加的 GN 参数，会覆盖 args/default.gn 中的同名参数
#
# ⚠️ 本仓库严禁在本地编译 Chromium。本脚本仅作为 Actions 的构建入口。
# ===========================================================================
set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/build.sh 只允许在 GitHub Actions 中运行。" >&2
  echo "      本项目强制要求所有构建在 GitHub Actions 中完成，严禁本地编译。" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHROMIUM_ROOT="${CHROMIUM_ROOT:-${REPO_ROOT}/.cache/chromium}"
CHROMIUM_SRC="${CHROMIUM_ROOT}/src"
ARGS_FILE="${REPO_ROOT}/args/default.gn"
BUILD_TARGET="${BUILD_TARGET:-chrome}"
OUT_DIR="out/Release"

if [[ ! -d "${CHROMIUM_SRC}" ]]; then
  echo "错误：找不到 Chromium 源码目录 ${CHROMIUM_SRC}" >&2
  exit 1
fi
if [[ ! -f "${ARGS_FILE}" ]]; then
  echo "错误：找不到 GN 参数文件 ${ARGS_FILE}" >&2
  exit 1
fi

export DEPOT_TOOLS_DIR="${DEPOT_TOOLS_DIR:-${REPO_ROOT}/.cache/depot_tools}"
export PATH="${DEPOT_TOOLS_DIR}:${PATH}"

# ccache 配置：命中缓存目录即可显著加速增量构建
export CCACHE_DIR="${CCACHE_DIR:-${REPO_ROOT}/.cache/ccache}"
export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-4G}"
export CCACHE_COMPRESS="${CCACHE_COMPRESS:-1}"
ccache --zero-stats || true
ccache -M "${CCACHE_MAXSIZE}" || true

cd "${CHROMIUM_SRC}"

GN_ARGS="$(cat "${ARGS_FILE}")"
if [[ -n "${EXTRA_GN_ARGS:-}" ]]; then
  GN_ARGS="${GN_ARGS}
${EXTRA_GN_ARGS}"
fi

echo "==> 生成构建文件（${OUT_DIR}）"
gn gen "${OUT_DIR}" --args="${GN_ARGS}"

echo "==> 开始编译目标: ${BUILD_TARGET}"
autoninja -C "${OUT_DIR}" "${BUILD_TARGET}"

echo "==> 编译完成，产物位于 ${CHROMIUM_SRC}/${OUT_DIR}"
ccache --show-stats || true
