#!/usr/bin/env bash
# ===========================================================================
# scripts/fetch-source-file.sh
# ---------------------------------------------------------------------------
# 本地辅助脚本：按 version.txt 的版本，只拉取「单个」Chromium 源文件，
# 用于在本机修改并生成补丁。不会克隆、不会下载整棵源码树。
#
# 用法：
#   bash scripts/fetch-source-file.sh chrome/common/chrome_features.cc
#   bash scripts/fetch-source-file.sh --list chrome/browser/ui/ui_features.cc
#
# 产物：
#   sources/pristine/<原路径>   原始文件（只读参考，git 忽略）
#   sources/work/<原路径>       可编辑副本（git 忽略）
#
# 说明：
#   - 通过 GitHub API（chromium/chromium 镜像）按 tag 取单个文件；
#   - 有 GITHUB_TOKEN 或本机 gh 登录时可避免速率限制；
#   - 构建仍然只在 GitHub Actions 中进行，本脚本不触发任何编译。
# ===========================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${CHROMIUM_VERSION:-$(tr -d '[:space:]' < "${REPO_ROOT}/version.txt")}"
UPSTREAM_REPO="${CHROMIUM_UPSTREAM_REPO:-chromium/chromium}"
BASE="${REPO_ROOT}/sources"

LIST_ONLY=0
if [[ "${1:-}" == "--list" ]]; then
  LIST_ONLY=1
  shift
fi

if [[ $# -eq 0 ]]; then
  echo "用法: $0 [--list] <Chromium 内路径> [...]" >&2
  exit 1
fi

TOKEN="${GITHUB_TOKEN:-}"
if [[ -z "${TOKEN}" ]] && command -v gh >/dev/null 2>&1; then
  TOKEN="$(gh auth token 2>/dev/null || true)"
fi

fetch_one() {
  local path="$1"
  local clean="${path#/}"
  local pristine="${BASE}/pristine/${clean}"
  local work="${BASE}/work/${clean}"
  mkdir -p "$(dirname "${pristine}")" "$(dirname "${work}")"

  local url="https://api.github.com/repos/${UPSTREAM_REPO}/contents/${clean}?ref=${VERSION}"
  local tmp
  tmp="$(mktemp)"

  if [[ -n "${TOKEN}" ]]; then
    curl -fsSL -H "Authorization: Bearer ${TOKEN}" -H "Accept: application/vnd.github+json" \
      "${url}" -o "${tmp}"
  else
    curl -fsSL -H "Accept: application/vnd.github+json" "${url}" -o "${tmp}"
  fi

  # GitHub 返回 base64 内容，用 Python 解码后由 shell 重定向写盘
  # （Windows 上的 python 不认 MSYS 路径，所以不在 Python 里直接打开目标文件）
  if ! python - "${tmp}" <<'PYEOF' > "${pristine}"
import base64, json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
if "content" not in data:
    print(data.get("message", "unknown error"), file=sys.stderr)
    raise SystemExit(1)
sys.stdout.buffer.write(base64.b64decode(data["content"]))
PYEOF
  then
    echo "错误：无法解析 GitHub API 响应（可能是路径不存在或触发限流）: ${path}" >&2
    head -c 300 "${tmp}" >&2 || true
    rm -f "${tmp}"
    return 1
  fi
  rm -f "${tmp}"

  if [[ "${LIST_ONLY}" -eq 1 ]]; then
    echo "${VERSION}  ${clean}  ($(wc -l < "${pristine}") 行)"
    rm -f "${work}"
    return 0
  fi

  cp "${pristine}" "${work}"
  echo "已获取 ${clean} -> sources/work/${clean}"
}

for p in "$@"; do
  fetch_one "$p"
done
