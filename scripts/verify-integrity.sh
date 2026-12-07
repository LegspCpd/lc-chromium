#!/usr/bin/env bash
# ===========================================================================
# scripts/verify-integrity.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
#
# 检查汇总目录中的安装包是否齐全、校验和是否正确、压缩包是否可读。
# 用法：bash scripts/verify-integrity.sh <目录>
# ===========================================================================
set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/verify-integrity.sh 只允许在 GitHub Actions 中运行。" >&2
  exit 1
fi

DIR="${1:-release}"
FAIL=0

if [[ ! -d "${DIR}" ]]; then
  echo "错误：目录不存在 ${DIR}" >&2
  exit 1
fi

echo "== 检查目录 ${DIR}"
find "${DIR}" -maxdepth 2 -type f -printf '%10s  %p\n' 2>/dev/null | sort -k2 || ls -lR "${DIR}"

# 1. 至少有一个安装包
count=$(find "${DIR}" -type f \( -name '*.exe' -o -name '*-installer.tar.gz' -o -name '*-installer.zip' -o -name '*-online-installer.sh' -o -name '*-online-installer.command' \) | wc -l)
if [[ "${count}" -eq 0 ]]; then
  echo "FAIL: 未找到任何安装包" >&2
  FAIL=1
else
  echo "OK  : 安装包数量 ${count}"
fi

# 2. 不允许空文件
while IFS= read -r f; do
  if [[ ! -s "$f" ]]; then
    echo "FAIL: 空文件 $f" >&2
    FAIL=1
  fi
done < <(find "${DIR}" -type f)

# 3. 校验和
shopt -s nullglob
for sum in "${DIR}"/*.sha256 "${DIR}"/SHA256SUMS.txt; do
  [[ -f "${sum}" ]] || continue
  echo "== 校验 ${sum}"
  if ! (cd "${DIR}" && sha256sum -c "$(basename "${sum}")" --ignore-missing); then
    echo "FAIL: 校验和不匹配：${sum}" >&2
    FAIL=1
  fi
done

# 4. 压缩包可读
for f in "${DIR}"/*.tar.gz; do
  [[ -f "$f" ]] || continue
  if ! tar -tzf "$f" >/dev/null 2>&1; then
    echo "FAIL: 无法读取 tar.gz：$f" >&2
    FAIL=1
  fi
done
for f in "${DIR}"/*.zip; do
  [[ -f "$f" ]] || continue
  if ! unzip -tq "$f" >/dev/null 2>&1; then
    echo "FAIL: 无法读取 zip：$f" >&2
    FAIL=1
  fi
done

if [[ "${FAIL}" -ne 0 ]]; then
  echo "== 结论：完整性检查失败" >&2
  exit 1
fi
echo "== 结论：完整性检查通过"
