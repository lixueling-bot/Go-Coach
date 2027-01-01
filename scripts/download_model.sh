#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# KataWeiqi iOS 权重一键下载脚本
# 默认下载 KataGo 官方 b18c384nbt (~70-98MB, Elo ~13625)
# 在 iPhone 18 Pro (Metal GPU + ANE) 上速度极快且稳压人类顶尖职业九段
#
# 用法:
#   ./scripts/download_model.sh          # 默认下载 b18c384nbt（最推荐，速度与强度平衡）
#   ./scripts/download_model.sh b28      # 下载 b28c512nbt (~250MB, Elo ~14107)
#   ./scripts/download_model.sh tf3      # 下载 2026 最新 Transformer TF3 (~260MB, Elo ~14633)
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
MODELS_DIR="${PROJECT_ROOT}/KataWeiqi/Resources/Models"
TARGET_FILE="${MODELS_DIR}/katago_model.bin.gz"

PRESET="${1:-b18}"

case "${PRESET}" in
  b18)
    MODEL_NAME="kata1-b18c384nbt-s9996604416-d4316597426.bin.gz"
    ;;
  b28)
    MODEL_NAME="kata1-b28c512nbt-s13255194368-d5935380940.bin.gz"
    ;;
  tf3)
    MODEL_NAME="kata1-tf3-b11c768-s12502M-d6619M.bin.gz"
    ;;
  *)
    echo "❌ 未知模型档位: ${PRESET}"
    echo "可选参数: b18 (推荐) | b28 | tf3"
    exit 1
    ;;
esac

MODEL_URL="https://media.katagotraining.org/uploaded/networks/models/kata1/${MODEL_NAME}"

mkdir -p "${MODELS_DIR}"

echo "=========================================="
echo " 正在下载 KataGo 开源九段+权重 (${PRESET})"
echo " 模型: ${MODEL_NAME}"
echo " 来源: ${MODEL_URL}"
echo " 目标: ${TARGET_FILE}"
echo "=========================================="

curl -fL --progress-bar -o "${TARGET_FILE}.tmp" "${MODEL_URL}"
mv "${TARGET_FILE}.tmp" "${TARGET_FILE}"

# 基础完整性校验（检查 gzip 魔数 1f 8b）
if ! gzip -t "${TARGET_FILE}" 2>/dev/null; then
  echo "⚠️ 警告：下载的文件未能通过 gzip 完整性校验，请检查网络后重试。"
  rm -f "${TARGET_FILE}"
  exit 1
fi

SIZE_MB=$(du -m "${TARGET_FILE}" | awk '{print $1}')
echo "✅ 下载完成！文件大小：${SIZE_MB} MB"
echo "   已保存至：${TARGET_FILE}"
echo "   （提示：你也可以随时把任意更新的 .bin.gz 权重放到 iPhone「文件」App -> 弈九段 目录下热更新！）"
