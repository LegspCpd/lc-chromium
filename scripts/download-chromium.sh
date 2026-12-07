#!/usr/bin/env bash
# ===========================================================================
# scripts/download-chromium.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
#
# 在 CI 环境中：
#   1. 获取 depot_tools；
#   2. 下载 CHROMIUM_VERSION 指定的官方 Chromium 源码（浅克隆，不带历史）；
#   3. 同步依赖（gclient sync）并运行 hooks。
#
# ⚠️ 严禁在本地执行本脚本，严禁在本地下载 Chromium 源码。
#    本仓库只维护补丁，所有源码下载与构建都在 GitHub Actions 中完成。
#
# 可用环境变量：
#   CHROMIUM_VERSION  必填，例如 158.0.8127.107
#   DEPOT_TOOLS_DIR   depot_tools 存放目录（默认 .cache/depot_tools）
#   CHROMIUM_ROOT     Chromium 工作区目录（默认 .cache/chromium）
#   JOBS              并行任务数（默认 CPU 核心数）
# ===========================================================================
set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/download-chromium.sh 只允许在 GitHub Actions 中运行。" >&2
  echo "      本仓库严禁在本地下载 Chromium 源码。" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHROMIUM_VERSION="${CHROMIUM_VERSION:?必须通过环境变量设置 CHROMIUM_VERSION，例如 158.0.8127.107}"
DEPOT_TOOLS_DIR="${DEPOT_TOOLS_DIR:-${REPO_ROOT}/.cache/depot_tools}"
CHROMIUM_ROOT="${CHROMIUM_ROOT:-${REPO_ROOT}/.cache/chromium}"
JOBS="${JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)}"

CASE_OS="$(uname -s)"
echo "==> 平台          : ${CASE_OS}"
echo "==> Chromium 版本 : ${CHROMIUM_VERSION}"
echo "==> depot_tools   : ${DEPOT_TOOLS_DIR}"
echo "==> 源码目录      : ${CHROMIUM_ROOT}"

mkdir -p "$(dirname "${DEPOT_TOOLS_DIR}")" "${CHROMIUM_ROOT}"

# ---- 1. 获取 depot_tools ---------------------------------------------------
if [[ ! -d "${DEPOT_TOOLS_DIR}/.git" ]]; then
  echo "==> 克隆 depot_tools"
  git clone --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git "${DEPOT_TOOLS_DIR}"
else
  echo "==> 复用缓存中的 depot_tools"
fi
export PATH="${DEPOT_TOOLS_DIR}:${PATH}"

# 首次使用（或缓存缺失）时，depot_tools 需要先完成 bootstrap，
# 否则 fetch / gclient 会直接报 "python3_bin_reldir.txt not found"。
# Windows 必须走 .bat 包装器，Linux/macOS 直接用 shell 版。
IS_WINDOWS=0
case "${CASE_OS}" in
  MINGW*|MSYS*|CYGWIN*) IS_WINDOWS=1 ;;
esac

depot_cmd() {
  if [[ "${IS_WINDOWS}" -eq 1 ]]; then
    cmd //c "$@"
  else
    "$@"
  fi
}

if [[ ! -f "${DEPOT_TOOLS_DIR}/python3_bin_reldir.txt" ]]; then
  echo "==> 初始化 depot_tools（bootstrap）"
  if [[ "${IS_WINDOWS}" -eq 1 ]]; then
    ( cd "${DEPOT_TOOLS_DIR}" && ( cmd //c ensure_bootstrap.bat || cmd //c update_depot_tools.bat ) ) || true
  else
    ( cd "${DEPOT_TOOLS_DIR}" && ( ./ensure_bootstrap || ./update_depot_tools ) ) || true
  fi
fi

if [[ ! -f "${DEPOT_TOOLS_DIR}/python3_bin_reldir.txt" ]]; then
  echo "==> bootstrap 未完成，直接运行 gclient 触发自更新"
  ( cd "${DEPOT_TOOLS_DIR}" && depot_cmd gclient --version ) || true
fi

if [[ ! -f "${DEPOT_TOOLS_DIR}/python3_bin_reldir.txt" ]]; then
  echo "错误：depot_tools bootstrap 失败（缺少 python3_bin_reldir.txt）" >&2
  exit 1
fi
export DEPOT_TOOLS_UPDATE="${DEPOT_TOOLS_UPDATE:-0}"

# Windows：优先使用 VS 2022（与 runner 镜像已安装的 Windows SDK 匹配），
# 避免 vs_toolchain 选中要求 SDK 10.0.28000.0 的新版 VS 而报 SDK 缺失。
if [[ "${CASE_OS}" == MINGW* || "${CASE_OS}" == MSYS* || "${CASE_OS}" == CYGWIN* ]]; then
  export DEPOT_TOOLS_WIN_TOOLCHAIN=0
  export GYP_MSVS_VERSION=2022
  VSWHERE="/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe"
  if [[ -x "${VSWHERE}" && -z "${GYP_MSVS_OVERRIDE_PATH:-}" ]]; then
    VS_PATH="$("${VSWHERE}" -latest -version '[17.0,18.0)' -products '*' \
      -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 \
      -property installationPath | tr -d '\r')"
    if [[ -z "${VS_PATH}" ]]; then
      VS_PATH="$("${VSWHERE}" -latest -products '*' \
        -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 \
        -property installationPath | tr -d '\r')"
    fi
    if [[ -n "${VS_PATH}" ]]; then
      export GYP_MSVS_OVERRIDE_PATH="${VS_PATH}"
      echo "==> Visual Studio: ${GYP_MSVS_OVERRIDE_PATH}"
    fi
  fi
fi

# ---- 2. 拉取 Chromium 源码（浅克隆） ---------------------------------------
cd "${CHROMIUM_ROOT}"

if [[ ! -f .gclient ]]; then
  echo "==> 初始化 Chromium 工作区（--nohooks --no-history）"
  depot_cmd fetch --nohooks --no-history chromium
else
  echo "==> 复用已存在的 Chromium 工作区"
fi

cd "${CHROMIUM_ROOT}/src"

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
depot_cmd gclient sync -D --no-history -j "${JOBS}"

echo "==> depot_cmd gclient runhooks（下载 clang、sysroot 等工具链）"
depot_cmd gclient runhooks

echo "==> Chromium ${CHROMIUM_VERSION} 准备完成"
