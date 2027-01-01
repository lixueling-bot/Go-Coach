#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# KataWeiqi (Go Coach) iOS - 一键打包并直接上传到 Apple App Store Connect / TestFlight
# 支持 Apple Cloud-Managed Distribution Signing（只需 Admin 权限的 .p8 API Key，无需导出 .p12 证书！）
#
# 用法:
#   export APPLE_TEAM_ID="你的10位TeamID"
#   export APP_BUNDLE_ID="com.yourname.gocoach"
#   export ASC_KEY_ID="你的KeyID"
#   export ASC_ISSUER_ID="你的IssuerID"
#   export ASC_KEY_PATH="/绝对路径/AuthKey_XXXXXX.p8"
#   ./scripts/release_appstore.sh
#
# 可选参数:
#   --export-only   仅导出已签名的 .ipa，不执行上传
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
echo " Go Coach (弈九段) · Apple App Store 一键发布流水线"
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

if [[ ! -d "${PROJECT_ROOT}/KataWeiqi.xcodeproj" ]]; then
  echo ">>> 正在生成 Xcode 工程..."
  (cd "${PROJECT_ROOT}" && xcodegen generate)
fi

rm -rf "${ARCHIVE_PATH}" "${EXPORT_DIR}"
mkdir -p "${PROJECT_ROOT}/build"

XCODEBUILD_AUTH_ARGS=()
if [[ -n "${ASC_KEY_PATH:-}" && -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]]; then
  XCODEBUILD_AUTH_ARGS+=(
    -authenticationKeyPath "${ASC_KEY_PATH}"
    -authenticationKeyID "${ASC_KEY_ID}"
    -authenticationKeyIssuerID "${ASC_ISSUER_ID}"
  )
fi

# 1. 无签名编译归档 .xcarchive（避免 CI 环境要求本地 Development 证书，签名交给下方 Apple Cloud Signing）
echo ">>> [1/3] 正在编译并归档 Release 包 (generic/platform=iOS)..."
xcodebuild archive \
  -project "${PROJECT_ROOT}/KataWeiqi.xcodeproj" \
  -scheme KataWeiqi \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "${ARCHIVE_PATH}" \
  DEVELOPMENT_TEAM="${APPLE_TEAM_ID}" \
  PRODUCT_BUNDLE_IDENTIFIER="${BUNDLE_ID}" \
  CURRENT_PROJECT_VERSION="${BUILD_NUMBER}" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY=""

APP_BUNDLE="${ARCHIVE_PATH}/Products/Applications/KataWeiqi.app"
for required_rel in "katago_ios.cfg" "PrivacyInfo.xcprivacy" "Models/katago_model.bin.gz" "Assets.car"; do
  if [[ ! -f "${APP_BUNDLE}/${required_rel}" ]]; then
    echo "❌ 归档后的 KataWeiqi.app 缺少必需资源: ${required_rel}"
    ls -la "${APP_BUNDLE}" || true
    exit 1
  fi
done
echo "✅ 已校验内置引擎资源完整：katago_ios.cfg / PrivacyInfo.xcprivacy / Assets.car / Models/katago_model.bin.gz ($(du -h "${APP_BUNDLE}/Models/katago_model.bin.gz" | awk '{print $1}'))"

# 2. 使用 Apple Cloud-Managed Distribution Certificate 自动云端签名并导出 .ipa
echo ">>> [2/3] 正在通过 Apple Cloud Signing 导出正式签名 .ipa..."
TMP_EXPORT_PLIST="${PROJECT_ROOT}/build/ExportOptions.generated.plist"
cp "${EXPORT_OPTIONS}" "${TMP_EXPORT_PLIST}"
/usr/libexec/PlistBuddy -c "Delete :teamID" "${TMP_EXPORT_PLIST}" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :teamID string ${APPLE_TEAM_ID}" "${TMP_EXPORT_PLIST}"
# altool 上传模式下由我们显式控制 Build Number，关闭 manageAppVersionAndBuildNumber 避免冲突
/usr/libexec/PlistBuddy -c "Set :manageAppVersionAndBuildNumber false" "${TMP_EXPORT_PLIST}" >/dev/null 2>&1 || true

xcodebuild -exportArchive \
  -archivePath "${ARCHIVE_PATH}" \
  -exportOptionsPlist "${TMP_EXPORT_PLIST}" \
  -exportPath "${EXPORT_DIR}" \
  -allowProvisioningUpdates \
  "${XCODEBUILD_AUTH_ARGS[@]}"

IPA_PATH="$(find "${EXPORT_DIR}" -name "*.ipa" | head -n 1)"
if [[ -z "${IPA_PATH}" || ! -f "${IPA_PATH}" ]]; then
  echo "❌ 未能导出 .ipa 文件，请确认 API Key 具有 Admin 角色且 Bundle ID 已在 App Store Connect 创建。"
  exit 1
fi
echo "✅ 正式签名包已导出：${IPA_PATH} ($(du -h "${IPA_PATH}" | awk '{print $1}'))"

if [[ "${EXPORT_ONLY}" == "true" ]]; then
  echo ">>> 已指定 --export-only，跳过上传。"
  exit 0
fi

# 3. 直接上传至 Apple App Store Connect (TestFlight & App Store 审核)
echo ">>> [3/3] 正在直接上传至 Apple App Store Connect..."
if [[ -n "${ASC_KEY_PATH:-}" && -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]]; then
  KEY_DIR="${HOME}/.appstoreconnect/private_keys"
  mkdir -p "${KEY_DIR}"
  cp "${ASC_KEY_PATH}" "${KEY_DIR}/AuthKey_${ASC_KEY_ID}.p8"
  xcrun altool --upload-app \
    -f "${IPA_PATH}" \
    -t ios \
    --apiKey "${ASC_KEY_ID}" \
    --apiIssuer "${ASC_ISSUER_ID}"
else
  echo "⚠️ 未提供 ASC_KEY_PATH / ASC_KEY_ID / ASC_ISSUER_ID，已自动打开 Archive，请在 Xcode Organizer 点击 Distribute App 上传。"
  open "${ARCHIVE_PATH}"
  exit 0
fi

echo ""
echo "============================================================"
echo " 🎉 已成功提交上传至 Apple App Store Connect！"
echo " 约 5~15 分钟后可在 App Store Connect -> TestFlight 中看到新构建，"
echo " 选中该构建并点击「提交以供审核」即可上架 App Store！"
echo "============================================================"
