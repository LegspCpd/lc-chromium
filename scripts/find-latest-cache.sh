#!/usr/bin/env bash
# ===========================================================================
# scripts/find-latest-cache.sh
# ---------------------------------------------------------------------------
# 仅限 GitHub Actions 使用！
#
# 在所有历史 Windows chain / resume 运行中，找到「最新且未过期」的
# build-cache Artifact，输出两行：
#   RUN_ID
#   ARTIFACT_NAME
# 找不到时输出空。
# ===========================================================================
set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/find-latest-cache.sh 只允许在 GitHub Actions 中运行。" >&2
  exit 1
fi

REPO="${GITHUB_REPOSITORY:?缺少 GITHUB_REPOSITORY}"
LIMIT="${LIMIT:-40}"

runs="$(gh api "repos/${REPO}/actions/runs?per_page=${LIMIT}" \
  --jq '[.workflow_runs[] | select(.name == "Windows chain build")] | .[].id')"

for run_id in ${runs}; do
  name="$(gh api "repos/${REPO}/actions/runs/${run_id}/artifacts" \
    --jq '[.artifacts[] | select(.expired == false) | select(.name == "build-cache")] | .[0].name // empty' 2>/dev/null || true)"
  if [[ -n "${name}" ]]; then
    echo "${run_id}"
    echo "${name}"
    exit 0
  fi
done

exit 0
