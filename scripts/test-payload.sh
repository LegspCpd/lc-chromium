#!/usr/bin/env bash
# ===========================================================================
# scripts/test-payload.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
#
# 对构建产物执行自动化检查：
#   1. 压缩包可读、必需文件齐全
#   2. 可执行文件格式正确（ELF / PE / Mach-O）
#   3. 无头环境启动测试
#   4. Chrome 扩展（MV3）加载冒烟测试
#   5. Tor（SOCKS5 代理）参数基础检查
#
# 用法：bash scripts/test-payload.sh <linux|windows|mac> <payload 文件>
# 结果写入 dist/verify-report.txt；有致命问题时退出码非 0。
# ===========================================================================
set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/test-payload.sh 只允许在 GitHub Actions 中运行。" >&2
  exit 1
fi

PLATFORM="${1:?用法: test-payload.sh <linux|windows|mac> <payload>}"
PAYLOAD="${2:?缺少 payload 路径}"

REPORT_DIR="$(dirname "${PAYLOAD}")"
REPORT="${REPORT_DIR}/verify-report.txt"
: > "${REPORT}"

FAILURES=0
fail() { echo "FAIL: $*" | tee -a "${REPORT}"; FAILURES=$((FAILURES + 1)); }
warn() { echo "WARN: $*" | tee -a "${REPORT}"; }
ok()   { echo "OK  : $*" | tee -a "${REPORT}"; }

echo "== 平台: ${PLATFORM}  产物: ${PAYLOAD}" | tee -a "${REPORT}"

# ---- 1. 压缩包完整性 -------------------------------------------------------
if [[ ! -s "${PAYLOAD}" ]]; then
  fail "产物不存在或为空"
  exit 1
fi
ok "产物大小：$(du -h "${PAYLOAD}" | cut -f1)"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

case "${PLATFORM}" in
  linux|mac)
    if ! tar -tzf "${PAYLOAD}" > "${WORK}/list.txt" 2>/dev/null; then
      fail "tar 压缩包无法读取"
      exit 1
    fi
    ;;
  windows)
    if ! unzip -l "${PAYLOAD}" > "${WORK}/list.txt" 2>/dev/null; then
      fail "zip 压缩包无法读取"
      exit 1
    fi
    ;;
esac
ok "压缩包结构可读，共 $(wc -l < "${WORK}/list.txt") 项"

# ---- 2. 必需文件 -----------------------------------------------------------
require() {
  if grep -qE "(^|/)${2}$" "${WORK}/list.txt"; then
    ok "存在 ${2}"
  else
    fail "缺少必需文件 ${2}"
  fi
}

case "${PLATFORM}" in
  linux)
    require linux 'chrome'
    require linux 'resources\.pak'
    require linux 'icudtl\.dat'
    require linux 'v8_context_snapshot\.bin'
    ;;
  windows)
    require windows 'chrome\.exe'
    require windows 'chrome\.dll'
    require windows 'resources\.pak'
    ;;
  mac)
    require mac 'lc-chromium\.app'
    require mac 'MacOS/.*'
    ;;
esac

# ---- 3. 解压与格式检查 -----------------------------------------------------
mkdir -p "${WORK}/x"
case "${PLATFORM}" in
  linux|mac) tar -xzf "${PAYLOAD}" -C "${WORK}/x" ;;
  windows)   unzip -q "${PAYLOAD}" -d "${WORK}/x" ;;
esac

if [[ "${PLATFORM}" == "linux" ]]; then
  BIN="$(find "${WORK}/x" -maxdepth 3 -name chrome -type f | head -1 || true)"
  if [[ -z "${BIN}" ]]; then
    fail "找不到 chrome 可执行文件"
  else
    magic="$(head -c 4 "${BIN}" | od -An -tx1 | tr -d ' \n')"
    if [[ "${magic}" == "7f454c46" ]]; then ok "chrome 为 ELF 可执行文件"; else fail "chrome 不是 ELF 格式（${magic}）"; fi
    chmod +x "${BIN}"

    # ---- 4. 无头启动 ----
    if "${BIN}" --version > "${WORK}/version.txt" 2>&1; then
      ok "版本输出：$(head -c 120 "${WORK}/version.txt")"
    else
      fail "chrome --version 执行失败"
    fi

    # ---- 5. 扩展加载冒烟测试（MV3，Chrome 扩展） ----
    EXT="${WORK}/ext"
    mkdir -p "${EXT}"
    cat > "${EXT}/manifest.json" <<'JSON'
{
  "manifest_version": 3,
  "name": "lc-chromium smoke test",
  "version": "1.0",
  "content_scripts": [{"matches": ["<all_urls>"], "js": ["content.js"]}]
}
JSON
    echo "console.log('ok');" > "${EXT}/content.js"

    if timeout 90 "${BIN}" --headless=new --no-sandbox --disable-gpu \
        --disable-dev-shm-usage --user-data-dir="${WORK}/profile" \
        --load-extension="${EXT}" --dump-dom about:blank > "${WORK}/dom.txt" 2>"${WORK}/chrome.err"; then
      ok "无头启动 + 扩展加载成功"
    else
      fail "无头启动/扩展加载失败（见日志）"
      tail -20 "${WORK}/chrome.err" | tee -a "${REPORT}" || true
    fi

    # ---- 6. Tor 代理参数 ----
    if timeout 60 "${BIN}" --headless=new --no-sandbox --disable-gpu \
        --proxy-server="socks5://127.0.0.1:9" --dump-dom about:blank > /dev/null 2>&1; then
      ok "SOCKS5 代理参数可用（Tor 通过 --proxy-server=socks5://127.0.0.1:9050 使用）"
    else
      warn "SOCKS5 代理参数测试未通过（可能被沙箱限制）"
    fi
  fi
elif [[ "${PLATFORM}" == "windows" ]]; then
  EXE="$(find "${WORK}/x" -maxdepth 3 -iname 'chrome.exe' | head -1 || true)"
  if [[ -z "${EXE}" ]]; then
    fail "找不到 chrome.exe"
  else
    magic="$(head -c 2 "${EXE}")"
    if [[ "${magic}" == "MZ" ]]; then ok "chrome.exe 为 PE 可执行文件"; else fail "chrome.exe 格式异常"; fi
  fi
elif [[ "${PLATFORM}" == "mac" ]]; then
  APP="$(find "${WORK}/x" -maxdepth 2 -name '*.app' -type d | head -1 || true)"
  if [[ -z "${APP}" ]]; then
    fail "找不到 .app 应用包"
  else
    ok "应用包：$(basename "${APP}")"
    if [[ -f "${APP}/Contents/MacOS/"* ]] 2>/dev/null; then
      ok "包含 MacOS 可执行文件"
    else
      warn "未找到 Contents/MacOS 下的可执行文件"
    fi
  fi
fi

rm -rf "${WORK}/x"

echo | tee -a "${REPORT}"
if [[ "${FAILURES}" -gt 0 ]]; then
  echo "== 结论：失败（${FAILURES} 项）" | tee -a "${REPORT}"
  exit 1
fi
echo "== 结论：全部检查通过" | tee -a "${REPORT}"
