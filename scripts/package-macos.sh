#!/usr/bin/env bash
# ===========================================================================
# scripts/package-macos.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
# 把 macOS 构建产物（Chrome.app）整理成 lc-chromium.app 的 payload。
# ===========================================================================
set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/package-macos.sh 只允许在 GitHub Actions 中运行。" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHROMIUM_ROOT="${CHROMIUM_ROOT:-${REPO_ROOT}/.cache/chromium}"
CHROMIUM_SRC="${CHROMIUM_ROOT}/src"
OUT="${CHROMIUM_SRC}/out/Release"
DIST_DIR="${DIST_DIR:-${REPO_ROOT}/dist}"
PAYLOAD_NAME="lc-chromium-macos-arm64-payload.tar.gz"

APP=""
for candidate in "${OUT}/Chrome.app" "${OUT}/Chromium.app"; do
  if [[ -d "${candidate}" ]]; then
    APP="${candidate}"
    break
  fi
done

if [[ -z "${APP}" ]]; then
  echo "错误：找不到构建产物 ${OUT}/Chrome.app" >&2
  exit 1
fi

echo "==> 整理 macOS 产物：${APP}"
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT

cp -a "${APP}" "${STAGE}/lc-chromium.app"
mkdir -p "${DIST_DIR}"
tar -C "${STAGE}" -czf "${DIST_DIR}/${PAYLOAD_NAME}" .
echo "==> 生成 ${DIST_DIR}/${PAYLOAD_NAME}（$(du -h "${DIST_DIR}/${PAYLOAD_NAME}" | cut -f1)）"
