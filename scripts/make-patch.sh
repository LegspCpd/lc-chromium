#!/usr/bin/env bash
# ===========================================================================
# scripts/make-patch.sh
# ---------------------------------------------------------------------------
# 本地辅助脚本：把 sources/work 中修改过的文件与 sources/pristine 的原始版本
# 做 diff，生成可被 `git apply -p1` 应用的补丁，写入 patches/<area>/。
#
# 用法：
#   bash scripts/make-patch.sh <chromium 内路径> [core|extra] [补丁文件名]
#
# 生成后会在临时目录里做一次 `git apply --check` 自检，
# 避免把无法应用的补丁推进 series。
# ===========================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

REL="${1:?用法: make-patch.sh <chromium 内路径> [core|extra] [补丁文件名]}"
AREA="${2:-core}"
OUT_NAME="${3:-$(basename "${REL}" .cc).patch}"

PRISTINE="${REPO_ROOT}/sources/pristine/${REL}"
WORK="${REPO_ROOT}/sources/work/${REL}"
OUT="${REPO_ROOT}/patches/${AREA}/${OUT_NAME}"

if [[ ! -f "${PRISTINE}" ]]; then
  echo "错误：缺少原始文件 sources/pristine/${REL}（先运行 fetch-source-file.sh）" >&2
  exit 1
fi
if [[ ! -f "${WORK}" ]]; then
  echo "错误：缺少修改文件 sources/work/${REL}" >&2
  exit 1
fi

mkdir -p "$(dirname "${OUT}")"

set +e
(
  cd "${REPO_ROOT}"
  git diff --no-index --src-prefix=a/ --dst-prefix=b/ \
    "sources/pristine/${REL}" "sources/work/${REL}"
) > "${OUT}.tmp"
RC=$?
set -e
if [[ "${RC}" -gt 1 ]]; then
  echo "错误：生成 diff 失败" >&2
  rm -f "${OUT}.tmp"
  exit 1
fi
if [[ ! -s "${OUT}.tmp" ]]; then
  echo "提示：两个文件内容相同，未生成补丁" >&2
  rm -f "${OUT}.tmp"
  exit 0
fi

sed -e 's|a/sources/pristine/|a/|g' -e 's|b/sources/work/|b/|g' "${OUT}.tmp" > "${OUT}"
rm -f "${OUT}.tmp"

echo "已生成 ${OUT#"${REPO_ROOT}/"}"

# ---- 自检：在临时目录中应用一遍 -------------------------------------------
CHECK_DIR="$(mktemp -d)"
trap 'rm -rf "${CHECK_DIR}"' EXIT
mkdir -p "${CHECK_DIR}/$(dirname "${REL}")"
cp "${PRISTINE}" "${CHECK_DIR}/${REL}"
(
  cd "${CHECK_DIR}"
  git init -q
  git add -A
  git -c user.email=check@example.com -c user.name=check commit -qm base
)
cp "${OUT}" "${CHECK_DIR}/p.patch"
if ( cd "${CHECK_DIR}" && git apply --check p.patch ); then
  echo "自检通过：补丁可干净应用"
else
  echo "警告：补丁无法应用到原始文件，请检查格式" >&2
  exit 1
fi
