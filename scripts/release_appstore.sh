#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# KataWeiqi iOS - 一键打包并直接上传到 Apple App Store Connect / TestFlight
#
# 使用前准备（需要已加入 Apple Developer Program $99/年）:
#   1. 在 App Store Connect (https://appstoreconnect.apple.com) 创建新 App，
#      记下你的 Bundle ID（例如 com.yourname.KataWeiqi）和 Team ID。
#   2. 在 App Store Connect -> 用户和访问 -> 集成 -> App Store Connect API
#      生成一个 API Key（权限选 App Manager），下载 AuthKey_XXXXXX.p8 文件，
#      并记下 Key ID 和 Issuer ID。
#   3. 先运行一次 ./scripts/setup_katago_ios.sh 编译 KataGo Metal 静态库与下载权重。
#
# 用法（在 Mac 终端运行）:
#   export APPLE_TEAM_ID="你的10位TeamID"
#   export APP_BUNDLE_ID="com.yourname.KataWeiqi"
#   export ASC_KEY_ID="你的KeyID"
#   export ASC_ISSUER_ID="你的IssuerID"
#   export ASC_KEY_PATH="/绝对路径/AuthKey_XXXXXX.p8"
#   ./scripts/release_appstore.sh
#
# 如果只想本地打包 .ipa 而不立即上传，加上 --export-only：
#   ./scripts/release_appstore.sh --export-only
# ==============================================================================

EXPORT_ONLY=false
if [[ "${1:-}" == "--export-only" ]]; then
  EXPORT_ONLY=true
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ARCHIVE_PATH="${PROJECT_ROOT}/build/KataWeiqi.xcarchive"
EXPORT_DIR="${PROJECT_ROOT}/build/AppStoreExport"
EXPORT_OPTIONS="${PROJECT_ROOT}/AppStore/ExportOptions.plist"
COMBINED_LIB="${PROJECT_ROOT}/ThirdParty/KataGoLib/libkatago_ios_combined.a"
MODEL_FILE="${PROJECT_ROOT}/KataWeiqi/Resources/Models/katago_model.bin.gz"

echo "============================================================"
echo " 弈九段 (KataWeiqi) · Apple App Store 一键发布流水线"
echo "============================================================"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "❌ Apple 规定 iOS 正式签名与上传必须在 macOS (Xcode) 环境下执行。"
  exit 1
fi

# 严格防呆校验：严禁把未链接 KataGo 静态库的演示版发给苹果审核！
if [[ ! -f "${COMBINED_LIB}" ]]; then
  echo "❌ 缺少 KataGo iOS 静态库: ${COMBINED_LIB}"
  echo "   请先运行: ./scripts/setup_katago_ios.sh"
  exit 1
fi

if [[ ! -f "${MODEL_FILE}" ]]; then
  echo "❌ 缺少 KataGo 预训练权重: ${MODEL_FILE}"
  echo "   请先运行: ./scripts/download_model.sh b18"
  exit 1
fi

if [[ -z "${APPLE_TEAM_ID:-}" ]]; then
  echo "❌ 请设置环境变量 APPLE_TEAM_ID（在 developer.apple.com -> Membership 可查 10 位 Team ID）"
  exit 1
fi

BUNDLE_ID="${APP_BUNDLE_ID:-com.local.weiqi.KataWeiqi}"
BUILD_NUMBER="${APP_BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"

echo ">>> Bundle ID    : ${BUNDLE_ID}"
echo ">>> Team ID      : ${APPLE_TEAM_ID}"
echo ">>> Build Number : ${BUILD_NUMBER}"

# 1. 如尚未生成 Xcode 工程则自动生成
if [[ ! -d "${PROJECT_ROOT}/KataWeiqi.xcodeproj" ]]; then
  echo ">>> 正在生成 Xcode 工程..."
  (cd "${PROJECT_ROOT}" && xcodegen generate)
fi

rm -rf "${ARCHIVE_PATH}" "${EXPORT_DIR}"
mkdir -p "${PROJECT_ROOT}/build"

# 2. 编译并归档 Release .xcarchive（真机 arm64）
echo ">>> [1/3] 正在编译并归档 Release 包 (generic/platform=iOS)..."
XCODEBUILD_AUTH_ARGS=()
if [[ -n "${ASC_KEY_PATH:-}" && -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]]; then
  XCODEBUILD_AUTH_ARGS+=(
    -authenticationKeyPath "${ASC_KEY_PATH}"
    -authenticationKeyID "${ASC_KEY_ID}"
    -authenticationKeyIssuerID "${ASC_ISSUER_ID}"
  )
fi

xcodebuild archive \
  -project "${PROJECT_ROOT}/KataWeiqi.xcodeproj" \
  -scheme KataWeiqi \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "${ARCHIVE_PATH}" \
  DEVELOPMENT_TEAM="${APPLE_TEAM_ID}" \
  PRODUCT_BUNDLE_IDENTIFIER="${BUNDLE_ID}" \
  CURRENT_PROJECT_VERSION="${BUILD_NUMBER}" \
  -allowProvisioningUpdates \
  "${XCODEBUILD_AUTH_ARGS[@]}"

# 3. 导出 App Store 签名 .ipa
echo ">>> [2/3] 正在导出 App Store 正式签名 .ipa..."
TMP_EXPORT_PLIST="${PROJECT_ROOT}/build/ExportOptions.generated.plist"
cp "${EXPORT_OPTIONS}" "${TMP_EXPORT_PLIST}"
/usr/libexec/PlistBuddy -c "Delete :teamID" "${TMP_EXPORT_PLIST}" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :teamID string ${APPLE_TEAM_ID}" "${TMP_EXPORT_PLIST}"

xcodebuild -exportArchive \
  -archivePath "${ARCHIVE_PATH}" \
  -exportOptionsPlist "${TMP_EXPORT_PLIST}" \
  -exportPath "${EXPORT_DIR}" \
  -allowProvisioningUpdates \
  "${XCODEBUILD_AUTH_ARGS[@]}"

IPA_PATH="$(find "${EXPORT_DIR}" -name "*.ipa" | head -n 1)"
if [[ -z "${IPA_PATH}" || ! -f "${IPA_PATH}" ]]; then
  echo "❌ 未能导出 .ipa 文件，请检查签名配置。"
  exit 1
fi
echo "✅ 正式包已导出：${IPA_PATH} ($(du -h "${IPA_PATH}" | awk '{print $1}'))"

if [[ "${EXPORT_ONLY}" == "true" ]]; then
  echo ">>> 已指定 --export-only，跳过上传。你可以在 Xcode Organizer 或 Apple Transporter 中手动上传此 .ipa。"
  exit 0
fi

# 4. 直接上传至 Apple App Store Connect (TestFlight & 审核)
echo ">>> [3/3] 正在直接上传至 Apple App Store Connect..."
if [[ -n "${ASC_KEY_PATH:-}" && -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]]; then
  # altool 要求 private_keys 目录或 --apiKey/--apiIssuer
  KEY_DIR="${HOME}/.appstoreconnect/private_keys"
  mkdir -p "${KEY_DIR}"
  cp "${ASC_KEY_PATH}" "${KEY_DIR}/AuthKey_${ASC_KEY_ID}.p8"
  xcrun altool --upload-app \
    -f "${IPA_PATH}" \
    -t ios \
    --apiKey "${ASC_KEY_ID}" \
    --apiIssuer "${ASC_ISSUER_ID}"
else
  echo "⚠️ 未提供 ASC_KEY_PATH / ASC_KEY_ID / ASC_ISSUER_ID 环境变量。"
  echo "   请打开 Xcode -> Window -> Organizer，选中刚生成的 Archive 点击「Distribute App -> App Store Connect」完成上传。"
  open "${ARCHIVE_PATH}"
  exit 0
fi

echo ""
echo "============================================================"
echo " 🎉 已成功提交上传至 Apple App Store Connect！"
echo " 约 5~15 分钟后可在 App Store Connect -> TestFlight 中看到新构建，"
echo " 选择该构建并点击「提交以供审核」即可上架 App Store！"
echo "============================================================"
