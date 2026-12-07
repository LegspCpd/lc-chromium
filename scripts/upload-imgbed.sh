#!/usr/bin/env bash
# ===========================================================================
# scripts/upload-imgbed.sh
# ---------------------------------------------------------------------------
# 🚫 仅限 GitHub Actions 使用！
#
# 把构建产物上传到 CloudFlare ImgBed（Sanyue ImgHub）图床，
# 上传成功后在 Release 中提供备用下载地址。
#
# 接口（已实测通过）：
#   普通上传  POST {BASE}/upload                          multipart: file
#   初始化    POST {BASE}/upload?...&initChunked=true      multipart: originalFileName,
#                                                          originalFileType, totalChunks
#                                                          返回 { uploadId }
#   分块上传  POST {BASE}/upload?...&chunked=true          multipart: file, chunkIndex,
#                                                          totalChunks, uploadId,
#                                                          originalFileName, originalFileType
#   合并      POST {BASE}/upload?...&chunked=true&merge=true  multipart: uploadId,
#                                                          totalChunks, originalFileName,
#                                                          originalFileType
#                                                          返回 [{ "src": "/file/xxx" }]
#   鉴权：Authorization: Bearer <Token>
#
# 用法：
#   IMGBED_TOKEN=xxx bash scripts/upload-imgbed.sh <文件> [输出 JSON]
#
# 环境变量：
#   IMGBED_TOKEN     必填，图床 API Token
#   IMGBED_BASE_URL  默认 https://img.legspcpd.qzz.io
#   IMGBED_CHANNEL   上传渠道，默认 telegram
#   IMGBED_FOLDER    上传目录（可选）
#   CHUNK_SIZE       分块大小，默认 16777216（16MB）
#   OUTPUT_JSON      结果写入的 JSON 文件（可选，第二个参数优先）
# ===========================================================================
set -euo pipefail

if [[ "${GITHUB_ACTIONS:-}" != "true" ]]; then
  echo "错误：scripts/upload-imgbed.sh 只允许在 GitHub Actions 中运行。" >&2
  echo "      本仓库严禁在本地执行构建/上传相关流程。" >&2
  exit 1
fi

INPUT_FILE="${1:-${INPUT_FILE:-}}"
OUTPUT_JSON="${2:-${OUTPUT_JSON:-}}"
IMGBED_BASE_URL="${IMGBED_BASE_URL:-https://img.legspcpd.qzz.io}"
IMGBED_CHANNEL="${IMGBED_CHANNEL:-telegram}"
IMGBED_FOLDER="${IMGBED_FOLDER:-}"
CHUNK_SIZE="${CHUNK_SIZE:-16777216}"

if [[ -z "${INPUT_FILE}" || ! -f "${INPUT_FILE}" ]]; then
  echo "错误：找不到待上传文件 ${INPUT_FILE}" >&2
  exit 1
fi
if [[ -z "${IMGBED_TOKEN:-}" ]]; then
  echo "错误：缺少 IMGBED_TOKEN（请在仓库 Secrets 中配置）。" >&2
  exit 1
fi

PYTHON="$(command -v python3 || command -v python)"
BASE="${IMGBED_BASE_URL%/}"
FILE_NAME="$(basename "${INPUT_FILE}")"
FILE_SIZE="$(wc -c < "${INPUT_FILE}" | tr -d ' ')"
FILE_TYPE="application/octet-stream"

json_get() { # $1=json  $2=python 表达式
  printf '%s' "$1" | "${PYTHON}" -c "import sys,json
d=json.load(sys.stdin)
v=$2
print('' if v is None else v)" 2>/dev/null || true
}

# 公共查询参数
QUERY="uploadChannel=${IMGBED_CHANNEL}&uploadNameType=default&autoRetry=true&serverCompress=false&uploadFolder=$(printf '%s' "${IMGBED_FOLDER}" | "${PYTHON}" -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.stdin.read()))')"

echo "==> 上传 ${FILE_NAME}（${FILE_SIZE} 字节）到 ${BASE}"

if [[ "${FILE_SIZE}" -le "${CHUNK_SIZE}" ]]; then
  # ---------------------------- 普通上传 -----------------------------------
  RESP="$(curl -sS --retry 3 --retry-delay 5 -m 600 \
    -X POST "${BASE}/upload?${QUERY}" \
    -H "Authorization: Bearer ${IMGBED_TOKEN}" \
    -F "file=@${INPUT_FILE};filename=${FILE_NAME};type=${FILE_TYPE}")"
  SRC="$(json_get "${RESP}" 'd[0]["src"] if isinstance(d,list) else d.get("src")')"
else
  # ---------------------------- 分块上传 -----------------------------------
  TOTAL_CHUNKS=$(( (FILE_SIZE + CHUNK_SIZE - 1) / CHUNK_SIZE ))
  echo "==> 文件较大，使用分块上传：${TOTAL_CHUNKS} 块 × ${CHUNK_SIZE} 字节"

  INIT_RESP="$(curl -sS --retry 3 --retry-delay 5 -m 120 \
    -X POST "${BASE}/upload?${QUERY}&initChunked=true" \
    -H "Authorization: Bearer ${IMGBED_TOKEN}" \
    -F "originalFileName=${FILE_NAME}" \
    -F "originalFileType=${FILE_TYPE}" \
    -F "totalChunks=${TOTAL_CHUNKS}")"
  UPLOAD_ID="$(json_get "${INIT_RESP}" 'd.get("uploadId")')"
  if [[ -z "${UPLOAD_ID}" ]]; then
    echo "错误：分块上传初始化失败：${INIT_RESP}" >&2
    exit 1
  fi
  echo "==> uploadId=${UPLOAD_ID}"

  WORK_DIR="$(mktemp -d)"
  trap 'rm -rf "${WORK_DIR}"' EXIT

  upload_chunk() { # $1=index
    local idx="$1"
    local part="${WORK_DIR}/part_${idx}"
    tail -c +$(( idx * CHUNK_SIZE + 1 )) "${INPUT_FILE}" | head -c "${CHUNK_SIZE}" > "${part}"
    curl -sS --retry 5 --retry-delay 5 -m 900 \
      -X POST "${BASE}/upload?${QUERY}&chunked=true" \
      -H "Authorization: Bearer ${IMGBED_TOKEN}" \
      -F "file=@${part};filename=${FILE_NAME}.part${idx}" \
      -F "chunkIndex=${idx}" \
      -F "totalChunks=${TOTAL_CHUNKS}" \
      -F "uploadId=${UPLOAD_ID}" \
      -F "originalFileName=${FILE_NAME}" \
      -F "originalFileType=${FILE_TYPE}" > "${WORK_DIR}/resp_${idx}.json" || {
        echo "错误：分块 ${idx} 上传失败" >&2
        cat "${WORK_DIR}/resp_${idx}.json" >&2 || true
        return 1
      }
    rm -f "${part}"
  }

  # 3 路并发，失败即整体失败
  pids=()
  running=0
  for (( i = 0; i < TOTAL_CHUNKS; i++ )); do
    upload_chunk "${i}" &
    pids+=("$!")
    running=$((running + 1))
    if [[ "${running}" -ge 3 ]]; then
      wait "${pids[0]}"
      pids=("${pids[@]:1}")
      running=$((running - 1))
    fi
  done
  for pid in "${pids[@]}"; do
    wait "${pid}"
  done
  wait

  MERGE_RESP="$(curl -sS --retry 3 --retry-delay 5 -m 900 \
    -X POST "${BASE}/upload?${QUERY}&chunked=true&merge=true" \
    -H "Authorization: Bearer ${IMGBED_TOKEN}" \
    -F "uploadId=${UPLOAD_ID}" \
    -F "totalChunks=${TOTAL_CHUNKS}" \
    -F "originalFileName=${FILE_NAME}" \
    -F "originalFileType=${FILE_TYPE}")"
  SRC="$(json_get "${MERGE_RESP}" 'd[0]["src"] if isinstance(d,list) and d else (d.get("src") if isinstance(d,dict) else None)')"
  if [[ -z "${SRC}" ]]; then
    echo "错误：分块合并失败：${MERGE_RESP}" >&2
    exit 1
  fi
fi

if [[ -z "${SRC}" ]]; then
  echo "错误：图床未返回文件路径。" >&2
  exit 1
fi

if [[ "${SRC}" == http* ]]; then
  PUBLIC_URL="${SRC}"
else
  PUBLIC_URL="${BASE}/${SRC#/}"
fi

echo "==> 图床上传成功：${PUBLIC_URL}"

if [[ -n "${OUTPUT_JSON}" ]]; then
  mkdir -p "$(dirname "${OUTPUT_JSON}")"
  "${PYTHON}" - "${INPUT_FILE}" "${SRC}" "${PUBLIC_URL}" "${FILE_SIZE}" "${OUTPUT_JSON}" <<'PY'
import json, sys
path, src, url, size, out = sys.argv[1:6]
with open(out, "w", encoding="utf-8") as f:
    json.dump({"file": path, "src": src, "publicUrl": url, "size": int(size)}, f,
              ensure_ascii=False, indent=2)
PY
fi

printf '%s\n' "${PUBLIC_URL}" > "${OUTPUT_JSON:-/dev/null}.url" 2>/dev/null || true
