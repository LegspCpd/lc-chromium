#!/usr/bin/env bash
# ===========================================================================
# scripts/build.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
#
# 在已完成“源码下载 + 补丁应用”的 Chromium 源码树上：
#   1. 用 args/ 下对应的 GN 参数生成构建文件；
#   2. 使用 autoninja 编译指定目标（默认 chrome）。
#
# 可用环境变量：
#   CHROMIUM_ROOT    Chromium 工作区（默认 .cache/chromium）
#   GN_ARGS_FILE     GN 参数文件（默认按平台自动选择）
#   BUILD_TARGET     编译目标（默认 chrome）
#   EXTRA_GN_ARGS    追加的 GN 参数，会覆盖参数文件中的同名参数
#   OUT_DIR          输出目录（默认 out/Release）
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
BUILD_TARGET="${BUILD_TARGET:-chrome}"
OUT_DIR="${OUT_DIR:-out/Release}"
CASE_OS="$(uname -s)"

if [[ -z "${GN_ARGS_FILE:-}" ]]; then
  case "${CASE_OS}" in
    MINGW*|MSYS*|CYGWIN*) GN_ARGS_FILE="${REPO_ROOT}/args/windows.gn" ;;
    Darwin)               GN_ARGS_FILE="${REPO_ROOT}/args/mac.gn" ;;
    *)                    GN_ARGS_FILE="${REPO_ROOT}/args/default.gn" ;;
  esac
fi

# GN_ARGS_FILE 允许是相对仓库根目录的路径（工作流里传的是 args/xxx.gn）
if [[ "${GN_ARGS_FILE}" != /* ]]; then
  GN_ARGS_FILE="${REPO_ROOT}/${GN_ARGS_FILE}"
fi

if [[ ! -d "${CHROMIUM_SRC}" ]]; then
  echo "错误：找不到 Chromium 源码目录 ${CHROMIUM_SRC}" >&2
  exit 1
fi
if [[ ! -f "${GN_ARGS_FILE}" ]]; then
  echo "错误：找不到 GN 参数文件 ${GN_ARGS_FILE}" >&2
  exit 1
fi

export DEPOT_TOOLS_DIR="${DEPOT_TOOLS_DIR:-${REPO_ROOT}/.cache/depot_tools}"
export PATH="${DEPOT_TOOLS_DIR}:${PATH}"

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

# ccache：Linux / macOS 使用；Windows 的 GN 不支持 cc_wrapper
if [[ "${CASE_OS}" != MINGW* && "${CASE_OS}" != MSYS* && "${CASE_OS}" != CYGWIN* ]] && command -v ccache >/dev/null 2>&1; then
  export CCACHE_DIR="${CCACHE_DIR:-${REPO_ROOT}/.cache/ccache}"
  export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-4G}"
  export CCACHE_COMPRESS="${CCACHE_COMPRESS:-1}"
  ccache --zero-stats >/dev/null 2>&1 || true
  ccache -M "${CCACHE_MAXSIZE}" >/dev/null 2>&1 || true
fi

cd "${CHROMIUM_SRC}"

depot_cmd() {
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*) cmd //c "$@" ;;
    *) "$@" ;;
  esac
}

GN_ARGS="$(cat "${GN_ARGS_FILE}")"
if [[ -n "${EXTRA_GN_ARGS:-}" ]]; then
  GN_ARGS="${GN_ARGS}
${EXTRA_GN_ARGS}"
fi

echo "==> 生成构建文件（${OUT_DIR}，参数来自 $(basename "${GN_ARGS_FILE}")）"
depot_cmd gn gen "${OUT_DIR}" --args="${GN_ARGS}"

echo "==> 开始编译目标: ${BUILD_TARGET}"
depot_cmd autoninja -C "${OUT_DIR}" "${BUILD_TARGET}"

echo "==> 编译完成，产物位于 ${CHROMIUM_SRC}/${OUT_DIR}"
ccache --show-stats 2>/dev/null || true
