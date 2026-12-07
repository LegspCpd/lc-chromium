#!/usr/bin/env bash
# ===========================================================================
# scripts/make-installers.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
#
# 生成三平台安装包：
#   Linux  : 在线安装脚本 + 离线安装包（客户端选择安装目录）
#   macOS  : 在线安装脚本 + 离线安装包（客户端选择安装目录）
#   Windows: 在线 EXE + 离线 EXE（先选择盘符，固定安装到 <盘符>:\lc-chromium）
#
# 环境变量：
#   PLATFORM            linux | mac | windows
#   VERSION             Chromium 版本号，如 158.0.8127.107
#   DIST_DIR            dist 目录
#   GITHUB_REPO         仓库，如 LegspCpd/lc-chromium（默认取 GITHUB_REPOSITORY）
#   IMGBED_PAYLOAD_URL  图床备用下载地址（可为空）
#   PAYLOAD_FILE        payload 文件路径（默认按平台推断）
# ===========================================================================
set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/make-installers.sh 只允许在 GitHub Actions 中运行。" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLATFORM="${PLATFORM:?必须设置 PLATFORM=linux|mac|windows}"
VERSION="${VERSION:?必须设置 VERSION}"
DIST_DIR="${DIST_DIR:-${REPO_ROOT}/dist}"
GITHUB_REPO="${GITHUB_REPO:-${GITHUB_REPOSITORY:-LegspCpd/lc-chromium}}"
IMGBED_PAYLOAD_URL="${IMGBED_PAYLOAD_URL:-}"

GH_BASE="https://github.com/${GITHUB_REPO}/releases/latest/download"

render_template() { # $1=模板  $2=输出  $3=payload 名  $4=variant  $5=github url
  python - "$1" "$2" "$VERSION" "$3" "$4" "$5" "${IMGBED_PAYLOAD_URL}" <<'PY'
import sys
tpl, out, version, payload, variant, gh_url, img_url = sys.argv[1:8]
with open(tpl, encoding="utf-8") as f:
    s = f.read()
for k, v in {
    "@VERSION@": version,
    "@PAYLOAD_NAME@": payload,
    "@VARIANT@": variant,
    "@GITHUB_URL@": gh_url,
    "@IMGBED_URL@": img_url,
}.items():
    s = s.replace(k, v)
with open(out, "w", encoding="utf-8", newline="\n") as f:
    f.write(s)
PY
  chmod +x "$2"
}

mkdir -p "${DIST_DIR}"

case "${PLATFORM}" in
  linux)
    PAYLOAD_NAME="lc-chromium-linux-x64-payload.tar.gz"
    PAYLOAD="${PAYLOAD_FILE:-${DIST_DIR}/${PAYLOAD_NAME}}"
    GH_URL="${GH_BASE}/${PAYLOAD_NAME}"

    # 1) 在线安装脚本
    render_template "${REPO_ROOT}/installers/linux/install.sh.in" \
      "${DIST_DIR}/lc-chromium-linux-x64-online-installer.sh" \
      "${PAYLOAD_NAME}" "online" "${GH_URL}"
    echo "==> 生成在线安装脚本 lc-chromium-linux-x64-online-installer.sh"

    # 2) 离线安装包（payload + install.sh）
    STAGE="$(mktemp -d)"
    trap 'rm -rf "${STAGE}"' EXIT
    BUNDLE="${STAGE}/lc-chromium-linux-x64-offline"
    mkdir -p "${BUNDLE}"
    cp "${PAYLOAD}" "${BUNDLE}/${PAYLOAD_NAME}"
    render_template "${REPO_ROOT}/installers/linux/install.sh.in" \
      "${BUNDLE}/install.sh" "${PAYLOAD_NAME}" "offline" "${GH_URL}"
    tar -C "${STAGE}" -czf "${DIST_DIR}/lc-chromium-linux-x64-offline-installer.tar.gz" \
      "lc-chromium-linux-x64-offline"
    echo "==> 生成离线安装包 lc-chromium-linux-x64-offline-installer.tar.gz"
    ;;

  mac)
    PAYLOAD_NAME="lc-chromium-macos-arm64-payload.tar.gz"
    PAYLOAD="${PAYLOAD_FILE:-${DIST_DIR}/${PAYLOAD_NAME}}"
    GH_URL="${GH_BASE}/${PAYLOAD_NAME}"

    # 1) 在线安装脚本（.command，双击可用）
    render_template "${REPO_ROOT}/installers/macos/install.command.in" \
      "${DIST_DIR}/lc-chromium-macos-arm64-online-installer.command" \
      "${PAYLOAD_NAME}" "online" "${GH_URL}"
    echo "==> 生成在线安装脚本 lc-chromium-macos-arm64-online-installer.command"

    # 2) 离线安装包（payload + install.command + .app）
    STAGE="$(mktemp -d)"
    trap 'rm -rf "${STAGE}"' EXIT
    BUNDLE="${STAGE}/lc-chromium-macos-arm64-offline"
    mkdir -p "${BUNDLE}"
    cp "${PAYLOAD}" "${BUNDLE}/${PAYLOAD_NAME}"
    render_template "${REPO_ROOT}/installers/macos/install.command.in" \
      "${BUNDLE}/install.command" "${PAYLOAD_NAME}" "offline" "${GH_URL}"
    tar -xzf "${PAYLOAD}" -C "${BUNDLE}"
    (cd "${STAGE}" && zip -qry "${DIST_DIR}/lc-chromium-macos-arm64-offline-installer.zip" \
      "lc-chromium-macos-arm64-offline")
    echo "==> 生成离线安装包 lc-chromium-macos-arm64-offline-installer.zip"
    ;;

  windows)
    PAYLOAD_NAME="lc-chromium-win-x64-payload.zip"
    PAYLOAD="${PAYLOAD_FILE:-${DIST_DIR}/${PAYLOAD_NAME}}"
    GH_URL="${GH_BASE}/${PAYLOAD_NAME}"

    if ! command -v makensis >/dev/null 2>&1; then
      echo "错误：未找到 makensis，请先安装 NSIS。" >&2
      exit 1
    fi

    makensis -V2 \
      -DLC_VARIANT=offline \
      -DPAYLOAD_FILE="${PAYLOAD}" \
      -DAPP_VERSION="${VERSION}" \
      -DGITHUB_PAYLOAD_URL="${GH_URL}" \
      -DIMGBED_PAYLOAD_URL="${IMGBED_PAYLOAD_URL}" \
      "${REPO_ROOT}/installers/windows/lc-chromium.nsi"
    mv "lc-chromium-win-x64-offline-setup.exe" "${DIST_DIR}/"

    makensis -V2 \
      -DLC_VARIANT=online \
      -DPAYLOAD_FILE="${PAYLOAD}" \
      -DAPP_VERSION="${VERSION}" \
      -DGITHUB_PAYLOAD_URL="${GH_URL}" \
      -DIMGBED_PAYLOAD_URL="${IMGBED_PAYLOAD_URL}" \
      "${REPO_ROOT}/installers/windows/lc-chromium.nsi"
    mv "lc-chromium-win-x64-online-setup.exe" "${DIST_DIR}/"

    echo "==> 生成 Windows 在线/离线安装包"
    ;;

  *)
    echo "错误：未知平台 ${PLATFORM}" >&2
    exit 1
    ;;
esac

echo "==> 当前 dist 目录："
ls -lh "${DIST_DIR}" || true
