#!/usr/bin/env bash
# ===========================================================================
# scripts/download-chromium.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
#
# 本脚本负责在 CI 环境中：
#   1. 获取 depot_tools；
#   2. 下载 CHROMIUM_VERSION 指定的官方 Chromium 源码（浅克隆，不带历史）；
#   3. 同步依赖（gclient sync）并运行 hooks。
#
# ⚠️ 严禁在本地执行本脚本，严禁在本地下载 Chromium 源码。
#    仓库所有者已明确要求：本仓库只维护补丁，所有源码下载与构建都在
#    GitHub Actions 中完成。
#
# 可用环境变量：
#   CHROMIUM_VERSION  必填，例如 158.0.8127.107
#   DEPOT_TOOLS_DIR   depot_tools 存放目录（默认 .cache/depot_tools）
#   CHROMIUM_ROOT     Chromium 工作区目录（默认 .cache/chromium）
#   JOBS              并行任务数（默认 CPU 核心数）
# ===========================================================================
set -euo pipefail

# ---- 安全闸门：非 CI 环境直接退出 -----------------------------------------
if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/download-chromium.sh 只允许在 GitHub Actions 中运行。" >&2
  echo "      本仓库严禁在本地下载 Chromium 源码。" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHROMIUM_VERSION="${CHROMIUM_VERSION:?必须通过环境变量设置 CHROMIUM_VERSION，例如 158.0.8127.107}"
DEPOT_TOOLS_DIR="${DEPOT_TOOLS_DIR:-${REPO_ROOT}/.cache/depot_tools}"
CHROMIUM_ROOT="${CHROMIUM_ROOT:-${REPO_ROOT}/.cache/chromium}"
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"

echo "==> Chromium 版本: ${CHROMIUM_VERSION}"
echo "==> depot_tools : ${DEPOT_TOOLS_DIR}"
echo "==> 源码目录    : ${CHROMIUM_ROOT}"

mkdir -p "$(dirname "${DEPOT_TOOLS_DIR}")" "${CHROMIUM_ROOT}"

# ---- 1. 获取 depot_tools ---------------------------------------------------
if [[ ! -d "${DEPOT_TOOLS_DIR}/.git" ]]; then
  echo "==> 克隆 depot_tools"
  git clone --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git "${DEPOT_TOOLS_DIR}"
else
  echo "==> 复用缓存中的 depot_tools"
fi
export PATH="${DEPOT_TOOLS_DIR}:${PATH}"
# 使用缓存时避免 depot_tools 自行更新导致的不确定性
export DEPOT_TOOLS_UPDATE="${DEPOT_TOOLS_UPDATE:-0}"

# ---- 2. 拉取 Chromium 源码（浅克隆） ---------------------------------------
cd "${CHROMIUM_ROOT}"

if [[ ! -f .gclient ]]; then
  echo "==> 初始化 Chromium 工作区（--no-hooks --no-history）"
  fetch --nohooks --no-history chromium
else
  echo "==> 复用已存在的 Chromium 工作区"
fi

cd "${CHROMIUM_ROOT}/src"

# 定位到指定版本的 tag（tag 不存在时按需抓取）
if ! git rev-parse --verify --quiet "refs/tags/${CHROMIUM_VERSION}" >/dev/null; then
  echo "==> 抓取版本标签 ${CHROMIUM_VERSION}"
  git fetch --depth 1 origin \
    "refs/tags/${CHROMIUM_VERSION}:refs/tags/${CHROMIUM_VERSION}"
fi

echo "==> 切换到 ${CHROMIUM_VERSION}"
git checkout --force "refs/tags/${CHROMIUM_VERSION}"

# ---- 3. 同步第三方依赖并运行 hooks -----------------------------------------
cd "${CHROMIUM_ROOT}"
echo "==> gclient sync"
gclient sync -D --no-history -j "${JOBS}" --revision "src@${CHROMIUM_VERSION}"

echo "==> gclient runhooks（下载 clang、sysroot 等工具链）"
gclient runhooks

echo "==> Chromium ${CHROMIUM_VERSION} 准备完成"
