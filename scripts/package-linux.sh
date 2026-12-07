#!/usr/bin/env bash
# ===========================================================================
# scripts/package-linux.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
# 把 Linux 构建产物整理成可再分发的 payload（tar.gz）。
# ===========================================================================
set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/package-linux.sh 只允许在 GitHub Actions 中运行。" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHROMIUM_ROOT="${CHROMIUM_ROOT:-${REPO_ROOT}/.cache/chromium}"
CHROMIUM_SRC="${CHROMIUM_ROOT}/src"
OUT="${CHROMIUM_SRC}/out/Release"
DIST_DIR="${DIST_DIR:-${REPO_ROOT}/dist}"
PAYLOAD_NAME="lc-chromium-linux-x64-payload.tar.gz"

if [[ ! -x "${OUT}/chrome" ]]; then
  echo "错误：找不到构建产物 ${OUT}/chrome" >&2
  exit 1
fi

echo "==> 整理 Linux 产物"
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT

# 只拷贝运行所需内容，排除编译中间文件
tar -C "${OUT}" -cf - \
  --exclude='./obj' \
  --exclude='./gen' \
  --exclude='*.ninja' \
  --exclude='*.ninja_deps' \
  --exclude='*.ninja_log' \
  --exclude='./.ninja*' \
  --exclude='./args.gn' \
  --exclude='*.o' \
  --exclude='*.a' \
  --exclude='*.d' \
  . | tar -C "${STAGE}" -xf -

mkdir -p "${DIST_DIR}"
tar -C "${STAGE}" -czf "${DIST_DIR}/${PAYLOAD_NAME}" .
echo "==> 生成 ${DIST_DIR}/${PAYLOAD_NAME}（$(du -h "${DIST_DIR}/${PAYLOAD_NAME}" | cut -f1)）"
